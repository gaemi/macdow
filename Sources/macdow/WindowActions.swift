import Cocoa
import ApplicationServices

/// What the switcher can do to an entry. The accessibility calls run off the main thread: each can
/// wait up to a second on an app that is not answering.
enum WindowActions {
    private static let queue = DispatchQueue(label: "macdow.actions", qos: .userInteractive, attributes: .concurrent)

    /// Counts focus requests, so a check scheduled by an earlier one can tell it has been superseded.
    /// Main thread only.
    private static var focusRequests = 0
    /// How long an app gets to report the window as focused before the public API is tried.
    private static let confirmationDelay: TimeInterval = 0.3
    /// For testing the paths that normally stay unused. `MACDOW_FOCUS=public` skips the private
    /// calls. `MACDOW_FOCUS=unconfirmed` skips them too but carries on as if they had worked, which
    /// is how a private call that stopped working would look.
    private static let testMode = ProcessInfo.processInfo.environment["MACDOW_FOCUS"]

    /// Switches to the entry.
    ///
    /// The fast path is the private one in `Private.focus`. It can stop working without saying so
    /// (the calls report success whether or not the app obeys), so the result is checked a moment
    /// later, and a window that did not take focus is asked again through the public API.
    static func focus(_ item: SwitcherItem) {
        let app = item.app.app
        guard let window = item.window else {
            activateWindowless(item.app)
            return
        }
        if app.isHidden { app.unhide() }
        focusRequests += 1
        let request = focusRequests
        let (pid, wid, element, minimized) = (item.pid, window.wid, window.element, window.isMinimized)
        let appElement = item.app.element
        queue.async {
            if minimized { element.set(kAXMinimizedAttribute, kCFBooleanFalse) }
            switch testMode {
            case "public":
                focusPublicly(app, element)
                return
            case "unconfirmed":
                break
            default:
                guard Private.focus(pid: pid, wid: wid) else {
                    Log.info("focus: the private calls are unavailable, using the public API")
                    focusPublicly(app, element)
                    return
                }
                // Fronting the process raises the window among all apps; this raises it among its
                // own app's windows.
                element.perform(kAXRaiseAction)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + confirmationDelay) {
                // The user has already moved on to another window; leave it alone.
                guard request == focusRequests else { return }
                queue.async {
                    guard !hasFocus(pid: pid, wid: wid, appElement) else { return }
                    Log.info("focus: window \(wid) did not take focus, asking again through the public API")
                    focusPublicly(app, element)
                }
            }
        }
    }

    private static func hasFocus(pid: pid_t, wid: CGWindowID, _ appElement: AXUIElement) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        // An app that does not report its focused window cannot be checked; being in front is enough.
        guard let focused = appElement.element(kAXFocusedWindowAttribute), let focusedID = Private.windowID(of: focused) else { return true }
        return focusedID == wid
    }

    /// Makes the window its app's main window, then asks the system to activate the app.
    private static func focusPublicly(_ app: NSRunningApplication, _ element: AXUIElement) {
        element.set(kAXMainAttribute, kCFBooleanTrue)
        element.perform(kAXRaiseAction)
        activate(app)
    }

    /// Brings an app without a window forward, and where possible asks it to show one.
    ///
    /// Opening a running app sends it the same "reopen" event as clicking its Dock icon, which is
    /// what makes an app with no window create one. Not every running app can be opened, though:
    /// some run from a bundle the system will not launch (Steam's running process is a bundle
    /// without the `.app` extension inside Application Support, and opening it fails as "damaged").
    /// Those are only activated, as the system's own switcher does. The system is told not to show
    /// an error either way: this is a switch between running apps, and it must not end in a dialog.
    private static func activateWindowless(_ app: RunningApp) {
        let running = app.app
        if running.isHidden { running.unhide() }
        guard let url = running.bundleURL, url.pathExtension == "app" else {
            activate(running)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { opened, error in
            guard opened == nil else { return }
            Log.info("focus: \(running.localizedName ?? "the app") could not be reopened (\(error?.localizedDescription ?? "no reason given")), activating it instead")
            activate(running)
        }
    }

    private static func activate(_ app: NSRunningApplication) {
        if !app.activate(options: []) { Log.info("focus: the system declined to activate \(app.localizedName ?? "the app")") }
    }

    static func close(_ item: SwitcherItem) {
        guard let window = item.window else { return NSSound.beep() }
        let element = window.element
        queue.async {
            guard let button = element.element(kAXCloseButtonAttribute) else {
                Log.info("close: the window has no close button")
                DispatchQueue.main.async { NSSound.beep() }
                return
            }
            let error = AXUIElementPerformAction(button, kAXPressAction as CFString)
            if error != .success { Log.info("close: pressing the close button failed (\(error.rawValue))") }
        }
    }

    static func toggleMinimized(_ item: SwitcherItem) {
        guard let window = item.window, !window.isFullscreen else { return NSSound.beep() }
        let (element, minimized) = (window.element, window.isMinimized)
        queue.async { element.set(kAXMinimizedAttribute, minimized ? kCFBooleanFalse : kCFBooleanTrue) }
    }

    static func toggleFullscreen(_ item: SwitcherItem) {
        guard let window = item.window, !window.isMinimized else { return NSSound.beep() }
        let (element, fullscreen) = (window.element, window.isFullscreen)
        queue.async { element.set("AXFullScreen", fullscreen ? kCFBooleanFalse : kCFBooleanTrue) }
    }

    static func toggleHidden(_ item: SwitcherItem) {
        let app = item.app.app
        if app.isHidden { app.unhide() } else { app.hide() }
    }

    static func quit(_ item: SwitcherItem) {
        // Finder restarts itself when quit and takes the desktop with it for a moment.
        guard item.app.bundleID != "com.apple.finder" else { return NSSound.beep() }
        item.app.app.terminate()
    }
}
