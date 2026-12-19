# S10 review

The native main window implements the selected [design](../../DESIGN.md).
Models and Settings use grouped native forms. The launch recipes use an isolated mock, including for store and cache changes.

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
  error) studio_scenario=review-resource ;;
  size-qhd|size-qhd-portrait|size-qhd-klein|size-over-cap|size-memory)
    studio_scenario="$studio_scene"
    ;;
  models|models-installed)
    studio_scenario=models
    mkdir -p "$studio_profile/store"
    printf 'bf16,u8' > "$studio_profile/store/installed"
    : > "$studio_profile/store/originals"
    ;;
  models-interrupted)
    studio_scenario=models
    mkdir -p "$studio_profile/store"
    : > "$studio_profile/store/partial"
    ;;
  models-other)
    studio_scenario=models
    studio_snapshot="$studio_profile/hub/models--example--language-model/snapshots/sample"
    mkdir -p "$studio_snapshot"
    mkfile -n 25m "$studio_snapshot/weights-q4.gguf"
    printf '%s\n' '{"model_type":"qwen3_5"}' > "$studio_snapshot/config.json"
    ;;
  models-installing) studio_scenario=models-installing ;;
  models-checking) studio_scenario=models-list-wait ;;
  nomodel|models-installable) studio_scenario=models ;;
  ready|firstrun|settings|settings-storage) studio_scenario=default ;;
  *) printf 'Unknown scene: %s\n' "$studio_scene"; exit 2 ;;
esac
printf '%s\n' "$studio_scenario" > "$studio_profile/data/scenario"

RESUT_STUDIO_REVIEW_PROFILE="$studio_profile" \
RESUT_STUDIO_REVIEW_SCENE="$studio_scene" \
RESUT_STUDIO_REVIEW_APPEARANCE="$studio_appearance" \
RESUT_STUDIO_REVIEW_FRAME="$studio_frame" \
"$studio_products/Resut Studio.app/Contents/MacOS/Resut Studio"
```

The main scenes are `result`, `ready`, `generating`, `error`, `firstrun`
and `nomodel`. Use `models-checking` for the first inventory check in the
main window. `models` is an alias for `models-installed`. Use
`models-installable`, `models-installing`, `models-interrupted` or
`models-other` to see the other Models states. Use `settings` for Engine
settings and `settings-storage` for Storage. The appearance is `light` or
`dark`. The app uses a 780 × 560 review frame for `small` and 1180 × 760
otherwise. Close each review copy before starting the next comparison.

## Render the eye

From the checkout root, render progress 0, 0.5 and 1 in each appearance.
The helper uses SwiftUI’s ImageRenderer and writes only to the given folder.

```sh
mkdir -p build/s10-eye
xcrun swiftc -swift-version 6 -module-cache-path build/EyeModuleCache \
  -parse-as-library macOS/Studio/StudioEye.swift tools/render-studio-eye.swift \
  -o build/render-studio-eye
build/render-studio-eye build/s10-eye
```

The six PNGs were compared with the reference SVG geometry and appearance
colors. For the SVG comparison, AppKit omits the filter layers, so the
reference shadows were checked against the reference’s filter settings.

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
  image can open with **Open Full Image**, which starts the Engine.
- A bounded JPEG preview is stored inline in the private history file. The
  first history change writes revision 2 and preserves the earlier entries.
  Removing an entry removes its preview in the same atomic replacement.
- The AppKit Return hook leaves marked text with the text input system.
  Actual input-method composition, VoiceOver and minimum-width layout
  still need a running-app check with the reviewer.
- The model installation confirmation describes any expected restart.
  Transfer can happen first. An unexpected running Engine requires a
  separate choice before Studio stops it.
- The high-contrast accent variants are `#39368B` in light appearance and
  `#4D47AD` in dark appearance. Both exceed 4.5:1 against a white label.


## Models comparison and installed sizes

The review of `39360ae` supplied the comparison for the pinned models.
On the reference Mac, one 768 × 512 full-quality image including model
loading took 16 s with FLUX.2 klein and 30 s with Z-Image Turbo. These
are single-run observations.

