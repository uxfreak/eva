//
//  ParseGeminiLiveServerEvent.swift
//  eva
//
//  PURPOSE: Validate and classify one Gemini Live JSON server message.
//  PURE: Yes.
//  IN: UTF-8 server payload.
//  OUT: One typed server event.
//  INVARIANTS: Unknown valid messages are ignored; explicit errors remain diagnostic.
//

import Foundation

func parseGeminiLiveServerEvent(
    _ data: Data
) throws -> GeminiLiveServerEvent {
    guard let object = try? JSONSerialization.jsonObject(with: data),
          let message = object as? [String: Any] else {
        throw GeminiLiveTranscriptionError.invalidServerMessage
    }

    if message["setupComplete"] != nil {
        return .setupComplete
    }

    if let error = message["error"] as? [String: Any] {
        let fields = ["message", "status", "code"]
        for field in fields {
            if let value = error[field] as? String, !value.isEmpty {
                return .failure(String(value.prefix(500)))
            }
            if let value = error[field] as? NSNumber {
                return .failure("Server error \(value)")
            }
        }
        return .failure("Unrecognized server error")
    }

    if message["goAway"] != nil {
        return .failure("Server requested that the Live session close")
    }

    guard let serverContent = message["serverContent"] as? [String: Any] else {
        return .ignored
    }

    if let input = serverContent["inputTranscription"] as? [String: Any],
       let text = input["text"] as? String {
        return .finalTranscript(text)
    }

    if let interim = serverContent["interimInputTranscription"] as? [String: Any],
       let text = interim["text"] as? String {
        return .interimTranscript(text)
    }

    if serverContent["turnComplete"] as? Bool == true {
        return .turnComplete
    }

    return .ignored
}
