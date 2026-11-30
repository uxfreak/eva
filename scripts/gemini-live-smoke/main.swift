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
        // SMOKE_NEW_SESSION_WINDOW (s) requests a longer open window;
        // SMOKE_TOKEN_DELAY (s) waits before using the token, to test it.
        let environment = ProcessInfo.processInfo.environment
        let window = environment["SMOKE_NEW_SESSION_WINDOW"].flatMap(Int.init).map { Duration.seconds($0) }
        let token = try await createGeminiLiveEphemeralToken(
            credential: credential,
            session: session,
            newSessionWindow: window
        )
        emitGeminiLiveSmokeDiagnostic("Ephemeral token provisioned")
        if let delay = environment["SMOKE_TOKEN_DELAY"].flatMap(Int.init), delay > 0 {
            emitGeminiLiveSmokeDiagnostic("Waiting \(delay) s before using the token")
            try await Task.sleep(for: .seconds(delay))
        }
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

        try await webSocket.send(text: encodeGeminiLiveCommand(.setup(mode: mode, languageCodes: environment["SMOKE_LANGUAGE"].map { [$0] } ?? [])))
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

        // SMOKE_SETUP_IDLE (s) holds the set-up session idle before speaking (standby test).
        if let idle = environment["SMOKE_SETUP_IDLE"].flatMap(Int.init), idle > 0 {
            emitGeminiLiveSmokeDiagnostic("Holding the set-up session idle for \(idle) s")
            try await Task.sleep(for: .seconds(idle))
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
            case .interimTranscript(let text):
                emitGeminiLiveSmokeDiagnostic("Received interim transcription: \(text)")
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
