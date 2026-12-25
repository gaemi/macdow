import Cocoa

/// The accessibility display settings the switcher adapts to.
///
/// `MACDOW_DISPLAY=reduceTransparency,increaseContrast` turns them on for one run, to look at the
/// result without changing the system settings.
enum DisplayOptions {
    private static let forced: Set<String> = {
        let value = ProcessInfo.processInfo.environment["MACDOW_DISPLAY"] ?? ""
        return Set(value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }()

    static var reduceTransparency: Bool {
        forced.contains("reduceTransparency") || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    static var increaseContrast: Bool {
        forced.contains("increaseContrast") || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
}
