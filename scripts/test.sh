#!/bin/bash
# Runs `swift test` using the Swift Testing framework.
#
# Why this script exists: this machine has only the Xcode Command Line Tools
# (no full Xcode app), so XCTest.framework is unavailable and `swift test`
# fails with "XCTest not available". Swift Testing (the modern `import Testing`
# framework) IS bundled with the Swift 6 toolchain at
#   /Library/Developer/CommandLineTools/Library/Developer/Frameworks/Testing.framework
# but `swift test` still builds an .xctest bundle that links against it via
# @rpath, and the dynamic linker can't resolve that path at runtime. The fix:
# add the framework search path at compile time AND drop a symlink to
# Testing.framework into the build output dir (3 levels above the .xctest
# bundle, where @rpath/../../../Testing.framework resolves to) before running.
#
# All tests use `import Testing` / `@Test` / `#expect`, never XCTest.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FRAMEWORKS_DIR="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
EXTRA_FLAGS=(-Xswiftc -F -Xswiftc "$FRAMEWORKS_DIR")

BIN_PATH="$(swift build --show-bin-path "${EXTRA_FLAGS[@]}" "$@")"
mkdir -p "$BIN_PATH"
ln -sfn "$FRAMEWORKS_DIR/Testing.framework" "$BIN_PATH/Testing.framework"

swift test --disable-xctest "${EXTRA_FLAGS[@]}" "$@"
