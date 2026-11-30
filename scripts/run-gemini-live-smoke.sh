#!/bin/zsh
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
smoke_mode="${1:-regular}"
if [[ "$smoke_mode" != "regular" && "$smoke_mode" != "smart" ]]; then
  echo "Usage: $0 [regular|smart]" >&2
  exit 2
fi
smoke_dir="$(mktemp -d "${TMPDIR:-/tmp}/eva-gemini-live-smoke.XXXXXX")"
trap 'rm -rf "$smoke_dir"' EXIT

/usr/bin/say -o "$smoke_dir/sample.aiff" "Eva live transcription should appear quickly."
/opt/homebrew/bin/ffmpeg -loglevel error -i "$smoke_dir/sample.aiff" \
  -f s16le -acodec pcm_s16le -ar 16000 -ac 1 "$smoke_dir/sample.pcm"

xcrun swiftc \
  -parse-as-library \
  "$project_root/eva/TranscriptionBackend.swift" \
  "$project_root/eva/GeminiTranscriptionMode.swift" \
  "$project_root/eva/GeminiTranscriptionContracts.swift" \
  "$project_root/eva/GeminiLiveContracts.swift" \
  "$project_root/eva/LoadGeminiCredential.swift" \
  "$project_root/eva/ParseGeminiAPIError.swift" \
  "$project_root/eva/ValidateGeminiHTTPResponse.swift" \
  "$project_root/eva/MakeGeminiLiveTokenRequest.swift" \
  "$project_root/eva/ParseGeminiLiveTokenResponse.swift" \
  "$project_root/eva/CreateGeminiLiveEphemeralToken.swift" \
  "$project_root/eva/MakeGeminiLiveWebSocketRequest.swift" \
  "$project_root/eva/EncodeGeminiLiveCommand.swift" \
  "$project_root/eva/ParseGeminiLiveServerEvent.swift" \
  "$project_root/eva/GeminiWebSocketContracts.swift" \
  "$project_root/eva/MakeGeminiWebSocketHandshake.swift" \
  "$project_root/eva/ValidateGeminiWebSocketHandshake.swift" \
  "$project_root/eva/EncodeGeminiWebSocketFrame.swift" \
  "$project_root/eva/DecodeGeminiWebSocketFrame.swift" \
  "$project_root/eva/DescribeGeminiWebSocketClose.swift" \
  "$project_root/eva/GeminiLiveWebSocket.swift" \
  "$project_root/eva/GeminiLiveWebSocket+Connect.swift" \
  "$project_root/eva/GeminiLiveWebSocket+Send.swift" \
  "$project_root/eva/GeminiLiveWebSocket+Receive.swift" \
  "$project_root/eva/GeminiLiveWebSocket+ReadBytes.swift" \
  "$project_root/eva/GeminiLiveWebSocket+SendBytes.swift" \
  "$project_root/eva/GeminiLiveWebSocket+Cancel.swift" \
  "$project_root/scripts/gemini-live-smoke/EmitGeminiLiveSmokeDiagnostic.swift" \
  "$project_root/scripts/gemini-live-smoke/main.swift" \
  -o "$smoke_dir/gemini-live-smoke"

/usr/bin/perl -e 'alarm 20; exec @ARGV' \
  /usr/bin/env \
  "$smoke_dir/gemini-live-smoke" "$smoke_dir/sample.pcm" "$smoke_mode"
