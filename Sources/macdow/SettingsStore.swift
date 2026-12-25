import Cocoa
import MacdowCore

/// Reads and writes the settings in UserDefaults.
enum SettingsStore {
    static let bundleID = "io.github.gaemi.macdow"
    static let didChange = Notification.Name("macdow.settingsDidChange")
    private static let nativeCommandTabKey = "nativeCommandTabDisabled"

    /// The app's own domain when running from the bundle; the same domain by name when the bare
    /// executable is run during development, so both read the same settings.
    private static let defaults: UserDefaults = {
        Bundle.main.bundleIdentifier == bundleID ? .standard : UserDefaults(suiteName: bundleID) ?? .standard
    }()

    /// A key that was never saved keeps its default.
    static func load() -> Settings {
        var stored = [String: Any]()
        for key in Settings().dictionary.keys { stored[key] = defaults.object(forKey: key) }
        return Settings(dictionary: stored)
    }

    static func save(_ settings: Settings, notify: Bool = true) {
        for (key, value) in settings.dictionary { defaults.set(value, forKey: key) }
        if notify { NotificationCenter.default.post(name: didChange, object: nil) }
    }

    /// Whether the user has been shown, once, that Screen Recording enables window previews.
    static var didOfferScreenRecording: Bool {
        get { defaults.bool(forKey: "didOfferScreenRecording") }
        set { defaults.set(newValue, forKey: "didOfferScreenRecording") }
    }

    /// Whether macdow turned the system's ⌘⇥ off and has not turned it back on. Persisted so that a
    /// launch after a crash can repair it.
    static var nativeCommandTabDisabled: Bool {
        get { defaults.bool(forKey: nativeCommandTabKey) }
        set { defaults.set(newValue, forKey: nativeCommandTabKey) }
    }
}
