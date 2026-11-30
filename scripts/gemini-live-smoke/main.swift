import Foundation

@main
struct GeminiLiveSmoke {
    static func main() async throws {
        guard (2...3).contains(CommandLine.arguments.count) else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }

        let requestedMode = CommandLine.arguments.count == 3
            ? CommandLine.arguments[2]
            : GeminiTranscriptionMode.regular.rawValue
        guard let mode = GeminiTranscriptionMode(rawValue: requestedMode) else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }

        let credential = try loadGeminiCredential()
        emitGeminiLiveSmokeDiagnostic("Credential loaded")
        let pcm = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        guard !pcm.isEmpty else {
            throw GeminiLiveTranscriptionError.invalidInputFormat
        }

        let session = URLSession(configuration: .ephemeral)
        emitGeminiLiveSmokeDiagnostic("Provisioning ephemeral token")
        let token = try await createGeminiLiveEphemeralToken(
            credential: credential,
            session: session
        )
        emitGeminiLiveSmokeDiagnostic("Ephemeral token provisioned")
        let request = try makeGeminiLiveWebSocketRequest(token: token)
        guard let url = request.url else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }
        let webSocket = GeminiLiveWebSocket(
            url: url,
            diagnosticHandler: { message in
                emitGeminiLiveSmokeDiagnostic(message)
            }
        )
        try await webSocket.connect()
        emitGeminiLiveSmokeDiagnostic("Native WebSocket opened")
        defer {
            webSocket.cancel()
            session.invalidateAndCancel()
        }

        try await webSocket.send(text: encodeGeminiLiveCommand(.setup(mode: mode)))
        while true {
            let data = try await webSocket.receive()
            let event = try parseGeminiLiveServerEvent(data)
            if event == .setupComplete {
                emitGeminiLiveSmokeDiagnostic("Gemini Live setup acknowledged")
                break
            }
            if case .failure(let reason) = event {
                throw GeminiLiveTranscriptionError.connectionFailed(reason)
            }
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                emitGeminiLiveSmokeDiagnostic("Setup-phase message keys: \(object.keys.sorted())")
            }
        }

        try await webSocket.send(text: encodeGeminiLiveCommand(.activityStart))
        let chunkSize = 3_200
        for offset in stride(from: 0, to: pcm.count, by: chunkSize) {
            let end = min(offset + chunkSize, pcm.count)
            let chunk = pcm.subdata(in: offset..<end)
            try await webSocket.send(text: encodeGeminiLiveCommand(.audio(chunk)))
            try await Task.sleep(for: .milliseconds(100))
        }

        let finalizationStart = ContinuousClock.now
        try await webSocket.send(text: encodeGeminiLiveCommand(.activityEnd))
        emitGeminiLiveSmokeDiagnostic("Gemini Live activityEnd sent")

        while true {
            let data = try await webSocket.receive()
            let event = try parseGeminiLiveServerEvent(data)
            switch event {
            case .finalTranscript(let text) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                let elapsed = finalizationStart.duration(to: .now)
                let milliseconds = elapsed.components.seconds * 1_000
                    + Int64(elapsed.components.attoseconds / 1_000_000_000_000_000)
                print("Gemini Live \(mode.title) smoke passed (\(text.count) chars; final in \(milliseconds)ms)")
                return
            case .failure(let reason):
                throw GeminiLiveTranscriptionError.connectionFailed(reason)
            case .interimTranscript:
                emitGeminiLiveSmokeDiagnostic("Received interim transcription")
                continue
            case .turnComplete:
                emitGeminiLiveSmokeDiagnostic("Received turnComplete without final transcription")
                continue
            default:
                if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    emitGeminiLiveSmokeDiagnostic("Final-phase message keys: \(object.keys.sorted())")
                }
                continue
            }
        }
    }
}
