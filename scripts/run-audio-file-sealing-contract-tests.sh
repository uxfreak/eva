#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/eva-audio-sealing-contracts.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode-27.0.0.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode-27.0.0.app/Contents/Developer
fi

xcrun swiftc \
  -parse-as-library \
  -framework AVFoundation \
  -framework Speech \
  "$ROOT/eva/CapturedAudioChunk.swift" \
  "$ROOT/eva/SpeechAnalyzerInputAdapter.swift" \
  "$ROOT/eva/CapturedSpeechContracts.swift" \
  "$ROOT/eva/AnalyzeRecordedSpeech.swift" \
  "$ROOT/eva/SynchronizedAudioFileWriter.swift" \
  "$ROOT/scripts/audio-file-sealing-contract-tests/main.swift" \
  -o "$BUILD_DIR/audio-file-sealing-contracts"

"$BUILD_DIR/audio-file-sealing-contracts"
