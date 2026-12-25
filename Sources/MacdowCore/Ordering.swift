import Foundation

/// The facts about one switcher entry that decide whether and where it is listed.
public struct EntryTraits: Equatable, Sendable {
    public var pid: Int32
    /// Larger means focused more recently.
    public var focusOrder: Int
    public var isMinimized: Bool
    public var isHidden: Bool
    public var isFullscreen: Bool
    /// An app with no window, listed so it can still be switched to.
    public var isWindowless: Bool

    public init(pid: Int32, focusOrder: Int, isMinimized: Bool = false, isHidden: Bool = false,
                isFullscreen: Bool = false, isWindowless: Bool = false) {
        self.pid = pid
        self.focusOrder = focusOrder
        self.isMinimized = isMinimized
        self.isHidden = isHidden
        self.isFullscreen = isFullscreen
        self.isWindowless = isWindowless
    }
}

public enum SwitcherScope: Equatable, Sendable {
    case allApps
    /// Only the windows of this app; windowless entries are never listed.
    case app(pid: Int32)
}

public enum Ordering {
    /// Filters and sorts entries the way the switcher lists them: most recently focused first, with
    /// each "show at the end" category pushed behind the regular windows.
    public static func arrange<T>(_ entries: [T], scope: SwitcherScope, settings: Settings,
                                  traits: (T) -> EntryTraits) -> [T] {
        var ranked = [(entry: T, group: Int, order: Int, index: Int)]()
        for (index, entry) in entries.enumerated() {
            let t = traits(entry)
            if case let .app(pid) = scope, t.pid != pid || t.isWindowless { continue }
            guard let group = group(t, settings) else { continue }
            ranked.append((entry, group, t.focusOrder, index))
        }
        // Ties keep the order they came in.
        return ranked
            .sorted { ($0.group, -$0.order, $0.index) < ($1.group, -$1.order, $1.index) }
            .map(\.entry)
    }

    /// nil hides the entry. Otherwise the sort bucket: 0 for regular entries, higher for categories
    /// the user moved to the end. An entry in several categories takes the strictest one.
    static func group(_ t: EntryTraits, _ settings: Settings) -> Int? {
        var applicable = [(Visibility, Int)]()
        if t.isWindowless { applicable.append((settings.windowlessApps, 4)) }
        if t.isHidden { applicable.append((settings.hiddenWindows, 3)) }
        if t.isMinimized { applicable.append((settings.minimizedWindows, 2)) }
        if t.isFullscreen { applicable.append((settings.fullscreenWindows, 1)) }
        if applicable.contains(where: { $0.0 == .hide }) { return nil }
        return applicable.filter { $0.0 == .atEnd }.map(\.1).max() ?? 0
    }

    /// Where the selection starts. Going forward it skips the window that already has focus, so a
    /// quick tap of the shortcut lands on the previous window. Going backward it starts at the end.
    public static func initialSelection(count: Int, firstIsFocused: Bool, backward: Bool) -> Int {
        guard count > 0 else { return 0 }
        if backward { return firstIsFocused ? count - 1 : 0 }
        return firstIsFocused && count > 1 ? 1 : 0
    }
}
