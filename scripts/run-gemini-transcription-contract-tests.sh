#!/bin/zsh
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
test_build_dir="$(mktemp -d "${TMPDIR:-/tmp}/eva-gemini-contract-tests.XXXXXX")"
trap 'rm -rf "$test_build_dir"' EXIT

xcrun swiftc \
  "$project_root/eva/TranscriptionBackend.swift" \
  "$project_root/eva/LoadTranscriptionBackend.swift" \
  "$project_root/eva/SaveTranscriptionBackend.swift" \
  "$project_root/eva/GeminiTranscriptionMode.swift" \
  "$project_root/eva/LoadGeminiTranscriptionMode.swift" \
  "$project_root/eva/SaveGeminiTranscriptionMode.swift" \
  "$project_root/eva/GeminiTranscriptionTransport.swift" \
  "$project_root/eva/LoadGeminiTranscriptionTransport.swift" \
  "$project_root/eva/SaveGeminiTranscriptionTransport.swift" \
  "$project_root/eva/GeminiTranscriptionContracts.swift" \
  "$project_root/eva/GeminiLiveContracts.swift" \
  "$project_root/eva/ResolveTranscriptionBackend.swift" \
  "$project_root/eva/MakeGeminiLiveTokenRequest.swift" \
  "$project_root/eva/ParseGeminiLiveTokenResponse.swift" \
  "$project_root/eva/MakeGeminiLiveWebSocketRequest.swift" \
  "$project_root/eva/EncodeGeminiLiveCommand.swift" \
  "$project_root/eva/ParseGeminiLiveServerEvent.swift" \
  "$project_root/eva/GeminiWebSocketContracts.swift" \
  "$project_root/eva/MakeGeminiWebSocketHandshake.swift" \
  "$project_root/eva/ValidateGeminiWebSocketHandshake.swift" \
  "$project_root/eva/EncodeGeminiWebSocketFrame.swift" \
  "$project_root/eva/DecodeGeminiWebSocketFrame.swift" \
  "$project_root/eva/DescribeGeminiWebSocketClose.swift" \
  "$project_root/eva/MakeGeminiUploadStartRequest.swift" \
  "$project_root/eva/ParseGeminiUploadResponse.swift" \
  "$project_root/eva/MakeGeminiInteractionRequest.swift" \
  "$project_root/eva/ParseGeminiInteractionResponse.swift" \
  "$project_root/eva/ParseGeminiAPIError.swift" \
  "$project_root/eva/MakeGeminiDeleteRequest.swift" \
  "$project_root/eva/TranscodeForGeminiUpload.swift" \
  "$project_root/eva/GeminiLiveAudioEncoder.swift" \
  "$project_root/eva/GeminiLiveAudioEncoder+Encode.swift" \
  "$project_root/eva/GeminiLiveAudioEncoder+Flush.swift" \
  "$project_root/eva/GeminiLiveFinalTimeout.swift" \
  "$project_root/scripts/gemini-transcription-contract-tests/main.swift" \
  -o "$test_build_dir/gemini-contract-tests"

"$test_build_dir/gemini-contract-tests"
