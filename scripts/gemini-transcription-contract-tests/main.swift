import AVFoundation
import Foundation

let credential = GeminiCredential(value: "test-secret-must-not-leak", source: .environment)
precondition(!credential.description.contains("test-secret"))

precondition(GeminiTranscriptionMode.regular.apiValue == "verbatim")
precondition(GeminiTranscriptionMode.smart.apiValue == "smart")
precondition(GeminiTranscriptionMode.regular.liveAPIValue == "VERBATIM")
precondition(GeminiTranscriptionMode.smart.liveAPIValue == "SMART")

// Live final timeout grows with turn length (a ~20 s turn needed 3.3 s).
precondition(geminiLiveFinalTimeout(audioSeconds: 0) == .seconds(3))
precondition(geminiLiveFinalTimeout(audioSeconds: 20) == .milliseconds(6000))
precondition(geminiLiveFinalTimeout(audioSeconds: 20) > .milliseconds(3296))
precondition(geminiLiveFinalTimeout(audioSeconds: 600) == .seconds(12))
precondition(geminiLiveFinalTimeout(audioSeconds: -5) == .seconds(3))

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

do {
    try validateGeminiWebSocketHandshake(
        headerData: Data("HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\n\r\n".utf8),
        expectedAccept: handshake.expectedAccept
    )
    preconditionFailure("Non-101 upgrades must fail")
} catch GeminiLiveTranscriptionError.connectionFailed(let message) {
    precondition(message.contains("HTTP/1.1 403 Forbidden"))
}

let normalClose = describeGeminiWebSocketClose(payload: Data([0x03, 0xE8]) + Data("bye".utf8))
precondition(normalClose.code == 1000)
precondition(normalClose.reason == "bye")
precondition(normalClose.echoPayload == Data([0x03, 0xE8]))
precondition(normalClose.description.contains("1000") && normalClose.description.contains("bye"))
let policyClose = describeGeminiWebSocketClose(payload: Data([0x03, 0xF0]) + Data("Quota exceeded".utf8))
precondition(policyClose.code == 1008)
precondition(policyClose.description.contains("Quota exceeded"))
let emptyClose = describeGeminiWebSocketClose(payload: Data())
precondition(emptyClose.code == nil && emptyClose.echoPayload.isEmpty)
let invalidReasonClose = describeGeminiWebSocketClose(payload: Data([0x03, 0xE8, 0xFF, 0xFE]))
precondition(invalidReasonClose.code == 1000 && invalidReasonClose.reason == "<invalid UTF-8 reason>")
let closeFrame = try decodeGeminiWebSocketFrame(from: Data([0x88, 0x02, 0x03, 0xE8]))
precondition(closeFrame?.opcode == .close)
precondition(describeGeminiWebSocketClose(payload: closeFrame!.payload).code == 1000)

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

// Upload transcode: 48 kHz Float32 stereo hardware WAV -> 16 kHz mono Int16 WAV, source untouched.
let transcodeDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("eva-transcode-test-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: transcodeDirectory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: transcodeDirectory) }
let hardwareURL = transcodeDirectory.appendingPathComponent("hardware.wav")
let compactURL = transcodeDirectory.appendingPathComponent("compact.wav")
let sourceSeconds = 2.5
do {
    let hardwareFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let hardwareFile = try AVAudioFile(
        forWriting: hardwareURL,
        settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ],
        commonFormat: .pcmFormatFloat32,
        interleaved: false
    )
    let totalFrames = AVAudioFrameCount(sourceSeconds * 48_000)
    let sine = AVAudioPCMBuffer(pcmFormat: hardwareFormat, frameCapacity: totalFrames)!
    sine.frameLength = totalFrames
    for channel in 0..<2 {
        let samples = sine.floatChannelData![channel]
        for frame in 0..<Int(totalFrames) {
            samples[frame] = 0.5 * sinf(2 * .pi * 440 * Float(frame) / 48_000)
        }
    }
    try hardwareFile.write(from: sine)
    hardwareFile.close()
}
let hardwareAttributes = try FileManager.default.attributesOfItem(atPath: hardwareURL.path)
let hardwareSize = (hardwareAttributes[.size] as! NSNumber).int64Value
try transcodeForGeminiUpload(from: hardwareURL, to: compactURL)
let compactFile = try AVAudioFile(forReading: compactURL)
precondition(compactFile.fileFormat.sampleRate == 16_000)
precondition(compactFile.fileFormat.channelCount == 1)
precondition(compactFile.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatLinearPCM)
precondition(compactFile.fileFormat.streamDescription.pointee.mBitsPerChannel == 16)
precondition(compactFile.fileFormat.streamDescription.pointee.mFormatFlags & kAudioFormatFlagIsFloat == 0)
let compactSeconds = Double(compactFile.length) / compactFile.fileFormat.sampleRate
precondition(abs(compactSeconds - sourceSeconds) / sourceSeconds < 0.01, "duration \(compactSeconds)")
let compactSize = (try FileManager.default.attributesOfItem(atPath: compactURL.path)[.size] as! NSNumber).int64Value
precondition(compactSize * 10 < hardwareSize, "compact \(compactSize) vs hardware \(hardwareSize)")
let hardwareAfter = try FileManager.default.attributesOfItem(atPath: hardwareURL.path)
precondition((hardwareAfter[.size] as! NSNumber).int64Value == hardwareSize)
let hardwareReread = try AVAudioFile(forReading: hardwareURL)
precondition(hardwareReread.fileFormat.sampleRate == 48_000)

// Live encoder: one converter for the whole stream; flush() returns the resampler's tail.
do {
    let micFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    let encoder = try GeminiLiveAudioEncoder(inputFormat: micFormat)
    var streamedBytes = 0
    let chunkFrames: AVAudioFrameCount = 960
    for chunkIndex in 0..<50 {
        let chunk = AVAudioPCMBuffer(pcmFormat: micFormat, frameCapacity: chunkFrames)!
        chunk.frameLength = chunkFrames
        for frame in 0..<Int(chunkFrames) {
            let t = Float(chunkIndex * Int(chunkFrames) + frame) / 48_000
            chunk.floatChannelData![0][frame] = 0.5 * sinf(2 * .pi * 440 * t)
        }
        streamedBytes += try encoder.encode(chunk).count
    }
    let tail = try encoder.flush()
    precondition(!tail.isEmpty, "the resampler retains a tail that only flush() releases")
    let expectedBytes = 50 * Int(chunkFrames) / 3 * 2
    precondition(abs(streamedBytes + tail.count - expectedBytes) <= 4, "\(streamedBytes)+\(tail.count) vs \(expectedBytes)")
}

print("Gemini transcription contract tests passed")
