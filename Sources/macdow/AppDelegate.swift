import Cocoa
import MacdowCore

/// Options given on the command line. They override the saved settings for one run and are meant
/// for development: `--hold option` lets macdow run next to another switcher that owns ⌘⇥.
struct LaunchOptions {
    var hold: HoldModifier?
    var dump = false
    var demoSeconds: TimeInterval?
    /// With `--demo`, lists only the windows of the app with this name.
    var only: String?
    var verbose = false
    /// Opens a window right after launch: `settings` or `permissions`.
    var show: String?
    /// Switches to the first entry of the app with this name, then quits. A test of the switch
    /// itself that does not depend on key presses or on where the entry is in the list.
    var switchTo: String?

    init(arguments: [String]) {
        var iterator = arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--hold": hold = iterator.next().flatMap(HoldModifier.init(rawValue:))
            case "--dump": dump = true
            case "--demo": demoSeconds = iterator.next().flatMap(TimeInterval.init) ?? 3
            case "--only": only = iterator.next()
            case "--verbose": verbose = true
            case "--show": show = iterator.next()
            case "--switch-to": switchTo = iterator.next()
            default: break
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) static var shared: AppDelegate!

    let tracker = WindowTracker()
    let hotkeys = Hotkeys()
    private var switcher: SwitcherController?
    private let statusItem = StatusItem()
    private let settingsWindow = SettingsWindow()
    private let permissionsWindow = PermissionsWindow()
    private let options = LaunchOptions(arguments: CommandLine.arguments)
    private var settings = Settings()
    private var signalSources = [DispatchSourceSignal]()
    private var isRunning = false
    private var isTerminating = false

    override init() {
        super.init()
        Self.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.verbose = options.verbose
        handOverToRunningInstance { [self] handedOver in
            if handedOver {
                NSApp.terminate(nil)
            } else {
                launch()
            }
        }
    }

    private func launch() {
        settings = effectiveSettings()
        ExitGuard.install(signalSources: &signalSources)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(answerSecondInstance), name: Self.showSettingsRequest, object: nil)
        permissionsWindow.onAccessibilityGranted = { [weak self] in self?.start() }
        if PermissionsWindow.hasAccessibility {
            start()
        } else {
            permissionsWindow.show()
        }
    }

    /// Two instances would both register the shortcuts, so a second launch asks the first to open
    /// its settings and quits, which is also what opening the app from Finder does while it is
    /// running. It quits only once the first has answered. An instance on its way out is still
    /// listed for a moment (the system quits and reopens the app when the Screen Recording
    /// permission changes) but does not answer, and this launch then carries on as the only one.
    private func handOverToRunningInstance(completion: @escaping (_ handedOver: Bool) -> Void) {
        guard !others().isEmpty else { return completion(false) }
        let center = DistributedNotificationCenter.default()
        var decided = false
        var observer: NSObjectProtocol?
        func decide(_ handedOver: Bool) {
            guard !decided else { return }
            decided = true
            if let observer { center.removeObserver(observer) }
            completion(handedOver)
        }
        observer = center.addObserver(forName: Self.showSettingsReply, object: nil, queue: .main) { _ in decide(true) }
        center.postNotificationName(Self.showSettingsRequest, object: nil, deliverImmediately: true)
        // No answer: gone by now means it was quitting. Still there means it is running but busy,
        // and two instances would be worse than none starting.
        func check(_ remaining: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                guard !decided else { return }
                if others().isEmpty {
                    decide(false)
                } else if remaining > 0 {
                    check(remaining - 1)
                } else {
                    decide(true)
                }
            }
        }
        check(5)
    }

    private func others() -> [NSRunningApplication] {
        guard let bundleID = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }
    }

    @objc private func answerSecondInstance() {
        guard !isTerminating else { return }
        DistributedNotificationCenter.default().postNotificationName(Self.showSettingsReply, object: nil, deliverImmediately: true)
        if isRunning {
            showSettings()
        } else {
            permissionsWindow.show()
        }
    }

    private static let showSettingsRequest = Notification.Name(SettingsStore.bundleID + ".showSettings")
    private static let showSettingsReply = Notification.Name(SettingsStore.bundleID + ".showSettings.reply")

    private func effectiveSettings() -> Settings {
        var settings = SettingsStore.load()
        if let hold = options.hold { settings.holdModifier = hold }
        return settings
    }

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        tracker.start()
        switcher = SwitcherController(settings: settings, tracker: tracker, hotkeys: hotkeys)
        if !hotkeys.startTaps() { Log.error("could not create the event taps") }
        hotkeys.register(settings)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.switcher?.keyDown(event) == true ? nil : event
        }
        statusItem.setVisible(settings.menubarIcon)
        LoginItem.set(settings.startAtLogin)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: SettingsStore.didChange, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(reassertShortcuts(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(reassertShortcuts(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        Log.info("started, hold modifier: \(settings.holdModifier.rawValue)")
        if options.show == "settings" { showSettings() }
        if options.show == "permissions" { showPermissions() }
        if options.verbose { dumpOnSignal() }
        if options.dump {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                print(tracker.debugDescription())
                NSApp.terminate(nil)
            }
        } else if let seconds = options.demoSeconds {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in switcher?.demo(seconds: seconds, appNamed: options.only) }
        } else if let name = options.switchTo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
                if switcher?.switchTo(appNamed: name) != true { print("no entry for \(name)") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
            }
        } else if options.hold == nil {
            offerScreenRecordingOnce()
        }
    }

    /// `kill -USR1 <pid>` prints the tracked windows, for inspecting a running instance.
    private func dumpOnSignal() {
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            Log.info("windows:\n" + self.tracker.debugDescription())
        }
        source.resume()
        signalSources.append(source)
    }

    @objc private func settingsChanged() {
        let updated = effectiveSettings()
        guard updated != settings else { return }
        let shortcutsChanged = updated.holdModifier != settings.holdModifier || updated.activeAppShortcut != settings.activeAppShortcut
        settings = updated
        switcher?.cancel()
        switcher?.settings = updated
        if shortcutsChanged { hotkeys.register(updated) }
        statusItem.setVisible(updated.menubarIcon)
        LoginItem.set(updated.startAtLogin)
    }

    /// The system's ⌘⇥ is a setting any process can change. A tool that turned it off for its own
    /// use turns it back on when it quits, and a wake from sleep can do the same on some setups;
    /// either would hand the shortcut back to the Dock while macdow is still running. Turning it
    /// off again is cheap and has no effect when it is already off, so it is simply repeated
    /// whenever an app quits or the Mac wakes.
    @objc private func reassertShortcuts(_ notification: Notification) {
        guard isRunning, settings.holdModifier == .command else { return }
        Private.setNativeCommandTab(enabled: false)
    }

    /// Without Screen Recording the switcher still works, with app icons in place of window images.
    /// That is easy to mistake for a bug, so the first launch without it points at the permission.
    private func offerScreenRecordingOnce() {
        guard !Thumbnails.hasPermission, !SettingsStore.didOfferScreenRecording else { return }
        SettingsStore.didOfferScreenRecording = true
        permissionsWindow.show()
    }

    @objc func showSettings() {
        settingsWindow.show(settings)
    }

    @objc func showPermissions() {
        permissionsWindow.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if isRunning { showSettings() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        isTerminating = true
        hotkeys.unregister()
    }
}

/// Makes sure the system's ⌘⇥ is handed back however macdow exits.
///
/// Turning the native shortcut off outlives the process, so a crash that skipped the normal
/// shutdown would leave the user with no ⌘⇥ at all. Three layers cover it: ordinary termination,
/// signals that end the process, and a flag saved on disk that the next launch acts on.
enum ExitGuard {
    static func install(signalSources: inout [DispatchSourceSignal]) {
        if SettingsStore.nativeCommandTabDisabled {
            Private.setNativeCommandTab(enabled: true)
            SettingsStore.nativeCommandTabDisabled = false
        }
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
        for number in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGTRAP, SIGFPE] {
            signal(number) { number in
                Private.setNativeCommandTab(enabled: true)
                signal(number, SIG_DFL)
                raise(number)
            }
        }
    }
}
