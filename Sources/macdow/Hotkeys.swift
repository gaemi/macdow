import Cocoa
import Carbon.HIToolbox
import MacdowCore

extension HoldModifier {
    var carbonFlag: UInt32 {
        switch self {
        case .command: return UInt32(cmdKey)
        case .option: return UInt32(optionKey)
        case .control: return UInt32(controlKey)
        }
    }

    var eventFlag: CGEventFlags {
        switch self {
        case .command: return .maskCommand
        case .option: return .maskAlternate
        case .control: return .maskControl
        }
    }

    /// Whether the modifier is physically held right now, whatever events were or were not delivered.
    var isDown: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(eventFlag)
    }
}

/// The global shortcuts that summon the switcher, and the signals that end a session.
///
/// Shortcuts are Carbon hotkeys: the WindowServer matches them before the keystroke reaches any app,
/// they need no permission, and unlike an event tap they keep working while a password field has
/// secure input on. Releasing the hold modifier is not a key event a hotkey can report, so a
/// listen-only event tap watches modifier changes.
final class Hotkeys {
    enum Shortcut: UInt32, CaseIterable {
        case allAppsNext = 1, allAppsPrevious, activeAppNext, activeAppPrevious

        var isBackward: Bool { self == .allAppsPrevious || self == .activeAppPrevious }
        var isActiveAppOnly: Bool { self == .activeAppNext || self == .activeAppPrevious }
    }

    var onShortcut: ((Shortcut, _ pressed: Bool) -> Void)?
    var onModifiersChanged: (() -> Void)?
    var onEscape: (() -> Void)?

    private var hotKeys = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var disabledNativeCommandTab = false
    private var modifierTap: CFMachPort?
    private var escapeTap: CFMachPort?
    private let tapThread = TapThread()
    private static let signature: OSType = 0x6d63_6477 // 'mcdw'

    // MARK: Hotkeys

    func register(_ settings: Settings) {
        unregister()
        installHandler()
        let hold = settings.holdModifier.carbonFlag
        let shift = UInt32(shiftKey)
        add(.allAppsNext, kVK_Tab, hold)
        add(.allAppsPrevious, kVK_Tab, hold | shift)
        if settings.activeAppShortcut {
            add(.activeAppNext, kVK_ANSI_Grave, hold)
            add(.activeAppPrevious, kVK_ANSI_Grave, hold | shift)
        }
        if settings.holdModifier == .command {
            Private.setNativeCommandTab(enabled: false)
            disabledNativeCommandTab = true
            SettingsStore.nativeCommandTabDisabled = true
        }
    }

    func unregister() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        restoreNativeCommandTab()
    }

    /// Safe to call from any exit path, any number of times.
    func restoreNativeCommandTab() {
        guard disabledNativeCommandTab else { return }
        disabledNativeCommandTab = false
        Private.setNativeCommandTab(enabled: true)
        SettingsStore.nativeCommandTabDisabled = false
    }

    private func add(_ shortcut: Shortcut, _ keyCode: Int, _ modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: shortcut.rawValue)
        let status = RegisterEventHotKey(UInt32(keyCode), modifiers, id, GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else {
            Log.error("could not register shortcut \(shortcut) (status \(status))")
            return
        }
        hotKeys.append(ref)
    }

    private func installHandler() {
        guard handler == nil else { return }
        let types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == Hotkeys.signature, let shortcut = Shortcut(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            AppDelegate.shared.hotkeys.onShortcut?(shortcut, pressed)
            return noErr
        }, types.count, types, nil, &handler)
    }

    // MARK: Event taps

    /// Needs the Accessibility permission; returns false without it.
    @discardableResult
    func startTaps() -> Bool {
        guard modifierTap == nil else { return true }
        modifierTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: 1 << CGEventType.flagsChanged.rawValue,
                                        callback: Self.modifierCallback, userInfo: nil)
        guard let modifierTap else { return false }
        tapThread.add(modifierTap)
        // macOS 26 opens Game Overlay on ⌘⎋ from a hook that sits ahead of every app, so with ⌘ as the
        // hold modifier Esc would open the overlay instead of cancelling. Only a tap at the HID level
        // comes first. It swallows that one key and stays disabled outside a session, which keeps an
        // active tap out of the path of ordinary typing.
        escapeTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                      eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
                                      callback: Self.escapeCallback, userInfo: nil)
        if let escapeTap {
            CGEvent.tapEnable(tap: escapeTap, enable: false)
            tapThread.add(escapeTap)
        }
        return true
    }

    func setSessionActive(_ active: Bool) {
        // The taps cannot be created in the moments after Accessibility is first granted; a session
        // starting is a good time to try again.
        if active, modifierTap == nil { startTaps() }
        Self.sessionActive.set(active)
        if let escapeTap { CGEvent.tapEnable(tap: escapeTap, enable: active) }
        if active, let modifierTap, !CGEvent.tapIsEnabled(tap: modifierTap) {
            CGEvent.tapEnable(tap: modifierTap, enable: true)
        }
    }

    private static let sessionActive = AtomicFlag()

    private static let modifierCallback: CGEventTapCallBack = { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async {
                if let tap = AppDelegate.shared.hotkeys.modifierTap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
        } else if type == .flagsChanged {
            DispatchQueue.main.async { AppDelegate.shared.hotkeys.onModifiersChanged?() }
        }
        return Unmanaged.passUnretained(event)
    }

    private static let escapeCallback: CGEventTapCallBack = { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Switching the tap off also arrives here as "disabled by user input", so this must only
            // ever switch it back on, and only while a session wants it. Answering by setting the
            // tap to its wanted state would, outside a session, disable it again and loop forever.
            if sessionActive.value {
                DispatchQueue.main.async {
                    guard sessionActive.value, let tap = AppDelegate.shared.hotkeys.escapeTap else { return }
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, sessionActive.value,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) else {
            return Unmanaged.passUnretained(event)
        }
        DispatchQueue.main.async { AppDelegate.shared.hotkeys.onEscape?() }
        return nil
    }
}

/// A dedicated run loop for the event taps. On the main run loop, a busy main thread would make a
/// tap miss its deadline and the system would switch it off.
private final class TapThread {
    private var runLoop: CFRunLoop?
    private let ready = DispatchSemaphore(value: 0)

    init() {
        let thread = Thread { [self] in
            runLoop = CFRunLoopGetCurrent()
            // A run loop with nothing attached returns at once; this port keeps it alive.
            let keepAlive = NSMachPort()
            RunLoop.current.add(keepAlive, forMode: .common)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "macdow.taps"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    func add(_ tap: CFMachPort) {
        guard let runLoop, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        CFRunLoopAddSource(runLoop, source, .commonModes)
    }
}

final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }

    func set(_ newValue: Bool) {
        lock.lock()
        flag = newValue
        lock.unlock()
    }
}
