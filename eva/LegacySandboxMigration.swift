import Foundation

struct LegacySandboxMigrationReport {
    let migrated: Bool
    let preferencesCopied: Int
    let logsCopied: Int
    let containerBackupPath: String?
    let warnings: [String]
}

/// One-time transition from Eva's former App Sandbox container to ordinary
/// user-library storage. The legacy container is moved out of
/// ~/Library/Containers so CacheDelete no longer treats it as an active app
/// container for Eva's bundle identifier.
enum LegacySandboxMigration {
    private static let bundleIdentifier = "ai.kolam.eva"
    private static let migrationMarkerName = ".sandbox-migration-v1-complete"
    /// Written after the first preference copy. The structural marker above can
    /// stay missing for many launches (container move failed or a backup already
    /// exists); without this one every launch re-copied stale sandbox prefs over
    /// the user's current settings.
    private static let preferencesMarkerName = ".sandbox-preferences-v1-copied"

    static func runIfNeeded(fileManager: FileManager = .default) -> LegacySandboxMigrationReport {
        let home = fileManager.homeDirectoryForCurrentUser
        let applicationSupport = home.appendingPathComponent("Library/Application Support/eva", isDirectory: true)
        let marker = applicationSupport.appendingPathComponent(migrationMarkerName)
        let legacyContainer = home.appendingPathComponent("Library/Containers/\(bundleIdentifier)", isDirectory: true)

        guard !fileManager.fileExists(atPath: marker.path),
              fileManager.fileExists(atPath: legacyContainer.path) else {
            return LegacySandboxMigrationReport(
                migrated: false,
                preferencesCopied: 0,
                logsCopied: 0,
                containerBackupPath: nil,
                warnings: []
            )
        }

        var preferencesCopied = 0
        var logsCopied = 0
        var warnings: [String] = []

        do {
            try fileManager.createDirectory(at: applicationSupport, withIntermediateDirectories: true)
        } catch {
            return LegacySandboxMigrationReport(
                migrated: false,
                preferencesCopied: 0,
                logsCopied: 0,
                containerBackupPath: nil,
                warnings: ["Could not create Application Support directory: \(error.localizedDescription)"]
            )
        }

        let preferencesURL = legacyContainer
            .appendingPathComponent("Data/Library/Preferences/\(bundleIdentifier).plist")
        let preferencesMarker = applicationSupport.appendingPathComponent(preferencesMarkerName)
        if fileManager.fileExists(atPath: preferencesURL.path),
           !fileManager.fileExists(atPath: preferencesMarker.path) {
            do {
                let data = try Data(contentsOf: preferencesURL)
                let value = try PropertyListSerialization.propertyList(from: data, format: nil)
                guard let preferences = value as? [String: Any] else {
                    throw CocoaError(.propertyListReadCorrupt)
                }
                // Only fill keys the user has not set outside the sandbox.
                let defaults = UserDefaults.standard
                let current = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? bundleIdentifier) ?? [:]
                for (key, preference) in preferences where current[key] == nil {
                    defaults.set(preference, forKey: key)
                    preferencesCopied += 1
                }
                try Data("copied=\(Date().timeIntervalSince1970)\n".utf8).write(to: preferencesMarker, options: .atomic)
            } catch {
                warnings.append("Could not migrate preferences: \(error.localizedDescription)")
            }
        }

        let destinationLogs = applicationSupport.appendingPathComponent("Logs", isDirectory: true)
        let legacyLogs = legacyContainer.appendingPathComponent("Data/Library/Application Support/eva/Logs", isDirectory: true)
        do {
            try fileManager.createDirectory(at: destinationLogs, withIntermediateDirectories: true)
            for (sourceName, destinationName) in [
                ("eva.log", "eva-sandbox.log"),
                ("eva.log.old", "eva-sandbox.log.old"),
            ] {
                let source = legacyLogs.appendingPathComponent(sourceName)
                let destination = destinationLogs.appendingPathComponent(destinationName)
                guard fileManager.fileExists(atPath: source.path),
                      !fileManager.fileExists(atPath: destination.path) else { continue }
                try fileManager.copyItem(at: source, to: destination)
                logsCopied += 1
            }
        } catch {
            warnings.append("Could not preserve legacy logs: \(error.localizedDescription)")
        }

        let backupRoot = applicationSupport.appendingPathComponent("MigrationBackup", isDirectory: true)
        let containerBackup = backupRoot.appendingPathComponent("\(bundleIdentifier)-sandbox-container", isDirectory: true)
        var containerBackupPath: String?
        do {
            try fileManager.createDirectory(at: backupRoot, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: containerBackup.path) {
                warnings.append("Legacy container backup already exists; original container was left in place")
            } else {
                try fileManager.moveItem(at: legacyContainer, to: containerBackup)
                containerBackupPath = containerBackup.path
            }
        } catch {
            warnings.append("Could not move legacy sandbox container: \(error.localizedDescription)")
        }

        // Only declare the structural migration complete after the managed
        // container has actually left ~/Library/Containers.
        let containerWasMoved = !fileManager.fileExists(atPath: legacyContainer.path)
        if containerWasMoved {
            do {
                try Data("completed=\(Date().timeIntervalSince1970)\n".utf8).write(to: marker, options: .atomic)
            } catch {
                warnings.append("Could not write migration marker: \(error.localizedDescription)")
            }
        }

        return LegacySandboxMigrationReport(
            migrated: containerWasMoved,
            preferencesCopied: preferencesCopied,
            logsCopied: logsCopied,
            containerBackupPath: containerBackupPath,
            warnings: warnings
        )
    }
}
