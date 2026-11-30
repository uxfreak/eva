//
//  MakeGeminiUploadFinalizeRequest.swift
//  eva
//
//  PURPOSE: Build the request that uploads and finalizes recorded audio bytes.
//  PURE: Yes.
//  IN: Server-provided upload URL and exact byte count.
//  OUT: A URLRequest suitable for URLSession.upload(fromFile:).
//

import Foundation

func makeGeminiUploadFinalizeRequest(_ input: GeminiUploadFinalizeInput) -> URLRequest {
    var request = URLRequest(url: input.uploadURL)
    request.httpMethod = "POST"
    request.setValue(String(input.byteCount), forHTTPHeaderField: "Content-Length")
    request.setValue("0", forHTTPHeaderField: "X-Goog-Upload-Offset")
    request.setValue("upload, finalize", forHTTPHeaderField: "X-Goog-Upload-Command")
    return request
}
