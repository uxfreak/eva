//
//  GeminiKeyStore.swift
//  eva
//
//  PURPOSE: Keep a Gemini API key that the user pastes into Eva, in Eva's own login-Keychain item.
//  INVARIANTS: Eva creates the item, so macOS trusts Eva to read it without a password dialog; reads
//              never show UI (they fail instead). The key is never logged. The GEMINI_API_KEY
//              environment variable, when set, still wins (developer and launch-agent setups).
//

import Foundation
import LocalAuthentication
import Security

enum GeminiKeyStore {
    private static let service = "ai.kolam.eva"
    private static let account = "gemini-api-key"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    nonisolated static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = noUIContext()
        query[kSecUseAuthenticationContext as String] = context
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }

    @discardableResult
    nonisolated static func save(_ key: String) -> Bool {
        let data = Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let update = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "Eva: Gemini API key"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    nonisolated static func remove() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private nonisolated static func noUIContext() -> LAContext {
        // A read fails rather than asking for a password.
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }
}

enum GeminiKeyCheck: Equatable {
    case valid
    case rejected
    case unreachable(String)
}

/// Asks Google whether a key works (lists models). Never logs the key.
nonisolated func checkGeminiKey(_ key: String) async -> GeminiKeyCheck {
    var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1")!)
    request.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")
    request.timeoutInterval = 10
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    do {
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return .valid
        case 400, 401, 403: return .rejected
        default: return .unreachable("HTTP \(status)")
        }
    } catch {
        return .unreachable(error.localizedDescription)
    }
}
