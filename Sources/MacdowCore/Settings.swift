import Foundation

public enum HoldModifier: String, CaseIterable, Sendable {
    case command, option, control

    public var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        }
    }
}

public enum SwitcherSize: String, CaseIterable, Sendable {
    case small, medium, large
}

public enum Theme: String, CaseIterable, Sendable {
    case system, light, dark
}

public enum ShowOnScreen: String, CaseIterable, Sendable {
    case active, mouse, menubar
}

public enum Visibility: String, CaseIterable, Sendable {
    case show, hide, atEnd
}

/// Every user-facing option. Stored flat in UserDefaults under the raw key names below.
public struct Settings: Equatable, Sendable {
    public var holdModifier = HoldModifier.command
    /// Hold + the key above Tab cycles through the windows of the active app only.
    public var activeAppShortcut = true
    public var size = SwitcherSize.small
    public var theme = Theme.system
    public var showOnScreen = ShowOnScreen.active
    public var mouseHover = true
    public var displayDelayMs = 100
    public var minimizedWindows = Visibility.show
    public var hiddenWindows = Visibility.show
    public var fullscreenWindows = Visibility.show
    public var windowlessApps = Visibility.atEnd
    public var menubarIcon = true
    public var startAtLogin = false

    public init() {}

    public init(dictionary d: [String: Any]) {
        self.init()
        holdModifier = Self.raw(d["holdModifier"]) ?? holdModifier
        activeAppShortcut = Self.bool(d["activeAppShortcut"]) ?? activeAppShortcut
        size = Self.raw(d["size"]) ?? size
        theme = Self.raw(d["theme"]) ?? theme
        showOnScreen = Self.raw(d["showOnScreen"]) ?? showOnScreen
        mouseHover = Self.bool(d["mouseHover"]) ?? mouseHover
        displayDelayMs = Self.clampDelay(Self.int(d["displayDelayMs"]) ?? displayDelayMs)
        minimizedWindows = Self.raw(d["minimizedWindows"]) ?? minimizedWindows
        hiddenWindows = Self.raw(d["hiddenWindows"]) ?? hiddenWindows
        fullscreenWindows = Self.raw(d["fullscreenWindows"]) ?? fullscreenWindows
        windowlessApps = Self.raw(d["windowlessApps"]) ?? windowlessApps
        menubarIcon = Self.bool(d["menubarIcon"]) ?? menubarIcon
        startAtLogin = Self.bool(d["startAtLogin"]) ?? startAtLogin
    }

    public var dictionary: [String: Any] {
        [
            "holdModifier": holdModifier.rawValue,
            "activeAppShortcut": activeAppShortcut,
            "size": size.rawValue,
            "theme": theme.rawValue,
            "showOnScreen": showOnScreen.rawValue,
            "mouseHover": mouseHover,
            "displayDelayMs": displayDelayMs,
            "minimizedWindows": minimizedWindows.rawValue,
            "hiddenWindows": hiddenWindows.rawValue,
            "fullscreenWindows": fullscreenWindows.rawValue,
            "windowlessApps": windowlessApps.rawValue,
            "menubarIcon": menubarIcon,
            "startAtLogin": startAtLogin,
        ]
    }

    public static func clampDelay(_ ms: Int) -> Int { min(max(ms, 0), 1000) }

    static func raw<T: RawRepresentable>(_ value: Any?) -> T? where T.RawValue == String {
        (value as? String).flatMap(T.init(rawValue:))
    }

    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String:
            switch s.lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let i as Int: return i
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }
}
