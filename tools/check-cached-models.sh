#!/bin/sh
# Explicit live check only. Requires permission to use the GPU and all advertised snapshots.
set -eu
cd "$(dirname "$0")/.."
: "${RESUT_GPU_LOCK:?Set the shared GPU lock path}"
: "${HF_HUB_CACHE:?Set the absolute path to the authorized Hub cache}"
case "$HF_HUB_CACHE" in /*) ;; *) echo "Use an absolute cache path." >&2; exit 2 ;; esac
cli=${1:?Supply the path to the cache-aware resut executable}
test -f "$RESUT_GPU_LOCK" && test -x "$cli" && test -d "$HF_HUB_CACHE" || {
  echo "Check the shared lock, Engine executable and cache paths." >&2
  exit 1
}
cli="$(cd "$(dirname "$cli")" && pwd -P)/$(basename "$cli")"
mkdir -p build
root="$(mktemp -d "$(pwd -P)/build/c.XXXXXX")"
printf 'Private test root %s\n' "$root"
exec lockf -k "$RESUT_GPU_LOCK" env \
  TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 TEST_RUNNER_RESUT_STUDIO_CACHE_CHECK=1 \
  TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$root" TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$cli" \
  TEST_RUNNER_HF_HUB_CACHE="$HF_HUB_CACHE" \
  xcodebuild -jobs 6 -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  -only-testing:ResutStudioCoreTests/RealEngineTests/testAllSupportedModelsFromSharedCache test
