#!/bin/zsh
set -euo pipefail

repo_root="${0:A:h:h}"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/eva-hotkey-contracts.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT

xcrun swiftc \
  -parse-as-library \
  "$repo_root/eva/ReduceFnPushToTalk.swift" \
  "$repo_root/scripts/hotkey-contract-tests/main.swift" \
  -o "$build_dir/hotkey-contract-tests"

"$build_dir/hotkey-contract-tests"
