//
//  LoadGeminiCredential.swift
//  eva
//
//  PURPOSE: Load Gemini credentials without invoking any authentication service or UI.
//  PURE: No. Reads the process environment and, on request, the live launchd login environment.
//  IN: GEMINI_API_KEY inherited from the persistent macOS login environment.
//  OUT: A non-empty credential and its source.
//  INVARIANTS: Never touches Keychain, displays a password prompt, logs, or returns an empty key.
//  ProcessInfo's environment is frozen at launch; only `launchctl getenv` sees a key published
//  (or rotated) afterwards, so the explicit refresh path consults it first.
//

import Foundation

/// Instant lookup of the environment inherited at launch. Never spawns a process.
nonisolated func loadGeminiCredential() throws -> GeminiCredential {
    if let value = inheritedGeminiAPIKey() {
        return GeminiCredential(value: value, source: .environment)
    }
    if let value = GeminiKeyStore.load() {
        return GeminiCredential(value: value, source: .keychain)
    }
    throw GeminiTranscriptionError.credentialUnavailable
}

/// Explicit refresh: the live launchd value first so a changed key is seen without relaunching,
/// then the inherited environment. Blocks for at most `launchdTimeout`; call off the main thread.
nonisolated func loadCurrentGeminiCredential(launchdTimeout: TimeInterval = 2) throws -> GeminiCredential {
    if let value = launchdGeminiAPIKey(timeout: launchdTimeout) ?? inheritedGeminiAPIKey() {
        return GeminiCredential(value: value, source: .environment)
    }
    if let value = GeminiKeyStore.load() {
        return GeminiCredential(value: value, source: .keychain)
    }
    throw GeminiTranscriptionError.credentialUnavailable
}

private nonisolated func inheritedGeminiAPIKey() -> String? {
    nonEmptyGeminiKey(ProcessInfo.processInfo.environment["GEMINI_API_KEY"])
}

/// Runs `/bin/launchctl getenv GEMINI_API_KEY`. The value never leaves this function except as the
/// return value; stderr is discarded and nothing is logged. A hung launchctl is terminated.
private nonisolated func launchdGeminiAPIKey(timeout: TimeInterval = 2) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = ["getenv", "GEMINI_API_KEY"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice

    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    do {
        try process.run()
    } catch {
        return nil
    }
    guard finished.wait(timeout: .now() + timeout) == .success else {
        process.terminate()
        return nil
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    guard process.terminationStatus == 0 else { return nil }
    return nonEmptyGeminiKey(String(decoding: data, as: UTF8.self))
}

private nonisolated func nonEmptyGeminiKey(_ raw: String?) -> String? {
    guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
          !value.isEmpty else { return nil }
    return value
}
