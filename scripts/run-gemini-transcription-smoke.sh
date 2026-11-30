#!/bin/zsh
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
smoke_mode="${1:-regular}"
if [[ "$smoke_mode" != "regular" && "$smoke_mode" != "smart" ]]; then
  echo "Usage: $0 [regular|smart]" >&2
  exit 2
fi
smoke_dir="$(mktemp -d "${TMPDIR:-/tmp}/eva-gemini-smoke.XXXXXX")"
trap 'rm -rf "$smoke_dir"' EXIT

/usr/bin/say -o "$smoke_dir/sample.aiff" "Eva Gemini transcription test."
/usr/bin/afconvert -f WAVE -d LEI16@16000 "$smoke_dir/sample.aiff" "$smoke_dir/sample.wav"

xcrun swiftc \
  -parse-as-library \
  "$project_root/eva/TranscriptionBackend.swift" \
  "$project_root/eva/GeminiTranscriptionMode.swift" \
  "$project_root/eva/GeminiTranscriptionContracts.swift" \
  "$project_root/eva/LoadGeminiCredential.swift" \
  "$project_root/eva/GeminiKeyStore.swift" \
  "$project_root/eva/MakeGeminiUploadStartRequest.swift" \
  "$project_root/eva/MakeGeminiUploadFinalizeRequest.swift" \
  "$project_root/eva/ParseGeminiUploadResponse.swift" \
  "$project_root/eva/MakeGeminiInteractionRequest.swift" \
  "$project_root/eva/ParseGeminiInteractionResponse.swift" \
  "$project_root/eva/ParseGeminiAPIError.swift" \
  "$project_root/eva/MakeGeminiDeleteRequest.swift" \
  "$project_root/eva/ValidateGeminiHTTPResponse.swift" \
  "$project_root/eva/UploadGeminiAudioFile.swift" \
  "$project_root/eva/CreateGeminiTranscription.swift" \
  "$project_root/eva/DeleteGeminiUploadedFile.swift" \
  "$project_root/scripts/gemini-transcription-smoke/main.swift" \
  -o "$smoke_dir/gemini-transcription-smoke"

env "$smoke_dir/gemini-transcription-smoke" "$smoke_dir/sample.wav" "$smoke_mode"
