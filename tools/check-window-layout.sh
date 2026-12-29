#!/bin/sh
# Run after the Debug build for testing. Extra arguments go to swiftc.
set -eu
cd "$(dirname "$0")/.."
products="$PWD/build/DerivedData/Build/Products/Debug"
test -x "$products/ResutStudioMockCLI"
profile="$(mktemp -d "$PWD/build/window.XXXXXX")"
trap 'rm -rf "$profile"' EXIT
mkdir -p "$profile/mock-engine" "$profile/data" "$profile/hub" "$profile/store"
cp -R tests/fixtures/engine/v1/fixtures "$profile/data/fixtures"
cp "$products/ResutStudioMockCLI" "$profile/mock-engine/resut"
ln "$profile/mock-engine/resut" "$profile/mock-engine/resutd"
: > "$profile/mock-engine/mlx.metallib"
: > "$profile/data/running"
echo qwen-turbo-ready > "$profile/data/scenario"
export RESUT_STUDIO_REVIEW_PROFILE="$profile" RESUT_STUDIO_REVIEW_SCENE=qwen-turbo-ready
export HF_HUB_CACHE="$profile/hub"
xcrun swiftc -j 6 -swift-version 6 -parse-as-library -D DEBUG -module-cache-path build/layout-cache \
  -F "$products" -framework ResutStudioCore -Xlinker -rpath -Xlinker "$products" "$@" \
  $(find macOS/Studio -name '*.swift' ! -name ResutStudioApp.swift) tests/WindowLayout.swift -o "$profile/check"
"$profile/check"
