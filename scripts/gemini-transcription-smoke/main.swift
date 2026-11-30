import Foundation

@main
struct GeminiTranscriptionSmoke {
    static func main() async throws {
        guard (2...3).contains(CommandLine.arguments.count) else {
            throw GeminiTranscriptionError.audioFileUnavailable
        }

        let requestedMode = CommandLine.arguments.count == 3
            ? CommandLine.arguments[2]
            : GeminiTranscriptionMode.regular.rawValue
        guard let mode = GeminiTranscriptionMode(rawValue: requestedMode) else {
            throw GeminiTranscriptionError.invalidResponse(operation: "smoke-test mode")
        }

        let credential = try loadGeminiCredential()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        let session = URLSession(configuration: configuration)
        let audioURL = URL(fileURLWithPath: CommandLine.arguments[1])

        let file = try await uploadGeminiAudioFile(
            at: audioURL,
            credential: credential,
            session: session
        )

        do {
            let text = try await createGeminiTranscription(
                for: file,
                mode: mode,
                credential: credential,
                session: session
            )
            try await deleteGeminiUploadedFile(
                file,
                credential: credential,
                session: session
            )
            print("Gemini \(mode.title) smoke passed (\(text.count) transcript characters; remote file deleted)")
        } catch {
            try? await deleteGeminiUploadedFile(
                file,
                credential: credential,
                session: session
            )
            throw error
        }
    }
}
