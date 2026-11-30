import Foundation
import ServiceManagement

/// Repairs the one known stale main-app login registration created when LaunchServices
/// resolved Eva's bundle identifier to a retained backup instead of /Applications/eva.app.
/// This migration never enables launch-at-login when the user previously left it disabled.
enum LaunchAtStartupRegistrationRepair {
    private static let migrationKey = "didRepairLaunchAtStartupRegistrationBuild4"
    /// Set while the record is unregistered, so a launch after a failed
    /// re-register restores login launch instead of reading "not enabled" as
    /// the user's choice.
    private static let pendingRestoreKey = "launchAtStartupRepairPendingRestoreBuild4"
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
        if defaults.bool(forKey: pendingRestoreKey), service.status != .enabled {
            do {
                try service.register()
                defaults.set(false, forKey: pendingRestoreKey)
                defaults.set(true, forKey: migrationKey)
                logInfo("Launch-at-startup registration restored after an earlier failed repair")
            } catch {
                logError("Launch-at-startup registration still cannot be restored: \(error)")
            }
            return
        }
        defaults.set(false, forKey: pendingRestoreKey)

        guard service.status == .enabled else {
            defaults.set(true, forKey: migrationKey)
            logInfo("Launch-at-startup repair not needed; startup is not enabled")
            return
        }

        defaults.set(true, forKey: pendingRestoreKey)
        do {
            try service.unregister()
        } catch {
            defaults.set(false, forKey: pendingRestoreKey)
            // Nothing changed; the stale record is still enabled. Retry next launch.
            logError("Launch-at-startup repair could not unregister: \(error)")
            return
        }

        do {
            try service.register()
            defaults.set(false, forKey: pendingRestoreKey)
            defaults.set(true, forKey: migrationKey)
            logInfo("Launch-at-startup registration rebound to /Applications/eva.app")
        } catch {
            // Unregister succeeded, so login launch is now off. Try once more to
            // restore it; mark the repair done only if registration is back.
            logError("Launch-at-startup re-register failed: \(error); retrying to restore login launch")
            do {
                try service.register()
                defaults.set(false, forKey: pendingRestoreKey)
                defaults.set(true, forKey: migrationKey)
                logInfo("Launch-at-startup registration restored on retry")
            } catch {
                logError("Launch-at-startup registration could not be restored (status \(service.status.rawValue)): \(error). Will retry next launch")
            }
        }
    }
}
