import Cocoa
import ApplicationServices
import MacdowCore

/// A window the switcher can list.
final class AppWindow {
    let wid: CGWindowID
    let element: AXUIElement
    unowned let app: RunningApp
    var title = ""
    var size = CGSize.zero
    var isMinimized = false
    var isFullscreen = false
    /// Larger means focused more recently.
    var focusOrder: Int

    init(wid: CGWindowID, element: AXUIElement, app: RunningApp, focusOrder: Int) {
        self.wid = wid
        self.element = element
        self.app = app
        self.focusOrder = focusOrder
    }
}

/// A running app and the windows it owns.
///
/// `windows`, `activationOrder` and the scan bookkeeping belong to the main thread. `observer` and
/// `observedWindows` belong to `queue`, where every accessibility call to this app runs, so an app
/// that stops answering holds up only its own queue.
final class RunningApp {
    let pid: pid_t
    let app: NSRunningApplication
    let element: AXUIElement
    let queue: DispatchQueue
    let name: String
    let bundleID: String?
    lazy var icon: NSImage? = app.icon

    var windows = [AppWindow]()
    var activationOrder = 0
    var scanInFlight = false
    var scanRequested = false
    var failedScans = 0
    var hasScanned = false
    /// Windows already reported as not listed, so the verbose log names each one once.
    var leftOut = Set<CGWindowID>()
    var policyObservation: NSKeyValueObservation?

    var observer: AXObserver?
    var observedWindows = Set<CGWindowID>()

    init(_ app: NSRunningApplication) {
        self.app = app
        pid = app.processIdentifier
        element = AXUIElementCreateApplication(pid)
        queue = DispatchQueue(label: "macdow.app.\(pid)", qos: .userInitiated)
        name = app.localizedName ?? app.bundleIdentifier ?? "pid \(pid)"
        bundleID = app.bundleIdentifier
    }

    var isRegular: Bool { app.activationPolicy == .regular }
}

/// One entry of the switcher: a window, or an app that has none.
struct SwitcherItem {
    enum Key: Hashable {
        case window(CGWindowID)
        case app(pid_t)
    }

    let key: Key
    let pid: pid_t
    let window: AppWindow?
    let app: RunningApp
    let title: String
    let traits: EntryTraits
    /// Width / height of the window, nil for an app without one.
    let aspectRatio: CGFloat?
}

/// Keeps a list of every app's windows and the order they were last focused in.
///
/// The list is kept current by accessibility notifications rather than built when the switcher is
/// summoned: enumerating every app at that moment would make the switcher wait on the slowest one.
/// Any notification from an app triggers a re-read of that app's whole window list, so a missed or
/// reordered notification is repaired by the next one.
final class WindowTracker {
    private var apps = [pid_t: RunningApp]()
    /// Apps that cannot have windows yet, each kept alive for as long as it is being observed.
    private var pendingPolicy = [pid_t: (app: NSRunningApplication, observation: NSKeyValueObservation)]()
    private var workspaceObservation: NSKeyValueObservation?
    private var focusCounter = 0
    private var backCounter = -1_000_000
    /// Each focus advances the counter by this much, leaving room to slot windows in behind it.
    private static let focusStep = 1024
    private var windowsOpenedSinceFocus = 0
    /// The order windows were stacked in when tracking began, front first, standing in for the
    /// focus history from before macdow launched.
    private var initialOrder = [CGWindowID: Int]()
    private var changeScheduled = false
    private weak var focusedWindow: AppWindow?
    private(set) var frontPid: pid_t = 0

    /// Called on the main thread, at most once per run loop turn, after the list changed.
    var onChange: (() -> Void)?

    private static let ownPid = ProcessInfo.processInfo.processIdentifier
    private static let finderBundleID = "com.apple.finder"

    // MARK: Lifecycle

