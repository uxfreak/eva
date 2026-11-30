import Foundation

let credential = GeminiCredential(value: "test-secret-must-not-leak", source: .environment)
precondition(!credential.description.contains("test-secret"))

precondition(GeminiTranscriptionMode.regular.apiValue == "verbatim")
precondition(GeminiTranscriptionMode.smart.apiValue == "smart")
precondition(GeminiTranscriptionMode.regular.liveAPIValue == "VERBATIM")
precondition(GeminiTranscriptionMode.smart.liveAPIValue == "SMART")

let defaultsSuite = "eva.gemini-contract-tests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: defaultsSuite)!
defer { defaults.removePersistentDomain(forName: defaultsSuite) }

precondition(loadTranscriptionBackend(defaults: defaults) == .local)
defaults.set(true, forKey: TranscriptionBackend.legacyAnthropicEnabledKey)
precondition(loadTranscriptionBackend(defaults: defaults) == .anthropic)
saveTranscriptionBackend(.gemini, defaults: defaults)
precondition(loadTranscriptionBackend(defaults: defaults) == .gemini)
precondition(defaults.bool(forKey: TranscriptionBackend.legacyAnthropicEnabledKey) == false)

precondition(loadGeminiTranscriptionMode(defaults: defaults) == .regular)
saveGeminiTranscriptionMode(.smart, defaults: defaults)
precondition(loadGeminiTranscriptionMode(defaults: defaults) == .smart)

precondition(loadGeminiTranscriptionTransport(defaults: defaults) == .live)
saveGeminiTranscriptionTransport(.recordedFile, defaults: defaults)
precondition(loadGeminiTranscriptionTransport(defaults: defaults) == .recordedFile)

let missingGemini = resolveTranscriptionBackend(
    requested: .gemini,
    hasAnthropicCredential: false,
    hasGeminiCredential: false
)
precondition(missingGemini.selected == .local)
precondition(missingGemini.diagnostic?.contains("Gemini credential unavailable") == true)

let availableGemini = resolveTranscriptionBackend(
    requested: .gemini,
    hasAnthropicCredential: false,
    hasGeminiCredential: true
)
precondition(availableGemini.selected == .gemini)
precondition(availableGemini.diagnostic == nil)

let tokenRequest = try makeGeminiLiveTokenRequest(credential: credential)
precondition(tokenRequest.url?.query == nil)
precondition(tokenRequest.value(forHTTPHeaderField: "x-goog-api-key") == credential.value)
precondition(tokenRequest.httpBody?.range(of: Data(credential.value.utf8)) == nil)
let ephemeralToken = try parseGeminiLiveTokenResponse(Data(#"{"name":"authTokens/test-ephemeral"}"#.utf8))
precondition(!ephemeralToken.description.contains(ephemeralToken.value))

let liveRequest = try makeGeminiLiveWebSocketRequest(token: ephemeralToken)
precondition(liveRequest.url?.absoluteString.contains(credential.value) == false)
precondition(liveRequest.url?.query?.contains(ephemeralToken.value) == true)
precondition(liveRequest.url?.scheme == "wss")

let liveSetup = try encodeGeminiLiveCommand(.setup(mode: .smart))
let liveSetupObject = try JSONSerialization.jsonObject(with: Data(liveSetup.utf8)) as! [String: Any]
let liveSetupPayload = liveSetupObject["setup"] as! [String: Any]
precondition(liveSetupPayload["model"] as? String == "models/gemini-3.5-transcribe-live")
let liveInputConfig = liveSetupPayload["realtimeInputConfig"] as! [String: Any]
let liveVAD = liveInputConfig["automaticActivityDetection"] as! [String: Any]
precondition(liveVAD["disabled"] as? Bool == true)
let liveTranscriptionConfig = liveSetupPayload["inputAudioTranscription"] as! [String: Any]
precondition(liveTranscriptionConfig["mode"] as? String == "SMART")

let liveAudioBytes = Data([0x01, 0x02, 0x03, 0x04])
let liveAudio = try encodeGeminiLiveCommand(.audio(liveAudioBytes))
let liveAudioObject = try JSONSerialization.jsonObject(with: Data(liveAudio.utf8)) as! [String: Any]
let liveRealtimeInput = liveAudioObject["realtimeInput"] as! [String: Any]
let liveAudioPayload = liveRealtimeInput["audio"] as! [String: Any]
precondition(liveAudioPayload["data"] as? String == liveAudioBytes.base64EncodedString())
precondition(liveAudioPayload["mimeType"] as? String == "audio/pcm;rate=16000")

let setupEvent = try parseGeminiLiveServerEvent(Data(#"{"setupComplete":{}}"#.utf8))
precondition(setupEvent == .setupComplete)
let interimEvent = try parseGeminiLiveServerEvent(
    Data(#"{"serverContent":{"interimInputTranscription":{"text":"Hel"}}}"#.utf8)
)
precondition(interimEvent == .interimTranscript("Hel"))
let finalEvent = try parseGeminiLiveServerEvent(
    Data(#"{"serverContent":{"inputTranscription":{"text":"Hello."},"turnComplete":true}}"#.utf8)
)
precondition(finalEvent == .finalTranscript("Hello."))
let liveErrorEvent = try parseGeminiLiveServerEvent(
    Data(#"{"error":{"code":429,"message":"Rate limited"}}"#.utf8)
)
precondition(liveErrorEvent == .failure("Rate limited"))

let handshake = try makeGeminiWebSocketHandshake(
    url: liveRequest.url!,
    nonce: Data("the sample nonce".utf8)
)
precondition(handshake.expectedAccept == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
precondition(String(data: handshake.request, encoding: .utf8)?.contains("GET /ws/") == true)
try validateGeminiWebSocketHandshake(
    headerData: Data(
        "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n".utf8
    ),
    expectedAccept: handshake.expectedAccept
)

let maskedHello = try encodeGeminiWebSocketFrame(
    opcode: .text,
    payload: Data("Hello".utf8),
    mask: Data([0x37, 0xFA, 0x21, 0x3D])
)
precondition(maskedHello == Data([0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58]))
let incompleteFrame = try decodeGeminiWebSocketFrame(from: Data([0x81]))
precondition(incompleteFrame == nil)
let decodedHello = try decodeGeminiWebSocketFrame(
    from: Data([0x81, 0x05]) + Data("Hello".utf8)
)
precondition(decodedHello?.opcode == .text)
precondition(decodedHello?.payload == Data("Hello".utf8))
precondition(decodedHello?.consumedBytes == 7)

let startRequest = try makeGeminiUploadStartRequest(
    GeminiUploadStartInput(
        credential: credential,
        byteCount: 1_024,
        mimeType: "audio/wav",
        displayName: "sample.wav"
    )
)
precondition(startRequest.url?.query == nil)
precondition(startRequest.value(forHTTPHeaderField: "x-goog-api-key") == credential.value)
precondition(startRequest.value(forHTTPHeaderField: "X-Goog-Upload-Protocol") == "resumable")
precondition(startRequest.httpBody != nil)

let uploadJSON = Data(
    #"{"file":{"name":"files/abc123","uri":"https://example.invalid/file","mimeType":"audio/wav"}}"#.utf8
)
let uploadedFile = try parseGeminiUploadResponse(uploadJSON)
precondition(uploadedFile.name == "files/abc123")
precondition(uploadedFile.mimeType == "audio/wav")

let interactionRequest = try makeGeminiInteractionRequest(
    GeminiInteractionInput(
        credential: credential,
        file: uploadedFile,
        mode: .regular
    )
)
precondition(interactionRequest.url?.query == nil)
let interactionBody = try JSONSerialization.jsonObject(with: interactionRequest.httpBody!) as! [String: Any]
precondition(interactionBody["model"] as? String == "gemini-3.5-transcribe")
let generationConfig = interactionBody["generation_config"] as! [String: Any]
let transcriptionConfig = generationConfig["transcription_config"] as! [String: Any]
let mode = transcriptionConfig["mode"] as! [String: Any]
precondition(mode["type"] as? String == "verbatim")

let directOutputJSON = Data(#"{"output_text":"  Hello from Gemini.  "}"#.utf8)
let directOutput = try parseGeminiInteractionResponse(directOutputJSON)
precondition(directOutput == "Hello from Gemini.")

let stepOutputJSON = Data(
    #"{"steps":[{"type":"model_output","content":[{"type":"text","text":"First"},{"type":"text","text":"Second"}]}]}"#.utf8
)
let stepOutput = try parseGeminiInteractionResponse(stepOutputJSON)
precondition(stepOutput == "First\nSecond")

do {
    _ = try parseGeminiInteractionResponse(Data(#"{"steps":[]}"#.utf8))
    preconditionFailure("Empty responses must fail")
} catch GeminiTranscriptionError.emptyTranscript {
    // Expected.
}

let deleteRequest = try makeGeminiDeleteRequest(
    GeminiDeleteInput(credential: credential, fileName: uploadedFile.name)
)
precondition(deleteRequest.httpMethod == "DELETE")
precondition(deleteRequest.url?.absoluteString.hasSuffix("/v1beta/files/abc123") == true)
precondition(deleteRequest.url?.query == nil)

let errorJSON = Data(#"{"error":{"code":429,"message":"Quota exceeded","status":"RESOURCE_EXHAUSTED"}}"#.utf8)
precondition(parseGeminiAPIError(errorJSON, fallback: "fallback") == "Quota exceeded")

print("Gemini transcription contract tests passed")
