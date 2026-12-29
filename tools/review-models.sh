#!/bin/sh
# Launch only the UI Testing build with a fresh mock CLI and isolated review profile.
set -eu
cd "$(dirname "$0")/.."
scene=${1:?Supply a Models scene from docs/validation/S14-model-info.md or S13-cached-models.md}
appearance=${2:-light}
frame=${3:-default}
case "$scene" in
  models-qwen|models-qwen-stopped|models-qwen-missing|models-qwen-incomplete|models-qwen-link|\
  qwen-size|qwen-invalid|qwen-options|qwen-picker|qwen-slow|\
  models-info|models-info-stopped|models-info-small|models-info-menu|\
  models-cache|models-missing|models-terms|models-link|models-incomplete|models-conflict|\
  models-repair-plan|models-unreadable|models-checking|models-verifying|\
  models-owned|models-mixed|models-packed|models-smaller|models-plan|models-downloading|\
  models-resume|models-legacy|models-legacy-main|models-loading|models-unloading|models-trash|models-remove|disappearing|flux3-picker) ;;
  *) echo "Unknown review scene" >&2; exit 2 ;;
esac
case "$appearance" in light|dark) ;; *) exit 2 ;; esac
case "$frame" in default|small) ;; *) exit 2 ;; esac
products="$PWD/build/DerivedData/Build/Products/UI Testing"
app="$products/Resut Studio.app/Contents/MacOS/Resut Studio"
test -x "$app" && test -x "$products/ResutStudioMockCLI" || {
  echo "Build the Resut Studio UI Tests scheme for testing first." >&2
  exit 1
}
profile="$(mktemp -d "$PWD/build/models-review.XXXXXX")"
mkdir -p "$profile/data" "$profile/mock-engine" "$profile/hub" "$profile/store"
cp -R tests/fixtures/engine/v1/fixtures "$profile/data/fixtures"
cp "$products/ResutStudioMockCLI" "$profile/mock-engine/resut"
cp "$profile/mock-engine/resut" "$profile/mock-engine/resutd"
: > "$profile/mock-engine/mlx.metallib"
printf '%s\n' "$scene" > "$profile/data/scenario"
case "$scene" in
  models-qwen|models-info|models-info-small|models-info-menu) : > "$profile/data/running" ;;
esac
if [ "$scene" = models-resume ]; then : > "$profile/store/partial"; fi
export RESUT_STUDIO_REVIEW_PROFILE="$profile" RESUT_STUDIO_REVIEW_SCENE="$scene"
export RESUT_STUDIO_REVIEW_APPEARANCE="$appearance" RESUT_STUDIO_REVIEW_FRAME="$frame"
export HF_HUB_CACHE="$profile/hub"
unset RESUT_STUDIO_UI_MOCK_CLI
exec "$app" -ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO
