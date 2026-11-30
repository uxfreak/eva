//
//  Logger.swift
//  eva
//
//  Unified logging with OSLog and persistent file logging
//

import Foundation
import os.log
import os.signpost

/// Centralized logger for eva app
/// - Uses OSLog for system Console.app integration (`.default` level to persist in Release)
/// - Writes to Application Support/eva/Logs/eva.log for crash debugging
/// - Leaves fatal signal handling to macOS crash reporting
/// - Provides os_signpost intervals for Instruments tracing
final class EvaLogger {
    static let shared = EvaLogger()

    private let osLog: OSLog
    let signpostLog: OSLog
    private let logFileURL: URL
    private let sessionMarkerURL: URL
    private let fileHandle: FileHandle?
    private let queue = DispatchQueue(label: "ai.kolam.eva.logger", qos: .utility)
    private let dateFormatter: DateFormatter

    /// Path to the log file (for display to user)
    var logFilePath: String { logFileURL.path }

    private init() {
        // OSLog for Console.app — use subsystem for filtering
        osLog = OSLog(subsystem: "ai.kolam.eva", category: "app")
        signpostLog = OSLog(subsystem: "ai.kolam.eva", category: .pointsOfInterest)

        // Date formatter for file logs
        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        // Setup log file in app's container (works with sandbox)
        let logsDir: URL
        if let containerURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            logsDir = containerURL.appendingPathComponent("eva/Logs")
        } else {
            logsDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/eva")
        }

        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        logFileURL = logsDir.appendingPathComponent("eva.log")
        sessionMarkerURL = logsDir.appendingPathComponent("active-session.marker")
        let previousSessionWasUnclean = FileManager.default.fileExists(atPath: sessionMarkerURL.path)

        // Rotate log if > 5MB
        if let attrs = try? FileManager.default.attributesOfItem(atPath: logFileURL.path),
           let size = attrs[.size] as? Int, size > 5_000_000 {
            let backupURL = logsDir.appendingPathComponent("eva.log.old")
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.moveItem(at: logFileURL, to: backupURL)
        }

        // Create file if needed
        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
        }

        fileHandle = try? FileHandle(forWritingTo: logFileURL)
        fileHandle?.seekToEndOfFile()

        // Log startup
        info("Eva logger initialized, log file: \(logFileURL.path)")
        if previousSessionWasUnclean {
            warning("Previous Eva session ended without applicationWillTerminate; likely force-quit, system termination, or power loss")
        }
        try? Data("pid=\(ProcessInfo.processInfo.processIdentifier)\nstarted=\(Date().timeIntervalSince1970)\n".utf8)
            .write(to: sessionMarkerURL, options: .atomic)
    }

    deinit {
        try? fileHandle?.close()
    }

    // MARK: - Public Logging Methods

    func debug(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .debug, persistLevel: .debug, message: message, file: file, function: function, line: line)
    }

    func info(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        // Use .default for OSLog so messages persist in Release builds
        // .info and .debug are NOT stored by default on macOS
        log(level: .default, persistLevel: .info, message: message, file: file, function: function, line: line)
    }

    func warning(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .default, persistLevel: .default, message: message, file: file, function: function, line: line)
    }

    func error(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .error, persistLevel: .error, message: message, file: file, function: function, line: line)
    }

    func fault(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(level: .fault, persistLevel: .fault, message: message, file: file, function: function, line: line)
    }

    // MARK: - Private

    private func log(level: OSLogType, persistLevel: OSLogType, message: String, file: String, function: String, line: Int) {
        let fileName = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
        let prefix = levelPrefix(persistLevel)

        // Log to OSLog (Console.app) — uses `level` which may be promoted to .default
        os_log("%{public}@ [%{public}@:%{public}d] %{public}@", log: osLog, type: level, prefix, fileName, line, message)

        // Log to file — uses `persistLevel` for the original intended level
        queue.async { [weak self] in
            self?.writeToFile(level: persistLevel, fileName: fileName, line: line, message: message)
        }
    }

    private func writeToFile(level: OSLogType, fileName: String, line: Int, message: String) {
        let timestamp = dateFormatter.string(from: Date())
        let prefix = levelPrefix(level)
        let logLine = "\(timestamp) \(prefix) [\(fileName):\(line)] \(message)\n"

        if let data = logLine.data(using: .utf8) {
            fileHandle?.write(data)

            // Flush on errors/faults for crash debugging
            if level == .error || level == .fault {
                try? fileHandle?.synchronize()
            }
        }
    }

    private func levelPrefix(_ level: OSLogType) -> String {
        switch level {
        case .debug: return "DEBUG"
        case .info: return "INFO "
        case .default: return "WARN "
        case .error: return "ERROR"
        case .fault: return "FAULT"
        default: return "LOG  "
        }
    }

    // MARK: - Crash Handling

    func installCrashHandlers() {
        // Swift, Foundation, DateFormatter, FileHandle, and locks are not
        // async-signal-safe. Running them from a POSIX signal callback can
        // deadlock or crash while handling the original fault. Native macOS
        // crash reports remain the authoritative fatal-signal diagnostic.
        info("Native macOS crash reporting enabled; unsafe POSIX handlers disabled")
    }

    func markCleanShutdown() {
        info("Marking clean shutdown")
        try? fileHandle?.synchronize()
        try? FileManager.default.removeItem(at: sessionMarkerURL)
    }

    func thermalStateString(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }
}

// MARK: - Global Convenience Functions

/// Log debug message
func logDebug(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    EvaLogger.shared.debug(message, file: file, function: function, line: line)
}

/// Log info message
func logInfo(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    EvaLogger.shared.info(message, file: file, function: function, line: line)
}

/// Log warning message
func logWarning(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    EvaLogger.shared.warning(message, file: file, function: function, line: line)
}

/// Log error message
func logError(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    EvaLogger.shared.error(message, file: file, function: function, line: line)
}

/// Log fault (critical error)
func logFault(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    EvaLogger.shared.fault(message, file: file, function: function, line: line)
}
