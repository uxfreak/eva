//
//  GeminiLiveTokenStore.swift
//  eva
//
//  PURPOSE: Keep one Live ephemeral token fetched ahead of the next press, so a
//           new Live session skips the 0.5–1.5 s token round trip.
//  DOES NOT OWN: Sessions, sockets, or the long-lived credential.
//  INVARIANTS: A token is handed out once (uses: 1); a token minted for another
//              credential, or older than tokenMaxAge, is never handed out. Tokens
//              are requested with a 20-minute open window because the default
//              window closes within about a minute (measured 30 Nov 2026).
//

import Foundation

/// Open window requested for every Live token.
let geminiLiveTokenWindow = Duration.seconds(1_200)
/// Oldest cached token still handed out; leaves 5 minutes of the window spare.
let geminiLiveTokenMaxAge: TimeInterval = 900

@MainActor
final class GeminiLiveTokenStore {
    static let shared = GeminiLiveTokenStore()

    private struct Cached {
        let token: GeminiLiveEphemeralToken
        let credentialValue: String
        let fetchedAt: Date
    }

    private var cached: Cached?
    private var refill: Task<Void, Never>?
    private var refillCredentialValue: String?

    /// One token for one new Live session; refills the store in the background.
    func take(credential: GeminiCredential) async throws -> GeminiLiveEphemeralToken {
        if cached == nil, let refill, refillCredentialValue == credential.value {
            await refill.value
        }
        if let token = takeCached(credential: credential) {
            prefetch(credential: credential)
            return token
        }
        let token = try await fetchGeminiLiveToken(credential: credential)
        prefetch(credential: credential)
        return token
    }

    /// Fill the store unless it already holds, or is fetching, a usable token.
    func prefetch(credential: GeminiCredential) {
        if let cached, isUsable(cached, credential: credential) { return }
        if refill != nil, refillCredentialValue == credential.value { return }
        refill?.cancel()
        refillCredentialValue = credential.value
        refill = Task { [weak self] in
            do {
                let token = try await fetchGeminiLiveToken(credential: credential)
                guard !Task.isCancelled else { return }
                self?.cached = Cached(token: token, credentialValue: credential.value, fetchedAt: Date())
                logDebug("GeminiLiveTokenStore: token prefetched")
            } catch {
                logWarning("GeminiLiveTokenStore: prefetch failed: \(error.localizedDescription)")
            }
            self?.refill = nil
            self?.refillCredentialValue = nil
        }
    }

    func discard() {
        refill?.cancel()
        refill = nil
        refillCredentialValue = nil
        cached = nil
    }

    private func takeCached(credential: GeminiCredential) -> GeminiLiveEphemeralToken? {
        guard let cached else { return nil }
        self.cached = nil
        return isUsable(cached, credential: credential) ? cached.token : nil
    }

    private func isUsable(_ cached: Cached, credential: GeminiCredential) -> Bool {
        cached.credentialValue == credential.value
            && Date().timeIntervalSince(cached.fetchedAt) < geminiLiveTokenMaxAge
    }
}

/// One token request on a throwaway ephemeral session.
func fetchGeminiLiveToken(credential: GeminiCredential) async throws -> GeminiLiveEphemeralToken {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForRequest = 10
    configuration.timeoutIntervalForResource = 30
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    return try await createGeminiLiveEphemeralToken(
        credential: credential,
        session: session,
        newSessionWindow: geminiLiveTokenWindow
    )
}