The reviewer supplied these rounded installed conversion sizes from the
[S9 live run](../../PLAN.md#s9--model-manager). The Models rows show them
as approximate values. Installation confirmation shows the byte count in
the current Engine check.

| Model | Full quality | 8-bit | 4-bit |
| --- | ---: | ---: | ---: |
| FLUX.2 klein | 14.1 GB | 10.6 GB | 8.8 GB |
| Z-Image Turbo | 20.3 GB | | |

Press Command-R to refresh the inventory when Models is active. The UI
journeys retain window screenshots in the test result bundle, including
the open controls, installation confirmation and both Settings panes.
The dark appearance journey uses the design’s pear image as mock output.

## Interface run on `2846e43`

The reviewer ran all six UI journeys. The Engine refusal and busy-stop
journey and the size preset and history journey passed. The other four
failed before completing, so their later steps have no passing result
on this build. The Settings layout was accepted.

The follow-up makes the Advanced and Hugging Face cache disclosure rows
clickable and uses the native accent for selected size presets. The test
audit addressed these issues:

| Journey | Audit findings |
| --- | --- |
| First run and Settings | Advanced is a disclosure control. The editor must appear before querying its fields, and the sheet must close before selecting Storage. The Storage pane has a different window query because the Engine controls disappear. |
| Create, save and cancel | Cancel is removed when generation ends. The wait now requires its disappearance and the cancellation status. The save-panel fallback uses the Save control without depending on a window title. |
| Keyboard generation and main-window labels | More options must finish closing before the Model click. The pop-up query excludes the menu bar, and the journey waits for the menu to close before opening Details. The Storage tab uses its control role and the screenshot uses the Storage pane’s window query. |
| Model plan, cancel, resume and remove | The window subtitle makes its title variable. The Add from Link control identifies the window. Link and resume have separate sheets, Cancel disappears, and the removal confirmation is resolved independently of the precision's Remove button. |

The follow-up passed 48 core and mock tests through direct XCTest after the
sandbox blocked Xcode’s test service. The real-Engine opt-in test was skipped.
UI build-for-testing passed with no new warnings. The follow-up UI suite
was compiled only.

## Interface run on `ac1a71b`

Five of six journeys passed on the reference Mac. The Models journey
stopped at “Add from Link opens a sheet.” The recording showed an Install
sheet without the link field. The plan, transfer, resume and removal steps
after that point have no passing result from this run.

The fix presents each sheet from its selected item. The removal alert
carries the restart choice with the item it confirms. The follow-up also
makes the Technical Details row clickable and uses native menu checkmarks
for the current model and precision.

Reading the unexecuted Models steps caught a second timing issue. The
confirmation could offer Install while the plan check still refreshed
free space, so clicking could close the sheet without starting the
operation. The action now waits for the check to finish. The journey
still requires the link field, dismissal before progress, and cancellation
before resume. It now also checks restart consent on the resume sheet and
removal alert and verifies both restarts and the installed precision with
the mock.

The follow-up passed 48 core and mock tests via direct XCTest after the
sandbox blocked Xcode’s test service. The real-Engine opt-in test was
skipped. UI build-for-testing passed with no new warnings. The UI suite
was compiled only.

## Interface run on `fc95273`

All six UI journeys passed on the reference Mac, with the mock Engine. The
model menu showed its checkmark, and the size popover highlighted the selected
ratio and size. Before the run the reviewer followed the Models flow by hand
on `ab78bb0`: link, check, install, cancel, resume and removal. That pass led
to the aligned install summary and the clearer accessibility labels.
48 core and mock tests passed; the real-Engine test was skipped.


## Real-Engine follow-up on `5436ac2`

The reviewer ran merged Studio with Engine `5915b77` on the reference Mac.
Create started the stopped Engine. FLUX.2 klein completed a 512 × 512
image in BF16. Z-Image Turbo completed a 768 × 512 image in BF16 in 31 s,
including model loading. With a fresh Engine data folder, the initial
inventory check took about 30 s for 77 GB.

The follow-up shows ongoing first checks after half a second and lets
users write a prompt while Studio verifies the models. Performance uses
the same decimal memory units as Models. Technical Details retains the
reported metric identifiers and byte counts.