    func start() {
        AXUIElement.limitMessagingTime()
        recordInitialOrder()
        frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appVisibilityChanged(_:)), name: NSWorkspace.didHideApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appVisibilityChanged(_:)), name: NSWorkspace.didUnhideApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspaceObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.syncRunningApplications() }
        }
    }

    private func recordInitialOrder() {
        let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        var rank = -500_000
        for info in onScreen where (info[kCGWindowLayer] as? Int) == 0 {
            guard let wid = info[kCGWindowNumber] as? CGWindowID else { continue }
            initialOrder[wid] = rank
            rank -= 1
        }
    }

    private func syncRunningApplications() {
        let running = NSWorkspace.shared.runningApplications
        let alive = Set(running.map(\.processIdentifier))
        for pid in apps.keys where !alive.contains(pid) { remove(pid) }
        for pid in pendingPolicy.keys where !alive.contains(pid) { stopWaitingForPolicy(pid) }
        for app in running { adopt(app) }
    }

    /// Apps start out with the `prohibited` activation policy and switch to their real one while
    /// launching, so an app that cannot have windows yet is watched until its policy changes.
    private func adopt(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid > 0, pid != Self.ownPid, apps[pid] == nil, Self.canHaveWindows(app) else { return }
        guard app.activationPolicy != .prohibited else {
            guard pendingPolicy[pid] == nil else { return }
            let observation = app.observe(\.activationPolicy) { [weak self] app, _ in
                DispatchQueue.main.async { self?.adopt(app) }
            }
            pendingPolicy[pid] = (app, observation)
            return
        }
        stopWaitingForPolicy(pid)
        let tracked = RunningApp(app)
        tracked.policyObservation = app.observe(\.activationPolicy) { [weak self] _, _ in
            DispatchQueue.main.async { self?.notifyChange() }
        }
        apps[pid] = tracked
        scan(tracked)
        notifyChange()
    }

    /// Helper processes that draw inside another app's windows (a browser's web content, for one)
    /// connect to the WindowServer like apps do, but own no window of their own and do not answer
    /// accessibility calls, so each would cost a timeout per read.
    private static func canHaveWindows(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular || app.bundleURL?.pathExtension != "xpc"
    }

    /// The observation has to end before the app object is released, in that order.
    private func stopWaitingForPolicy(_ pid: pid_t) {
        guard let entry = pendingPolicy.removeValue(forKey: pid) else { return }
        entry.observation.invalidate()
    }

    private func remove(_ pid: pid_t) {
        guard let app = apps.removeValue(forKey: pid) else { return }
        app.policyObservation?.invalidate()
        app.policyObservation = nil
        app.queue.async {
            if let observer = app.observer {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
                app.observer = nil
            }
        }
        notifyChange()
    }

    // MARK: Notifications

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        frontPid = app.processIdentifier
        guard let tracked = apps[frontPid] else { return }
        tracked.activationOrder = focusCounter + 1
        scan(tracked)
        notifyChange()
    }

    @objc private func appVisibilityChanged(_ notification: Notification) {
        notifyChange()
    }

    /// `kAXWindows` only lists the windows on the Spaces being shown, so arriving on a Space is when
    /// its windows can be read.
    @objc private func spaceChanged() {
        refreshAll()
    }

    /// Re-reads the apps that have, or are likely to have, windows. A background agent with none is
    /// left to its own notifications: many never answer, and each read of one waits out a timeout.
    func refreshAll() {
        for app in apps.values where app.isRegular || !app.windows.isEmpty { scan(app) }
    }

    fileprivate func accessibilityNotification(pid: pid_t, name: String) {
        guard let app = apps[pid] else { return }
        if Log.verbose { Log.info("ax \(name) from \(app.name)") }
        // Titles change in bursts (a terminal running a command, a page loading).
        scan(app, after: name == kAXTitleChangedNotification ? 0.2 : 0)
    }

    private func notifyChange() {
        guard !changeScheduled else { return }
        changeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.changeScheduled = false
            self.onChange?()
        }
    }

    // MARK: Scanning

    private struct ScannedWindow {
        let wid: CGWindowID
        let element: AXUIElement
        var title = ""
        var role: String?
        var subrole: String?
        var isMinimized = false
        var isFullscreen = false
        /// In global coordinates with the origin at the top left of the main display.
        var frame: CGRect?
        var hasWindowButtons = false
        var level: Int?

        func facts(displays: [CGRect]) -> WindowFacts {
            let fillsDisplay = frame.map { frame in displays.contains { frame.contains($0) } } ?? false
            return WindowFacts(role: role, subrole: subrole, size: frame?.size, level: level, isFullscreen: isFullscreen,
                               fillsDisplay: fillsDisplay, hasWindowButtons: hasWindowButtons)
        }
    }

    private struct ScanResult {
        var succeeded = false
        var windows = [ScannedWindow]()
        var focused: CGWindowID?
        /// Known windows the app no longer lists that still exist on a Space not being shown.
        var onOtherSpaces = Set<CGWindowID>()
    }

    /// Re-reads the app's window list. Requests made while a read is running are folded into one
    /// follow-up read.
    private func scan(_ app: RunningApp, after delay: TimeInterval = 0) {
        guard !app.scanInFlight else {
            app.scanRequested = true
            return
        }
        app.scanInFlight = true
        app.scanRequested = false
        let known = Set(app.windows.map(\.wid))
        let firstScan = !app.hasScanned
        app.queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            let result = Self.read(app, known: known, findHidden: firstScan)
            DispatchQueue.main.async { self?.apply(result, to: app) }
        }
    }

    /// Runs on the app's queue.
    private static func read(_ app: RunningApp, known: Set<CGWindowID>, findHidden: Bool) -> ScanResult {
        var result = ScanResult()
        guard !app.app.isTerminated else { return result }
        ensureObserver(app)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app.element, kAXWindowsAttribute as CFString, &value)
        // An app with no accessibility support answers with an error that is not a timeout; it simply
        // has no windows to offer. A timeout or a failure to reach the app is worth another try.
        guard error != .cannotComplete, error != .apiDisabled, error != .invalidUIElement else { return result }
        result.succeeded = true
        var elements = value as? [AXUIElement] ?? []
        // Some apps leave their focused or main window out of the list.
        let focused = app.element.element(kAXFocusedWindowAttribute)
        for extra in [focused, app.element.element(kAXMainWindowAttribute)] {
            if let extra, !elements.contains(where: { CFEqual($0, extra) }) { elements.append(extra) }
        }
        result.focused = focused.flatMap(Private.windowID(of:))
        var seen = Set<CGWindowID>()
        for element in elements {
            guard let wid = Private.windowID(of: element), seen.insert(wid).inserted,
                  let window = describe(element, wid) else { continue }
            result.windows.append(window)
        }
        let visibleSpaces = Private.visibleSpaces()
        if findHidden {
            let hidden = windowsOnOtherSpaces(pid: app.pid, excluding: seen, visibleSpaces: visibleSpaces)
            for (wid, element) in Private.resolveElements(of: hidden, pid: app.pid) {
                guard seen.insert(wid).inserted, let window = describe(element, wid) else { continue }
                result.windows.append(window)
            }
        }
        applyLevels(&result.windows)
        for wid in known.subtracting(seen) where isOnOtherSpace(wid, visibleSpaces) {
            result.onOtherSpaces.insert(wid)
        }
        observeWindows(app, result.windows)
        return result
    }

    private static let windowAttributes = [
        kAXTitleAttribute, kAXRoleAttribute, kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen",
        kAXPositionAttribute, kAXSizeAttribute, kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute,
    ]

    private static func describe(_ element: AXUIElement, _ wid: CGWindowID) -> ScannedWindow? {
        guard let values = element.values(windowAttributes) else { return nil }
        var window = ScannedWindow(wid: wid, element: element)
        window.title = values[0] as? String ?? ""
        window.role = values[1] as? String
        window.subrole = values[2] as? String
        window.isMinimized = (values[3] as? NSNumber)?.boolValue ?? false
        window.isFullscreen = (values[4] as? NSNumber)?.boolValue ?? false
        if let origin = axPoint(values[5]), let size = axSize(values[6]) { window.frame = CGRect(origin: origin, size: size) }
        window.hasWindowButtons = values[7...9].contains { $0 != nil }
        return window
    }

    /// The WindowServer level of each window: 0 for ordinary windows, higher for panels and overlays.
    private static func applyLevels(_ windows: inout [ScannedWindow]) {
        guard !windows.isEmpty else { return }
        var ids = windows.map { UnsafeRawPointer(bitPattern: UInt($0.wid)) }
        guard let array = CFArrayCreate(nil, &ids, ids.count, nil),
              let infos = CGWindowListCreateDescriptionFromArray(array) as? [[CFString: Any]] else { return }
        var levels = [CGWindowID: Int]()
        for info in infos {
            if let wid = info[kCGWindowNumber] as? CGWindowID, let level = info[kCGWindowLayer] as? Int { levels[wid] = level }
        }
        for index in windows.indices { windows[index].level = levels[windows[index].wid] }
    }

    private static func isOnOtherSpace(_ wid: CGWindowID, _ visibleSpaces: Set<UInt64>) -> Bool {
        let spaces = Private.spaces(of: wid)
        return !spaces.isEmpty && !visibleSpaces.isEmpty && visibleSpaces.isDisjoint(with: spaces)
    }

    /// Ordinary-level windows of the app that accessibility did not list and that sit on a Space no
    /// display is showing: the ones only a lookup by element id can reach.
    private static func windowsOnOtherSpaces(pid: pid_t, excluding seen: Set<CGWindowID>, visibleSpaces: Set<UInt64>) -> Set<CGWindowID> {
        guard !visibleSpaces.isEmpty,
              let infos = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
        else { return [] }
        var result = Set<CGWindowID>()
        for info in infos {
            guard (info[kCGWindowOwnerPID] as? pid_t) == pid, (info[kCGWindowLayer] as? Int) == 0,
                  let wid = info[kCGWindowNumber] as? CGWindowID, !seen.contains(wid),
                  let bounds = info[kCGWindowBounds] as? [String: Any],
                  (bounds["Width"] as? CGFloat ?? 0) >= WindowRules.minimumSize.width,
                  (bounds["Height"] as? CGFloat ?? 0) >= WindowRules.minimumSize.height,
                  isOnOtherSpace(wid, visibleSpaces) else { continue }
            result.insert(wid)
        }
        return result
    }

    // MARK: Observing

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXApplicationActivatedNotification, kAXApplicationHiddenNotification, kAXApplicationShownNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification,
    ]

    private static let observerCallback: AXObserverCallback = { _, _, notification, context in
        let pid = pid_t(Int(bitPattern: context))
        let name = notification as String
        DispatchQueue.main.async { AppDelegate.shared.tracker.accessibilityNotification(pid: pid, name: name) }
    }

    /// Runs on the app's queue. The observer's callbacks are delivered on the main run loop.
    private static func ensureObserver(_ app: RunningApp) {
        guard app.observer == nil else { return }
        var observer: AXObserver?
        guard AXObserverCreate(app.pid, observerCallback, &observer) == .success, let observer else { return }
        let context = UnsafeMutableRawPointer(bitPattern: Int(app.pid))
        var subscribed = false
        for notification in appNotifications {
            let error = AXObserverAddNotification(observer, app.element, notification as CFString, context)
            if error == .success || error == .notificationAlreadyRegistered { subscribed = true }
        }
        // Nothing registered means the app was not ready to answer; the next scan tries again.
        guard subscribed else { return }
        app.observer = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private static func observeWindows(_ app: RunningApp, _ windows: [ScannedWindow]) {
        guard let observer = app.observer else { return }
        let context = UnsafeMutableRawPointer(bitPattern: Int(app.pid))
        for window in windows where !app.observedWindows.contains(window.wid) {
            var registered = true
            for notification in windowNotifications {
                let error = AXObserverAddNotification(observer, window.element, notification as CFString, context)
                // A launching app can refuse for a moment. Leaving the window unmarked makes the
                // next scan try again; otherwise its closing would never be heard.
                if notification == kAXUIElementDestroyedNotification, error != .success, error != .notificationAlreadyRegistered {
                    registered = false
                }
            }
            if registered { app.observedWindows.insert(window.wid) }
        }
        // Window ids are not reused soon, but the set must not grow for the life of a long-running app.
        if app.observedWindows.count > 512 {
            app.observedWindows = Set(windows.map(\.wid))
        }
    }

    // MARK: Applying

    /// The bounds of every display, in the coordinate space accessibility reports window frames in.
    private static func displayBounds() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }

    private func apply(_ result: ScanResult, to app: RunningApp) {
        app.scanInFlight = false
        guard apps[app.pid] === app else { return }
        defer { if app.scanRequested { scan(app) } }
        guard result.succeeded else {
            // An app that is still launching does not answer yet.
            app.failedScans += 1
            if app.failedScans <= 6 {
                let delay = 0.25 * pow(2, Double(app.failedScans - 1))
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak app] in
                    guard let self, let app, self.apps[app.pid] === app else { return }
                    self.scan(app)
                }
            }
            return
        }
        app.failedScans = 0
        app.hasScanned = true
        if Log.verbose, app.isRegular {
            Log.info("scan \(app.name): \(result.windows.map { "\($0.wid)" }.joined(separator: ",")) elsewhere: \(result.onOtherSpaces)")
        }
        var changed = false
        var existing = [CGWindowID: AppWindow]()
        for window in app.windows { existing[window.wid] = window }
        var windows = [AppWindow]()
        let displays = Self.displayBounds()
        for scanned in result.windows {
            let facts = scanned.facts(displays: displays)
            guard WindowRules.isSwitchTarget(facts) else {
                if Log.verbose, app.leftOut.insert(scanned.wid).inserted {
                    Log.info("left out \(scanned.wid) of \(app.name): \(facts) \"\(scanned.title)\"")
                }
                continue
            }
            let window: AppWindow
            if let known = existing.removeValue(forKey: scanned.wid) {
                window = known
            } else {
                window = AppWindow(wid: scanned.wid, element: scanned.element, app: app,
                                       focusOrder: orderForNewWindow(scanned.wid, of: app))
                changed = true
            }
            let size = scanned.frame?.size ?? window.size
            if window.title != scanned.title || window.isMinimized != scanned.isMinimized
                || window.isFullscreen != scanned.isFullscreen || window.size != size {
                window.title = scanned.title
                window.isMinimized = scanned.isMinimized
                window.isFullscreen = scanned.isFullscreen
                window.size = size
                changed = true
            }
            windows.append(window)
        }
        for window in existing.values {
            if result.onOtherSpaces.contains(window.wid) {
                windows.append(window)
            } else {
                changed = true
            }
        }
        app.windows = windows
        if app.pid == frontPid, let focused = result.focused, let window = windows.first(where: { $0.wid == focused }) {
            changed = markFocused(window) || changed
        }
        if changed { notifyChange() }
    }

    /// Where a window that has just appeared goes before it has ever been focused. One opened by
    /// the app in front (several documents opened together) sits right behind the focused window.
    /// One opened by a background app goes behind everything the user has been using.
    private func orderForNewWindow(_ wid: CGWindowID, of app: RunningApp) -> Int {
        if let initial = initialOrder.removeValue(forKey: wid) { return initial }
        if app.pid == frontPid, windowsOpenedSinceFocus < Self.focusStep - 1 {
            windowsOpenedSinceFocus += 1
            return focusCounter - windowsOpenedSinceFocus
        }
        backCounter -= 1
        return backCounter
    }

    @discardableResult
    private func markFocused(_ window: AppWindow) -> Bool {
        guard focusedWindow !== window else { return false }
        focusedWindow = window
        focusCounter += Self.focusStep
        windowsOpenedSinceFocus = 0
        window.focusOrder = focusCounter
        return true
    }

    /// Records a focus the switcher itself is about to make, so that switching again right away
    /// already sees the new order instead of waiting for the app to report it.
    func noteFocused(_ item: SwitcherItem) {
        if let window = item.window {
            markFocused(window)
        } else {
            focusCounter += Self.focusStep
            item.app.activationOrder = focusCounter
        }
    }

    // MARK: Snapshot

    /// The entries to list, already filtered and ordered.
    func items(scope: SwitcherScope, settings: Settings) -> [SwitcherItem] {
        var all = [SwitcherItem]()
        // A fixed order going in, so entries that tie (apps that were never activated) do not move
        // around between one summon and the next.
        for app in apps.values.sorted(by: { $0.pid < $1.pid }) where !app.app.isTerminated {
            let hidden = app.app.isHidden
            for window in app.windows {
                let traits = EntryTraits(pid: app.pid, focusOrder: window.focusOrder, isMinimized: window.isMinimized,
                                         isHidden: hidden, isFullscreen: window.isFullscreen)
                let ratio = window.size.height > 0 ? window.size.width / window.size.height : 1.6
                all.append(SwitcherItem(key: .window(window.wid), pid: app.pid, window: window, app: app,
                                        title: window.title.isEmpty ? app.name : window.title, traits: traits, aspectRatio: ratio))
            }
            // Finder always runs; without a window it is the desktop, not somewhere to switch to.
            if app.windows.isEmpty, app.isRegular, app.hasScanned, app.bundleID != Self.finderBundleID {
                let traits = EntryTraits(pid: app.pid, focusOrder: app.activationOrder, isHidden: hidden, isWindowless: true)
                all.append(SwitcherItem(key: .app(app.pid), pid: app.pid, window: nil, app: app,
                                        title: app.name, traits: traits, aspectRatio: nil))
            }
        }
        return Ordering.arrange(all, scope: scope, settings: settings) { $0.traits }
    }

    /// Whether `item` is the window that has keyboard focus right now.
    func isFocused(_ item: SwitcherItem) -> Bool {
        guard item.pid == frontPid, let window = item.window else { return false }
        return window === focusedWindow
    }

    var trackedWindowIDs: Set<CGWindowID> {
        var ids = Set<CGWindowID>()
        for app in apps.values { for window in app.windows { ids.insert(window.wid) } }
        return ids
    }

    func debugDescription() -> String {
        var lines = [String]()
        for item in items(scope: .allApps, settings: Settings()) {
            var flags = [String]()
            if item.traits.isMinimized { flags.append("minimized") }
            if item.traits.isHidden { flags.append("hidden") }
            if item.traits.isFullscreen { flags.append("fullscreen") }
            if item.traits.isWindowless { flags.append("windowless") }
            let wid = item.window.map { String($0.wid) } ?? "-"
            let size = item.window.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "-"
            lines.append("\(item.traits.focusOrder)\t\(wid)\t\(item.app.name)\t\(size)\t\(flags.joined(separator: ","))\t\(item.title)")
        }
        lines.append("apps tracked: \(apps.count), front pid: \(frontPid)")
        return lines.joined(separator: "\n")
    }
}
