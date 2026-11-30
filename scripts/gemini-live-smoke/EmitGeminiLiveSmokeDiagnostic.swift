import Foundation

func emitGeminiLiveSmokeDiagnostic(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}
