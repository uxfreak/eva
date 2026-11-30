//
//  EncodeGeminiLiveCommand.swift
//  eva
//
//  PURPOSE: Encode one typed Gemini Live client command as JSON text.
//  PURE: Yes.
//  IN: GeminiLiveClientCommand.
//  OUT: Valid JSON text accepted by BidiGenerateContent.
//  INVARIANTS: Setup disables automatic VAD and declares an explicit transcription mode.
//

import Foundation

func encodeGeminiLiveCommand(
    _ command: GeminiLiveClientCommand
) throws -> String {
    let payload: [String: Any]

    switch command {
    case .setup(let mode, let languageCodes):
        payload = [
            "setup": [
                "model": "models/gemini-3.5-transcribe-live",
                "generationConfig": [
                    "responseModalities": ["TEXT"],
                ],
                "realtimeInputConfig": [
                    "automaticActivityDetection": [
                        "disabled": true,
                    ],
                ],
                "inputAudioTranscription": [
                    "languageCodes": languageCodes,
                    "mode": mode.liveAPIValue,
                ],
            ],
        ]
    case .activityStart:
        payload = [
            "realtimeInput": [
                "activityStart": [String: Any](),
            ],
        ]
    case .audio(let data):
        guard !data.isEmpty else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }
        payload = [
            "realtimeInput": [
                "audio": [
                    "data": data.base64EncodedString(),
                    "mimeType": "audio/pcm;rate=16000",
                ],
            ],
        ]
    case .activityEnd:
        payload = [
            "realtimeInput": [
                "activityEnd": [String: Any](),
            ],
        ]
    }

    guard JSONSerialization.isValidJSONObject(payload) else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }
    let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    guard let text = String(data: data, encoding: .utf8) else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }
    return text
}
