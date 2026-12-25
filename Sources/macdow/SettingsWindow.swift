import Cocoa
import MacdowCore

/// The settings window. Every change is saved and applied at once.
final class SettingsWindow: NSObject {
    private var window: NSWindow?
    private var settings = Settings()
    private var handlers = [Int: (NSControl, inout Settings) -> Void]()
    private var nextTag = 1

    func show(_ current: Settings) {
        settings = current
        handlers.removeAll()
        let window = self.window ?? makeWindow()
        self.window = window
        window.contentView = makeContent()
        window.setContentSize(window.contentView?.fittingSize ?? NSSize(width: 520, height: 560))
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = L("macdow Settings")
        window.isReleasedWhenClosed = false
        return window
    }

    private func makeContent() -> NSView {
        let hold = settings.holdModifier.symbol
        let visibility: [(Visibility, String)] = [
            (.show, L("Show")), (.atEnd, L("Show at the end")), (.hide, L("Hide")),
        ]
        var rows = [[NSView]]()
        rows.append(header(L("Shortcuts")))
        rows.append([label(L("Hold key")), popup(
            [(HoldModifier.command, "⌘ Command"), (.option, "⌥ Option"), (.control, "⌃ Control")],
            settings.holdModifier) { $0.holdModifier = $1 }])
        rows.append([label(L("Switch windows")), value("\(hold) + Tab   (\(hold) + ⇧ + Tab: \(L("backward")))")])
        rows.append([label(L("Switch within the app")), checkbox(
            "\(hold) + `", settings.activeAppShortcut) { $0.activeAppShortcut = $1 }])
        rows.append(header(L("Appearance")))
        rows.append([label(L("Size")), popup(
            [(SwitcherSize.small, L("Small")), (.medium, L("Medium")), (.large, L("Large"))],
            settings.size) { $0.size = $1 }])
        rows.append([label(L("Theme")), popup(
            [(Theme.system, L("System")), (.light, L("Light")), (.dark, L("Dark"))],
            settings.theme) { $0.theme = $1 }])
        rows.append([label(L("Show on")), popup(
            [(ShowOnScreen.active, L("Active screen")), (.mouse, L("Screen with the pointer")),
             (.menubar, L("Screen with the menu bar"))],
            settings.showOnScreen) { $0.showOnScreen = $1 }])
        var delays = [0, 50, 100, 150, 200, 300, 500]
        if !delays.contains(settings.displayDelayMs) { delays = (delays + [settings.displayDelayMs]).sorted() }
        rows.append([label(L("Display delay")), popup(
            delays.map { ($0, "\($0) ms") }, settings.displayDelayMs) { $0.displayDelayMs = $1 }])
        rows.append([label(L("Pointer")), checkbox(
            L("Select the window under the pointer"), settings.mouseHover) { $0.mouseHover = $1 }])
        rows.append(header(L("What to list")))
        rows.append([label(L("Minimized windows")), popup(visibility, settings.minimizedWindows) { $0.minimizedWindows = $1 }])
        rows.append([label(L("Windows of hidden apps")), popup(visibility, settings.hiddenWindows) { $0.hiddenWindows = $1 }])
        rows.append([label(L("Full-screen windows")), popup(visibility, settings.fullscreenWindows) { $0.fullscreenWindows = $1 }])
        rows.append([label(L("Apps without windows")), popup(visibility, settings.windowlessApps) { $0.windowlessApps = $1 }])
        rows.append(header(L("General")))
        rows.append([label(""), checkbox(L("Show icon in the menu bar"), settings.menubarIcon) { $0.menubarIcon = $1 }])
        let login = checkbox(L("Start at login"), settings.startAtLogin) { $0.startAtLogin = $1 }
        login.isEnabled = LoginItem.isAvailable
        rows.append([label(""), login])
        let grid = NSGridView(views: rows)
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 9
        grid.columnSpacing = 12
        for (index, row) in rows.enumerated() where row.count == 1 {
            grid.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2), verticalRange: NSRange(location: index, length: 1))
            grid.cell(atColumnIndex: 0, rowIndex: index).xPlacement = .leading
            grid.row(at: index).topPadding = index == 0 ? 0 : 10
        }
        let help = NSTextField(wrappingLabelWithString: L("While the switcher is open: ← → ↑ ↓ move · Esc cancel · W close · M minimize · F full screen · H hide app · Q quit app"))
        help.textColor = .secondaryLabelColor
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        // The key list is one long line in most languages. It wraps to the width of the controls
        // above it and never widens the window on its own.
        help.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let stack = NSStackView(views: [grid, help])
        if let version = Self.versionText {
            let label = NSTextField(labelWithString: version)
            label.textColor = .tertiaryLabelColor
            label.font = help.font
            label.isSelectable = true
            stack.addArrangedSubview(label)
            stack.setCustomSpacing(6, after: help)
        }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 28, bottom: 22, right: 28)
        stack.translatesAutoresizingMaskIntoConstraints = false
        help.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        grid.widthAnchor.constraint(greaterThanOrEqualToConstant: 440).isActive = true
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        return content
    }

    /// The version to quote in a bug report. The bare executable has none.
    private static var versionText: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return "macdow \(version)" + (build.map { " (\($0))" } ?? "")
    }

    // MARK: Controls

    private func header(_ title: String) -> [NSView] {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        return [label]
    }

    private func label(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title.isEmpty ? "" : String(format: L("%@:"), title))
        label.alignment = .right
        return label
    }

    private func value(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func register(_ control: NSControl, _ handler: @escaping (NSControl, inout Settings) -> Void) {
        control.tag = nextTag
        control.target = self
        control.action = #selector(controlChanged(_:))
        handlers[nextTag] = handler
        nextTag += 1
    }

    private func popup<T: Equatable>(_ options: [(T, String)], _ current: T, _ apply: @escaping (inout Settings, T) -> Void) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.addItems(withTitles: options.map(\.1))
        if let index = options.firstIndex(where: { $0.0 == current }) { button.selectItem(at: index) }
        register(button) { control, settings in
            guard let popup = control as? NSPopUpButton, options.indices.contains(popup.indexOfSelectedItem) else { return }
            apply(&settings, options[popup.indexOfSelectedItem].0)
        }
        return button
    }

    private func checkbox(_ title: String, _ current: Bool, _ apply: @escaping (inout Settings, Bool) -> Void) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        button.state = current ? .on : .off
        register(button) { control, settings in apply(&settings, (control as? NSButton)?.state == .on) }
        return button
    }

    @objc private func controlChanged(_ sender: NSControl) {
        guard let handler = handlers[sender.tag] else { return }
        let before = settings
        handler(sender, &settings)
        guard settings != before else { return }
        SettingsStore.save(settings)
        // The shortcut rows spell out the hold key, so they are rebuilt when it changes.
        if settings.holdModifier != before.holdModifier { show(settings) }
    }
}
