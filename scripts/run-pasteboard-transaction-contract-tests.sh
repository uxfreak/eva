#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/eva-pasteboard-contracts.XXXXXX")"
trap 'rm -rf "$BUILD_DIR"' EXIT

xcrun swiftc \
  -parse-as-library \
  -framework AppKit \
  "$ROOT/eva/EvaPasteboardSnapshot.swift" \
  "$ROOT/scripts/pasteboard-transaction-contract-tests/main.swift" \
  -o "$BUILD_DIR/pasteboard-contracts"

"$BUILD_DIR/pasteboard-contracts"
