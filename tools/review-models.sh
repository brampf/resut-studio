#!/bin/sh
# Launch only the UI Testing build with a fresh mock CLI and isolated review profile.
set -eu
cd "$(dirname "$0")/.."
scene=${1:?Supply a review scene from docs/testing.md or the list below}
appearance=${2:-light}
frame=${3:-default}
case "$scene" in
  memory-list|memory-page|memory-sizes|\
  models-qwen|models-qwen-stopped|models-qwen-missing|models-qwen-incomplete|models-qwen-link|\
  qwen-size|qwen-invalid|qwen-options|qwen-picker|qwen-slow|qwen-details|flux-details|\
  models-qwen-turbo|models-qwen-turbo-stopped|models-qwen-turbo-missing|models-qwen-turbo-link|\
  qwen-turbo-size|qwen-turbo-invalid|qwen-turbo-options|qwen-turbo-picker|qwen-turbo-slow|qwen-turbo-result|qwen-history|\
  models-info|models-info-stopped|models-info-small|models-info-menu|\
  models-cache|models-missing|models-terms|models-link|models-incomplete|models-conflict|\
  models-repair-plan|models-unreadable|models-checking|models-verifying|engine-missing|\
  models-owned|models-mixed|models-packed|models-leftovers|models-plan|models-downloading|\
  models-resume|models-legacy|models-legacy-main|models-loading|models-unloading|models-trash|models-remove|disappearing|flux3-picker|\
  use-settings|history-preview|job-in-history|job-selected|prompt-count|prompt-ignored|prompt-refused|settings-build|settings-different|\
  full-model-picker|history-reduced|long-prompt|panel|panel-off|panel-detail|settings|panel-attention) ;;
  *) echo "Unknown review scene" >&2; exit 2 ;;
esac
case "$appearance" in light|dark) ;; *) exit 2 ;; esac
case "$frame" in default|small) ;; *) exit 2 ;; esac
products="$PWD/build/UI/Build/Products/UI Testing"
if [ ! -x "$products/ResutStudioMockCLI" ]; then products="$PWD/build/DerivedData/Build/Products/UI Testing"; fi
app="$products/Resut Studio.app/Contents/MacOS/Resut Studio"
test -x "$app" && test -x "$products/ResutStudioMockCLI" || {
  echo "Build the Resut Studio UI Tests scheme for testing first." >&2
  exit 1
}
profile="$(mktemp -d "$PWD/build/models-review.XXXXXX")"
mkdir -p "$profile/data" "$profile/mock-engine" "$profile/hub" "$profile/store"
cp -R tests/fixtures/engine/v1/fixtures "$profile/data/fixtures"
if [ "$scene" != engine-missing ]; then
  cp "$products/ResutStudioMockCLI" "$profile/mock-engine/resut"
  cp "$profile/mock-engine/resut" "$profile/mock-engine/resutd"
  : > "$profile/mock-engine/mlx.metallib"
fi
case "$scene" in
  memory-*|panel*|settings*)
    for component in Metal Models Engine Contracts; do
      mkdir -p "$profile/mock-engine/Resut_Resut$component.bundle"
    done
    if [ "$scene" != panel-off ]; then : > "$profile/data/running"; fi
    ;;
esac
case "$scene" in
  use-settings) printf '%s\n' review-result > "$profile/data/scenario" ;;
  job-in-history|job-selected) printf '%s\n' qwen-turbo-history > "$profile/data/scenario" ;;
  prompt-*) printf '%s\n' models-cache > "$profile/data/scenario" ;;
  memory-*) printf '%s\n' models-qwen-turbo-memory > "$profile/data/scenario" ;;
  panel*|settings*)
    if [ "$scene" = settings-different ]; then : > "$profile/data/different-build"; fi
    printf '%s\n' models-qwen-turbo-panel > "$profile/data/scenario"
    sips -Z 384 design/ui/samples/fox-2.jpg --out "$profile/preview.jpg" >/dev/null
    cat > "$profile/prompt-history.json" <<JSON
{
  "revision": 2,
  "entries": [{
    "id": "21A81325-2A13-41D6-B994-182713676B70",
    "prompt": "A red fox sitting in fresh snow at sunrise, soft light",
    "modelID": "Qwen/Qwen-Image-2.1-Turbo@fc13ba1986fcb905854dc8de2f52eee395f49b5b",
    "width": 768, "height": 512, "steps": 8, "seed": "000000000000002a",
    "lockSeed": false, "precision": "bf16",
    "preview": "$(base64 -i "$profile/preview.jpg")"
  }]
}
JSON
    ;;
  full-model-picker|history-reduced) printf '%s\n' models-mixed > "$profile/data/scenario" ;;
  qwen-details|flux-details) printf '%s\n' qwen-details > "$profile/data/scenario" ;;
  qwen-history|qwen-turbo-result) printf '%s\n' qwen-turbo-ready > "$profile/data/scenario" ;;
  *) printf '%s\n' "$scene" > "$profile/data/scenario" ;;
esac
case "$scene" in use-settings|history-preview|job-in-history|job-selected|long-prompt|qwen-turbo-result|qwen-details|flux-details)
  sips -s format png design/ui/samples/fox-2.jpg --out "$profile/data/review.png" >/dev/null ;;
esac
if [ "$scene" = history-reduced ]; then
  cat > "$profile/prompt-history.json" <<'JSON'
{
  "revision": 2,
  "entries": [{
    "id": "21A81325-2A13-41D6-B994-182713676B70",
    "prompt": "A red fox sitting in fresh snow at sunrise, soft light",
    "modelID": "black-forest-labs/FLUX.2-klein-4B@e7b7dc27f91deacad38e78976d1f2b499d76a294",
    "width": 768,
    "height": 512,
    "steps": 4,
    "seed": "000000000000002a",
    "lockSeed": false,
    "precision": "u8"
  }]
}
JSON
fi
if [ "$scene" = qwen-history ]; then
  cat > "$profile/prompt-history.json" <<'JSON'
{
  "revision": 2,
  "entries": [{
    "id": "21A81325-2A13-41D6-B994-182713676B70",
    "prompt": "A red fox sitting in fresh snow at sunrise, soft light",
    "modelID": "Qwen/Qwen-Image-2.1@d26bb61231c349cf6b7896fa83353113880e1ba3",
    "width": 1280,
    "height": 736,
    "steps": 40,
    "seed": "000000000000002a",
    "lockSeed": true,
    "precision": "bf16"
  }]
}
JSON
fi
case "$scene" in
  models-qwen|models-qwen-turbo|models-info|models-info-small|models-info-menu) : > "$profile/data/running" ;;
esac
if [ "$scene" = models-resume ]; then : > "$profile/store/partial"; fi
export RESUT_STUDIO_REVIEW_PROFILE="$profile" RESUT_STUDIO_REVIEW_SCENE="$scene"
export RESUT_STUDIO_REVIEW_APPEARANCE="$appearance" RESUT_STUDIO_REVIEW_FRAME="$frame"
export HF_HUB_CACHE="$profile/hub"
unset RESUT_STUDIO_UI_MOCK_CLI
exec "$app" -ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO
