import Cocoa
import Carbon.HIToolbox
import MacdowCore

/// Runs a switching session: from the shortcut being pressed, through cycling, to the hold
/// modifier being released.
final class SwitcherController {
    private final class Session {
        let scope: SwitcherScope
        var items: [SwitcherItem]
        var selected: Int
        var layout: GridLayout?
        var isShown = false
        var showWork: DispatchWorkItem?
        var captureWork: DispatchWorkItem?
        /// The pointer position when the panel appeared. The pointer has to leave it before hovering
        /// selects anything, or a panel that opens under a resting pointer would steal the selection.
        var pointerOrigin = NSEvent.mouseLocation
        var pointerHasMoved = false
        /// Stays open without the hold modifier. Used to inspect the panel during development.
        var isPinned = false

        init(scope: SwitcherScope, items: [SwitcherItem], selected: Int) {
            self.scope = scope
            self.items = items
            self.selected = selected
        }
    }

    var settings: Settings
    private let tracker: WindowTracker
    private let hotkeys: Hotkeys
    private let thumbnails = Thumbnails()
    private lazy var panel = makePanel()
    private var session: Session?
    private var watchdog: Timer?
    private var repeatTimer: Timer?

    var isActive: Bool { session != nil }

    init(settings: Settings, tracker: WindowTracker, hotkeys: Hotkeys) {
        self.settings = settings
        self.tracker = tracker
        self.hotkeys = hotkeys
        hotkeys.onShortcut = { [weak self] shortcut, pressed in self?.shortcut(shortcut, pressed: pressed) }
        hotkeys.onModifiersChanged = { [weak self] in self?.commitIfReleased() }
        hotkeys.onEscape = { [weak self] in self?.cancel() }
        tracker.onChange = { [weak self] in self?.windowsChanged() }
    }

    private func makePanel() -> SwitcherPanel {
        let panel = SwitcherPanel()
        panel.onHover = { [weak self] index in self?.hover(index) }
        panel.onClick = { [weak self] index in self?.click(index) }
        panel.holdsKey = { [weak self] in self?.session?.isShown == true }
        return panel
    }

    // MARK: Input

    private func shortcut(_ shortcut: Hotkeys.Shortcut, pressed: Bool) {
        guard pressed else {
            stopRepeating()
            return
        }
        if Log.verbose { Log.info("shortcut \(shortcut)") }
        step(shortcut)
        stopRepeating()
        // A quick tap has already switched and ended the session; there is nothing left to repeat.
        guard session != nil else { return }
        // A hotkey reports one press however long the key is held, so auto-repeat is ours to produce.
        let timer = Timer(fire: Date(timeIntervalSinceNow: NSEvent.keyRepeatDelay), interval: max(NSEvent.keyRepeatInterval, 0.03), repeats: true) { [weak self] _ in
            guard let self, self.session != nil else { return }
            self.move(shortcut.isBackward ? .previous : .next)
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func step(_ shortcut: Hotkeys.Shortcut) {
        if session == nil {
            begin(scope: shortcut.isActiveAppOnly ? .app(pid: tracker.frontPid) : .allApps, backward: shortcut.isBackward)
        } else {
            move(shortcut.isBackward ? .previous : .next)
        }
    }

    private func stopRepeating() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    /// Handles a key pressed while the panel has keyboard focus. Returns whether it was consumed.
    ///
    /// Every key is consumed while a session is running: with the hold modifier down, a stray key
    /// would otherwise be a shortcut in whatever app is behind the panel.
    func keyDown(_ event: NSEvent) -> Bool {
        guard session != nil else { return false }
        let shift = event.modifierFlags.contains(.shift)
        switch Int(event.keyCode) {
        case kVK_RightArrow: move(.next)
        case kVK_LeftArrow: move(.previous)
        case kVK_DownArrow: move(.down)
        case kVK_UpArrow: move(.up)
        case kVK_Tab, kVK_ANSI_Grave: move(shift ? .previous : .next)
        case kVK_Escape: cancel()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: commit()
        default:
            // Acting on a held key would close or quit one window after another.
            guard !event.isARepeat else { break }
            switch Int(event.keyCode) {
            case kVK_ANSI_W: act(WindowActions.close)
            case kVK_ANSI_M: act(WindowActions.toggleMinimized)
            case kVK_ANSI_F: act(WindowActions.toggleFullscreen)
            case kVK_ANSI_H: act(WindowActions.toggleHidden)
            case kVK_ANSI_Q: act(WindowActions.quit)
            default: break
            }
        }
        return true
    }

    private func act(_ action: (SwitcherItem) -> Void) {
        guard let session, session.items.indices.contains(session.selected) else { return }
        action(session.items[session.selected])
    }

    // MARK: Session

    private func begin(scope: SwitcherScope, backward: Bool, pinned: Bool = false) {
        let items = tracker.items(scope: scope, settings: settings)
        guard !items.isEmpty else { return }
        let selected = Ordering.initialSelection(count: items.count, firstIsFocused: tracker.isFocused(items[0]), backward: backward)
        let session = Session(scope: scope, items: items, selected: selected)
        session.isPinned = pinned
        self.session = session
        Log.info("session began: \(items.count) entries, selected \(selected)")
        hotkeys.setSessionActive(true)
        // The list is kept current by notifications; re-reading here repairs anything they missed,
        // and the panel updates if the answer differs from what is already shown.
        tracker.refreshAll()
        // The hold modifier can already be up by the time the press is delivered: a quick tap means
        // "go to the previous window", with nothing to show.
        guard pinned || settings.holdModifier.isDown else { return commit() }
        startWatchdog()
        let delay = settings.displayDelayMs
        let show = DispatchWorkItem { [weak self] in self?.show() }
        session.showWork = show
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: show)
        // Capturing starts ahead of the panel so the images are usually there when it appears, but
        // not at once: a quick tap ends the session within a few tens of milliseconds and never
        // shows them.
        let capture = DispatchWorkItem { [weak self] in
            guard let self, let session = self.session, let geometry = self.geometry(for: session.items) else { return }
            self.captureThumbnails(session, geometry)
        }
        session.captureWork = capture
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay / 2), execute: capture)
    }

    /// Opens the switcher and leaves it open for `seconds`, without any key held. With an app
    /// name, lists that app's windows only, waiting a little for them to be read if this is right
    /// after launch.
    func demo(seconds: TimeInterval, appNamed name: String? = nil, attemptsLeft: Int = 20) {
        var scope = SwitcherScope.allApps
        if let name {
            guard let item = tracker.items(scope: .allApps, settings: settings).first(where: { $0.app.name == name && $0.window != nil }) else {
                guard attemptsLeft > 0 else { return NSApp.terminate(nil) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.demo(seconds: seconds, appNamed: name, attemptsLeft: attemptsLeft - 1)
                }
                return
            }
            scope = .app(pid: item.pid)
        }
        begin(scope: scope, backward: false, pinned: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.cancel()
            NSApp.terminate(nil)
        }
    }

    /// Switches to the first entry belonging to the app with this name, as choosing it in the
    /// switcher would. Returns false if there is none.
    func switchTo(appNamed name: String) -> Bool {
        guard let item = tracker.items(scope: .allApps, settings: settings).first(where: { $0.app.name == name }) else { return false }
        Log.info("switching to \(item.app.name)" + (Log.verbose ? ": \(item.title)" : ""))
        tracker.noteFocused(item)
        WindowActions.focus(item)
        return true
    }

    private func targetScreen() -> NSScreen? {
        switch settings.showOnScreen {
        case .active: return NSScreen.main ?? NSScreen.screens.first
        case .menubar: return NSScreen.screens.first
        case .mouse:
            let location = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(location) } ?? NSScreen.main
        }
    }

    private struct Geometry {
        let screen: NSScreen
        let maxSize: CGSize
        let metrics: GridMetrics
        let layout: GridLayout
    }

    private func geometry(for items: [SwitcherItem]) -> Geometry? {
        guard let screen = targetScreen() else { return nil }
        let metrics = GridMetrics.metrics(for: settings.size, screen: screen.frame.size)
        // Up to the free area of the display, less a margin on every side.
        let area = screen.visibleFrame.insetBy(dx: 40, dy: 40)
        let maxSize = CGSize(width: area.width.rounded(.down), height: area.height.rounded(.down))
        let layout = GridLayout.compute(aspectRatios: items.map(\.aspectRatio), maxSize: maxSize, metrics: metrics)
        return Geometry(screen: screen, maxSize: maxSize, metrics: metrics, layout: layout)
    }

    private func show() {
        guard let session, !session.isShown, let geometry = geometry(for: session.items) else { return }
        session.layout = geometry.layout
        session.isShown = true
        session.pointerOrigin = NSEvent.mouseLocation
        session.pointerHasMoved = false
        panel.present(session.items, layout: geometry.layout, selected: session.selected, on: geometry.screen,
                      maxSize: geometry.maxSize, metrics: geometry.metrics, theme: settings.theme, thumbnail: thumbnail)
    }

    private func thumbnail(_ item: SwitcherItem) -> CGImage? {
        item.window.flatMap { thumbnails.image(for: $0.wid) }
    }

    private func captureThumbnails(_ session: Session, _ geometry: Geometry) {
        let scale = geometry.screen.backingScaleFactor
        let pixelSize = CGSize(width: geometry.layout.maxThumbnailWidth * scale, height: geometry.layout.thumbnailHeight * scale)
        // The selected window first: it is the one being looked at.
        var requests = session.items.compactMap { item in
            item.window.map { Thumbnails.Request(wid: $0.wid, height: $0.size.height) }
        }
        if let first = session.items[session.selected].window?.wid, let index = requests.firstIndex(where: { $0.wid == first }) {
            requests.swapAt(0, index)
        }
        thumbnails.refresh(requests, fitting: pixelSize) { [weak self] wid in
            guard let self, self.session?.isShown == true else { return }
            self.panel.setThumbnail(self.thumbnails.image(for: wid), for: .window(wid))
        }
    }

    private func move(_ direction: GridLayout.Direction) {
        guard let session, !session.items.isEmpty else { return }
        let count = session.items.count
        let next: Int
        if let layout = session.layout {
            next = layout.move(from: session.selected, direction)
        } else {
            // Not on screen yet, so there are no rows to move between.
            let delta = direction == .previous || direction == .up ? -1 : 1
            next = (session.selected + delta + count) % count
        }
        select(next)
    }

    private func select(_ index: Int) {
        guard let session, session.items.indices.contains(index) else { return }
        if Log.verbose, session.selected != index { Log.info("selected \(index)") }
        session.selected = index
        if session.isShown { panel.select(index) }
    }

    private func hover(_ index: Int) {
        guard let session, settings.mouseHover else { return }
        if !session.pointerHasMoved {
            let location = NSEvent.mouseLocation
            guard hypot(location.x - session.pointerOrigin.x, location.y - session.pointerOrigin.y) > 4 else { return }
            session.pointerHasMoved = true
        }
        if Log.verbose, session.selected != index { Log.info("pointer over \(index)") }
        select(index)
    }

    private func click(_ index: Int) {
        select(index)
        commit()
    }

    private func commitIfReleased() {
        guard let session, !session.isPinned, !settings.holdModifier.isDown else { return }
        commit()
    }

    private func commit() {
        guard let session, session.items.indices.contains(session.selected) else { return cancel() }
        let item = session.items[session.selected]
        Log.info("switching to \(item.app.name)" + (Log.verbose ? ": \(item.title)" : ""))
        end()
        tracker.noteFocused(item)
        WindowActions.focus(item)
    }

    func cancel() {
        guard session != nil else { return }
        Log.info("cancelled")
        end()
    }

    private func end() {
        session?.showWork?.cancel()
        session?.captureWork?.cancel()
        session = nil
        watchdog?.invalidate()
        watchdog = nil
        stopRepeating()
        hotkeys.setSessionActive(false)
        thumbnails.cancelPending()
        panel.dismiss()
    }

    /// The release of the hold modifier normally arrives through the event tap. If that event is
    /// ever lost, the switcher would stay open with nothing to close it, so while a session is
    /// running the modifier's real state is also checked directly.
    private func startWatchdog() {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.commitIfReleased() }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    // MARK: Changes while open

    private func windowsChanged() {
        thumbnails.prune(keeping: tracker.trackedWindowIDs)
        guard let session else { return }
        let items = tracker.items(scope: session.scope, settings: settings)
        guard !items.isEmpty else { return cancel() }
        let selectedKey = session.items.indices.contains(session.selected) ? session.items[session.selected].key : nil
        session.items = items
        session.selected = items.firstIndex { $0.key == selectedKey } ?? min(session.selected, items.count - 1)
        guard session.isShown, let geometry = geometry(for: items) else { return }
        session.layout = geometry.layout
        panel.update(items, layout: geometry.layout, selected: session.selected, on: geometry.screen,
                     maxSize: geometry.maxSize, metrics: geometry.metrics, thumbnail: thumbnail)
        captureThumbnails(session, geometry)
    }
}
