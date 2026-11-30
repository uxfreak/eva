import Foundation
import ServiceManagement

/// Repairs the one known stale main-app login registration created when LaunchServices
/// resolved Eva's bundle identifier to a retained backup instead of /Applications/eva.app.
/// This migration never enables launch-at-login when the user previously left it disabled.
enum LaunchAtStartupRegistrationRepair {
    private static let migrationKey = "didRepairLaunchAtStartupRegistrationBuild4"
    private static let installedApplicationPath = "/Applications/eva.app"

    @MainActor
    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migrationKey) else { return }

        let runningPath = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        guard runningPath == installedApplicationPath else {
            logWarning("Launch-at-startup repair skipped outside /Applications: \(runningPath)")
            return
        }

        let service = SMAppService.mainApp
        guard service.status == .enabled else {
            defaults.set(true, forKey: migrationKey)
            logInfo("Launch-at-startup repair not needed; startup is not enabled")
            return
        }

        do {
            try service.unregister()
            try service.register()
            defaults.set(true, forKey: migrationKey)
            logInfo("Launch-at-startup registration rebound to /Applications/eva.app")
        } catch {
            logError("Launch-at-startup registration repair failed: \(error)")
        }
    }
}
