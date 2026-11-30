#!/bin/zsh
set -euo pipefail

repo_root="${0:A:h:h}"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/eva-dictation-contracts.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT

xcrun swiftc \
  -parse-as-library \
  "$repo_root/eva/CapturedSpeechContracts.swift" \
  "$repo_root/eva/ClassifyCapturedSpeech.swift" \
  "$repo_root/eva/DictationSessionContracts.swift" \
  "$repo_root/eva/GeminiLiveCircuitBreakerContracts.swift" \
  "$repo_root/eva/AllowsGeminiLive.swift" \
  "$repo_root/eva/ReduceGeminiLiveCircuitBreaker.swift" \
  "$repo_root/eva/ReduceDictationSession.swift" \
  "$repo_root/eva/SiriRemoteReportDecoder.swift" \
  "$repo_root/eva/StreamingCaptureBufferPolicy.swift" \
  "$repo_root/scripts/dictation-session-contract-tests/main.swift" \
  -o "$build_dir/dictation-session-contract-tests"

"$build_dir/dictation-session-contract-tests"
