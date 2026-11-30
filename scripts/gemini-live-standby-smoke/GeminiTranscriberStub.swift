// Stand-in for the app's GeminiTranscriber, which drags in SwiftUI state.
@MainActor
final class GeminiTranscriber {
    static let shared = GeminiTranscriber()
    var credential: GeminiCredential? { try? loadGeminiCredential() }
}
