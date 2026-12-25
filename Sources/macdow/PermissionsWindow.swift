import Cocoa
import ApplicationServices

/// Explains the two permissions macdow uses and shows whether each is granted.
///
/// Accessibility is required: it is how other apps' windows are listed, focused and closed.
/// Screen Recording is optional: without it the switcher shows app icons instead of window images.
final class PermissionsWindow: NSObject, NSWindowDelegate {
    var onAccessibilityGranted: (() -> Void)?
    private var window: NSWindow?
    private var timer: Timer?
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let screenRecordingStatus = NSTextField(labelWithString: "")
    private var reportedGrant = false

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    func show() {
        if window == nil { window = makeWindow() }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        // The system offers no notification for a permission being granted, so the state is polled,
        // but only while this window is open.
        timer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("macdow Permissions")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let intro = NSTextField(wrappingLabelWithString: L("macdow needs the permissions below to switch windows. You can change them at any time in System Settings › Privacy & Security."))
        let accessibility = row(
            title: L("Accessibility (required)"),
            detail: L("Lists other apps' windows and brings the chosen one forward."),
            status: accessibilityStatus, action: #selector(openAccessibility))
        let screenRecording = row(
            title: L("Screen Recording (optional)"),
            detail: L("Shows window previews. Without it, app icons are shown instead."),
            status: screenRecordingStatus, action: #selector(openScreenRecording))
        let stack = NSStackView(views: [intro, accessibility, screenRecording])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: 520),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
        return window
    }

    private func row(title: String, detail: String, status: NSTextField, action: Selector) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let detailLabel = NSTextField(wrappingLabelWithString: detail)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let text = NSStackView(views: [titleLabel, detailLabel, status])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        let button = NSButton(title: L("Open Settings"), target: self, action: action)
        button.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [text, button])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 16
        row.widthAnchor.constraint(equalToConstant: 472).isActive = true
        return row
    }

    private func refresh() {
        let accessibility = Self.hasAccessibility
        set(accessibilityStatus, granted: accessibility)
        set(screenRecordingStatus, granted: Thumbnails.hasPermission)
        if accessibility, !reportedGrant {
            reportedGrant = true
            onAccessibilityGranted?()
        }
    }

    private func set(_ label: NSTextField, granted: Bool) {
        label.stringValue = granted ? L("● Granted") : L("● Not granted")
        label.textColor = granted ? .systemGreen : .systemOrange
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
    }

    /// Asking with the prompt option is what adds macdow to the Accessibility list, so the user only
    /// has to switch it on.
    @objc private func openAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    @objc private func openScreenRecording() {
        CGRequestScreenCaptureAccess()
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }
}
