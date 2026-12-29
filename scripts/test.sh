#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVELOPER_DIR_PATH="$(xcode-select -p 2>/dev/null || true)"

TEST_ARGS=(
  --package-path "$ROOT_DIR"
)

if [[ -n "${SWIFT_SCRATCH_PATH:-}" ]]; then
  TEST_ARGS+=(--scratch-path "$SWIFT_SCRATCH_PATH")
fi

if [[ "$DEVELOPER_DIR_PATH" == "/Library/Developer/CommandLineTools" ]]; then
  CLT_TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
  TEST_ARGS+=(
    --disable-xctest
    --enable-swift-testing
    -Xswiftc -plugin-path
    -Xswiftc "$CLT_TESTING_PLUGIN"
  )
fi

if [[ $# -gt 0 ]]; then
  TEST_ARGS+=("$@")
fi

exec swift test "${TEST_ARGS[@]}"
