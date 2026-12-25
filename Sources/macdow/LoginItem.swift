import Foundation
import ServiceManagement

/// Starting at login is registered with the system against the app bundle, so it only applies when
/// macdow runs from `macdow.app`, not as a bare executable.
enum LoginItem {
    static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static var isEnabled: Bool { isAvailable && SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        guard isAvailable, enabled != isEnabled else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.error("could not \(enabled ? "enable" : "disable") start at login: \(error.localizedDescription)")
        }
    }
}
