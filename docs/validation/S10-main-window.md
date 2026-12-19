# S10 part 1 review

The native main window implements the selected [design](../../DESIGN.md).
Models and Settings keep their S9 content for part 2.

## Launch mock scenes

Run from the checkout root in a logged-in macOS session. Build the isolated
review app and its mock CLI with the existing UI scheme.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' \
  -scheme 'Resut Studio UI Tests' -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/S10UI build-for-testing
```

Choose one value each for scene, appearance and frame, and rerun the block for
each comparison. The command keeps its profile, mock state, cache and store
below the build directory.

```sh
studio_scene=result
studio_appearance=light
studio_frame=default
studio_products="$PWD/build/S10UI/Build/Products/UI Testing"
studio_profile="$(mktemp -d "$PWD/build/s10-review.XXXXXX")"
mkdir -p "$studio_profile/data" "$studio_profile/mock-engine"
cp -R tests/fixtures/engine/v1/fixtures "$studio_profile/data/fixtures"
cp "$studio_products/ResutStudioMockCLI" "$studio_profile/mock-engine/resut"
cp "$studio_profile/mock-engine/resut" "$studio_profile/mock-engine/resutd"
: > "$studio_profile/mock-engine/mlx.metallib"

case "$studio_scene" in
  result)
    studio_scenario=review-result
    sips -s format png design/ui/samples/fox-3.jpg --out "$studio_profile/data/review.png"
    ;;
  generating) studio_scenario=review-generating ;;
  error) studio_scenario=error:resource_refused ;;
  nomodel) studio_scenario=models ;;
  ready|firstrun|models|settings) studio_scenario=default ;;
esac
printf '%s\n' "$studio_scenario" > "$studio_profile/data/scenario"

RESUT_STUDIO_REVIEW_PROFILE="$studio_profile" \
RESUT_STUDIO_REVIEW_SCENE="$studio_scene" \
RESUT_STUDIO_REVIEW_APPEARANCE="$studio_appearance" \
RESUT_STUDIO_REVIEW_FRAME="$studio_frame" \
"$studio_products/Resut Studio.app/Contents/MacOS/Resut Studio"
```

Use `result`, `ready`, `generating`, `error`, `firstrun`, `nomodel`,
`models` or `settings` for the scene. The appearance is `light` or `dark`.
Use `small` for the 780 × 560 frame. Close each review app before starting
the next comparison.

## Native choices

- The stopped Engine’s model list supplies installed precisions. Studio offers
  conservative 256–1024 presets in 16-pixel increments while stopped. Create
  refreshes capabilities before building the request and validates the actual
  limits then. Steps and guidance controls follow the live advertisement.
- The public CLI reports the total queued count. The window shows that count
  while waiting. The CLI supplies no authoritative per-image queue position.
- An older history entry has no completed date or saved preview and appears in
  Earlier. A history entry falls back to its saved preview if the full image
  was pruned. If the Engine is stopped, the preview is available and the full
  image can open after an explicit Start.
- A bounded JPEG preview is stored inline in the private history file. The
  first history change writes revision 2 and preserves the earlier entries.
  Removing an entry removes its preview in the same atomic replacement.
- The high-contrast accent variants are `#39368B` in light appearance and
  `#4D47AD` in dark appearance. Both exceed 4.5:1 against a white label.
