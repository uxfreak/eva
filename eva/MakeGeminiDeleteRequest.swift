//
//  MakeGeminiDeleteRequest.swift
//  eva
//
//  PURPOSE: Build a Files API deletion request for uploaded audio cleanup.
//  PURE: Yes.
//  IN: Credential and validated remote file name.
//  OUT: A DELETE URLRequest.
//

import Foundation

func makeGeminiDeleteRequest(_ input: GeminiDeleteInput) throws -> URLRequest {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_/"))
    guard input.fileName.hasPrefix("files/"),
          !input.fileName.dropFirst("files/".count).isEmpty,
          input.fileName.unicodeScalars.allSatisfy(allowed.contains),
          let endpoint = URL(
            string: "https://generativelanguage.googleapis.com/v1beta/\(input.fileName)"
          ) else {
        throw GeminiTranscriptionError.invalidResponse(operation: "file identity")
    }

    var request = URLRequest(url: endpoint)
    request.httpMethod = "DELETE"
    request.setValue(input.credential.value, forHTTPHeaderField: "x-goog-api-key")
    return request
}
