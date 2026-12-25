import Cocoa
import ApplicationServices

/// The private WindowServer and Accessibility calls macdow depends on.
///
/// Every symbol is looked up with `dlsym` when first used instead of being linked. If a future macOS
/// drops one, the feature behind it degrades (the wrappers return nil or false) and the app still
/// launches, where a linked symbol would stop it at load time.
enum Private {
    private static let image: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        return dlopen(nil, RTLD_LAZY)
    }()

    private static func symbol<T>(_ name: String) -> T? {
        guard let address = dlsym(image, name) else {
            Log.error("private symbol \(name) is unavailable")
            return nil
        }
        return unsafeBitCast(address, to: T.self)
    }

    private typealias MainConnection = @convention(c) () -> UInt32
    private typealias SetSymbolicHotKey = @convention(c) (Int32, Bool) -> CGError
    private typealias CaptureWindowList = @convention(c) (UInt32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?
    private typealias CopyDisplaySpaces = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindows = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias SetFrontProcess = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias ProcessForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias ElementGetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias ElementFromToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    private static let mainConnection: MainConnection? = symbol("CGSMainConnectionID")
    private static let setSymbolicHotKey: SetSymbolicHotKey? = symbol("CGSSetSymbolicHotKeyEnabled")
    private static let captureWindowList: CaptureWindowList? = symbol("CGSHWCaptureWindowList")
    private static let copyDisplaySpaces: CopyDisplaySpaces? = symbol("CGSCopyManagedDisplaySpaces")
    private static let copySpacesForWindows: CopySpacesForWindows? = symbol("CGSCopySpacesForWindows")
    private static let setFrontProcess: SetFrontProcess? = symbol("_SLPSSetFrontProcessWithOptions")
    private static let postEventRecord: PostEventRecord? = symbol("SLPSPostEventRecordTo")
    private static let processForPID: ProcessForPID? = symbol("GetProcessForPID")
    private static let elementGetWindow: ElementGetWindow? = symbol("_AXUIElementGetWindow")
    private static let elementFromToken: ElementFromToken? = symbol("_AXUIElementCreateWithRemoteToken")

    static let connection: UInt32 = mainConnection?() ?? 0

    // MARK: Native ⌘⇥

    /// The Dock handles ⌘⇥ (1) and ⌘⇧⇥ (2) in the WindowServer's symbolic-hotkey layer, ahead of any
    /// hotkey an app registers, so they must be off for macdow to receive those keys.
    /// The WindowServer keeps this setting after the calling process exits: whoever turns them off
    /// must turn them back on, on every way out.
    static func setNativeCommandTab(enabled: Bool) {
        guard let setSymbolicHotKey else { return }
        _ = setSymbolicHotKey(1, enabled)
        _ = setSymbolicHotKey(2, enabled)
    }

    // MARK: Windows

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let elementGetWindow else { return nil }
        var wid = CGWindowID(0)
        guard elementGetWindow(element, &wid) == .success, wid != 0 else { return nil }
        return wid
    }

    /// An image of the window, or nil without the Screen Recording permission. Works for minimized
    /// windows and windows on other Spaces.
    ///
    /// By default the image has one pixel per point. `fullResolution` asks for the display's native
    /// density instead, which on a Retina display is four times the memory (measured on a 1800x1130
    /// point window: 7 MB and 10 ms against 31 MB and 31 ms) and only worth it when the window is
    /// smaller than the thumbnail it will fill.
    static func captureWindow(_ wid: CGWindowID, fullResolution: Bool) -> CGImage? {
        guard let captureWindowList else { return nil }
        var wid = wid
        let ignoreGlobalClipShape: UInt32 = 1 << 11
        let bestResolution: UInt32 = 1 << 8
        // Leaving both resolution bits out also yields the native density, so one pixel per point
        // has to be asked for.
        let nominalResolution: UInt32 = 1 << 9
        let options = ignoreGlobalClipShape | (fullResolution ? bestResolution : nominalResolution)
        guard let list = captureWindowList(connection, &wid, 1, options)?.takeRetainedValue() as? [CGImage] else { return nil }
        return list.first
    }

    // MARK: Spaces

    /// The Space each display is showing right now.
    static func visibleSpaces() -> Set<UInt64> {
        guard let displays = copyDisplaySpaces?(connection)?.takeRetainedValue() as? [[String: Any]] else { return [] }
        var spaces = Set<UInt64>()
        for display in displays {
            if let current = display["Current Space"] as? [String: Any], let id = current["id64"] as? UInt64 {
                spaces.insert(id)
            }
        }
        return spaces
    }

    /// The Spaces a window is on. Empty for a window that is ordered out (closed but not yet
    /// deallocated by its app), which is how such a window is told apart from one on another Space.
    static func spaces(of wid: CGWindowID) -> [UInt64] {
        let allSpaces: Int32 = 7
        guard let result = copySpacesForWindows?(connection, allSpaces, [NSNumber(value: wid)] as CFArray)?
            .takeRetainedValue() as? [NSNumber] else { return [] }
        return result.map(\.uint64Value)
    }

    // MARK: Focus

    /// Brings `wid` of process `pid` to the front and asks its app to make it the key window.
    /// Returns false when a private call is missing or refused, so the caller can use the public API.
    ///
    /// The public API (`NSRunningApplication.activate`) is only a request since macOS 14 and cannot
    /// name a window. The two steps here, and the event record in `makeKey`, follow yabai's
    /// `window_manager_focus_window_with_raise` and `window_manager_make_key_window`
    /// (MIT License, Copyright (c) 2019 Åsmund Vikane; see NOTICE).
    static func focus(pid: pid_t, wid: CGWindowID) -> Bool {
        guard let processForPID, let setFrontProcess, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard processForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        guard setFrontProcess(&psn, wid, userGenerated) == .success else { return false }
        return makeKey(wid, of: &psn, with: postEventRecord)
    }

    /// Sends the window a synthesized press and release, which is what makes an app give a window
    /// key status when the user clicks it. The position is a point no window can be at, so the app
    /// sees which window was pressed without anything inside it being hit.
    private static func makeKey(_ wid: CGWindowID, of psn: inout ProcessSerialNumber, with post: PostEventRecord) -> Bool {
        let length = 0xf8
        // A few bytes more than the record declares, in case the receiver reads a little past its end.
        var record = [UInt8](repeating: 0, count: length + 8)
        var wid = wid
        var nowhere = CGPoint(x: -1_000_000, y: -1_000_000)
        record[0x04] = UInt8(length)
        record[0x3a] = 0x10
        memcpy(&record[0x10], &nowhere, MemoryLayout<CGPoint>.size)
        memcpy(&record[0x20], &nowhere, MemoryLayout<CGPoint>.size)
        memcpy(&record[0x3c], &wid, MemoryLayout<CGWindowID>.size)
        var posted = true
        for phase: UInt8 in [0x01, 0x02] {
            record[0x08] = phase
            posted = post(&psn, &record) == .success && posted
        }
        return posted
    }

    // MARK: Windows on other Spaces

    /// Finds the accessibility elements of windows that `kAXWindows` leaves out, as it does for
    /// every window on a Space no display is showing.
    ///
    /// An element can be made from a token that names its process and a numeric id, and an app
    /// hands those ids out in order from zero. So the ids are tried one after another until each
    /// missing window has turned up or the time allowed runs out. This follows the workaround in
    /// yabai's `window_manager_add_existing_application_windows` (MIT License, Copyright (c) 2019
    /// Åsmund Vikane; see NOTICE), which credits https://github.com/decodism with finding it.
    static func resolveElements(of missing: Set<CGWindowID>, pid: pid_t, within limit: TimeInterval = 0.15) -> [CGWindowID: AXUIElement] {
        guard let elementFromToken, !missing.isEmpty else { return [:] }
        // 0x14 bytes: the pid at 0x0, a fixed tag at 0x8, the element id at 0xc.
        var token = Data(count: 0x14)
        token.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: UInt32(bitPattern: pid), toByteOffset: 0x0, as: UInt32.self)
            bytes.storeBytes(of: UInt32(0x636f_636f), toByteOffset: 0x8, as: UInt32.self)
        }
        var unresolved = missing
        var resolved = [CGWindowID: AXUIElement]()
        let stop = ProcessInfo.processInfo.systemUptime + limit
        var elementID: UInt64 = 0
        while elementID < 0x7fff, !unresolved.isEmpty, ProcessInfo.processInfo.systemUptime < stop {
            token.withUnsafeMutableBytes { $0.storeBytes(of: elementID, toByteOffset: 0xc, as: UInt64.self) }
            elementID += 1
            // Everything inside a window reports that window's id, so the role is what singles out
            // the window itself.
            guard let element = elementFromToken(token as CFData)?.takeRetainedValue(),
                  element.string(kAXRoleAttribute) == kAXWindowRole,
                  let wid = windowID(of: element), unresolved.remove(wid) != nil else { continue }
            resolved[wid] = element
        }
        return resolved
    }
}
