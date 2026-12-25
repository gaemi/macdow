import CoreGraphics

/// What is known about a window when deciding whether the switcher lists it.
public struct WindowFacts: Equatable, Sendable {
    /// Accessibility role and subrole, nil when the app does not report one.
    public var role: String?
    public var subrole: String?
    public var size: CGSize?
    /// The WindowServer level: 0 for ordinary windows, above for panels and overlays, below for the
    /// desktop. Nil when it could not be read.
    public var level: Int?
    public var isFullscreen: Bool
    /// Whether the window covers a whole display.
    public var fillsDisplay: Bool
    /// Whether the window has a close, minimize or zoom button.
    public var hasWindowButtons: Bool

    public init(role: String? = "AXWindow", subrole: String? = "AXStandardWindow", size: CGSize? = nil, level: Int? = 0,
                isFullscreen: Bool = false, fillsDisplay: Bool = false, hasWindowButtons: Bool = false) {
        self.role = role
        self.subrole = subrole
        self.size = size
        self.level = level
        self.isFullscreen = isFullscreen
        self.fillsDisplay = fillsDisplay
        self.hasWindowButtons = hasWindowButtons
    }
}

/// Decides which windows are places to switch to.
///
/// The test follows what Windows applies to its own Alt+Tab list: an app's top-level windows are
/// listed and its tool windows are not. On macOS that distinction is carried by three things, and a
/// window has to pass all of them.
public enum WindowRules {
    /// Three window buttons are about this wide, and a title bar with one line under it is about
    /// this tall. Nothing smaller can be a window someone works in.
    public static let minimumSize = CGSize(width: 68, height: 40)

    public static func isSwitchTarget(_ window: WindowFacts) -> Bool {
        isWindow(window) && isPlacedLikeAWindow(window) && isWorkWindow(window)
    }

    /// Sheets, drawers, popovers and menus are attached to a window and reported under other roles.
    private static func isWindow(_ window: WindowFacts) -> Bool {
        guard window.role == "AXWindow" else { return false }
        guard let size = window.size else { return true }
        return size.width >= minimumSize.width && size.height >= minimumSize.height
    }

    /// Windows people work in sit at the ordinary level. Above it are palettes, overlays and HUDs,
    /// with one exception: something that takes over a whole display, as a game or a slideshow
    /// does, is where the user is, whatever level it uses. Below the ordinary level is the desktop.
    private static func isPlacedLikeAWindow(_ window: WindowFacts) -> Bool {
        guard let level = window.level, level != 0 else { return true }
        return level > 0 && (window.isFullscreen || window.fillsDisplay)
    }

    /// The subrole says what kind of window it is. Floating and system-owned kinds are the tool
    /// windows. An app built on a toolkit of its own often reports no kind at all; then window
    /// buttons are what tells a real window from a custom-drawn helper.
    private static func isWorkWindow(_ window: WindowFacts) -> Bool {
        switch window.subrole {
        case "AXStandardWindow", "AXDialog": return true
        case "AXFloatingWindow", "AXSystemFloatingWindow", "AXSystemDialog": return false
        default: return window.hasWindowButtons
        }
    }
}
