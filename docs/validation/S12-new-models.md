# S12 · New image models

## Initial review on 2026-12-20

The coordinator recorded the schemas in `b56f2f7`, the implementation in
`663e18e` and the initial handoff in `1a1014d` on `m/s12-new-models`.

| Tier | Observed result |
| --- | --- |
| Contract | 42 files matched both the permitted Engine snapshot and [recorded digests](../../tests/fixtures/engine/v1/SOURCE.md). Eight schemas changed. All 21 conformance fixture files stayed identical. |
| Core and mock CLI | 22 contract and Core tests plus 43 mock tests passed. Two opt-in real-Engine tests skipped. Zero failures. |
| Build | Debug test build, arm64 Release build and the separate UI scheme’s build-for-testing passed with Xcode 27.3 (27C47), Swift 6.4.4 and macOS 27.3. |
| Scene inputs | The UI build’s mock CLI returned three inventory and discovery rows for all eight scenes. FLUX 3 had fixed 16 steps and no guidance. Both Models scenes reported it absent. Their zero-transfer plans differed in local availability. |

The [README test command](../../README.md#build-and-test) encountered the
sandboxed macro loader. With the [in-process compiler flags](S4-source-engine.md#commands)
the build succeeded and the sandbox denied `com.apple.testmanagerd.control`.
The final run used the same flags and destination, the core scheme’s
`build-for-testing` action and the [direct XCTest fallback](S6-qualification.md#checks-run).
Both real-Engine opt-ins were unset. All build output, temporary test
directories and mock state stayed under `build/`.

The implementation checks used no app windows, UI or accessibility tests,
real Engine, model files or GPU. The independent reviewer opened all eight
mock scenes on macOS 27.3. Six looked right. Both Models scenes showed the
list without presenting the plan or starting the import.

## Review follow-up on 2026-12-20

The coordinator committed the fixes as `21d12ea` and the record as
`5f79e5d`. Claude accepted the S12 code and scenes.

- **Models startup.** The DEBUG scene looked for FLUX 3 once after the
  window refreshed. A restored Models window could refresh before Studio had
  a client. Connection then supplied the inventory without changing the
  configuration that keyed the task. A headless mock check forced both
  orderings for each scene. With refresh first, both initial lookups
  missed the row. With connection first, both found it. The reviewer's
  launch order was not instrumented.
- **Fix and coverage.** The scene now observes the available row and
  presents once through the same action as **Import…**. That button sets
  the sheet immediately, before the asynchronous plan check. It requires a
  populated inventory and has no dependency on the one-time lookup. In both
  startup orders the headless check obtained the missing-snapshot plan for
  `models-flux3`. For `models-flux3-import` it observed **Installing originals**
  and a ready conversion after starting the mock plan. This exercised the
  Studio and Models state without rendering SwiftUI.
- **Model comparison.** [S10](S10-main-window.md#models-comparison-and-installed-sizes)
  and the Engine's public N4 comparisons at 256 and 1024 square support
  FLUX.2 klein as fastest in the observed runs. The Engine README recommends
  it at QHD and records edge-detail loss in all five Z-Image QHD examples.
  FLUX 3's slower, high-precision calculation does not guarantee exact
  lettering or placement. The menu and Models share the same descriptions.
- **Form.** First use prefers 1024 × 1024 for each current model. A smaller
  allowed square or a size on the model's grid accommodates other limits.
  Saved settings take precedence. The FLUX 3 seed note follows the seed
  field. A supplied token limit must be positive.
- **Checks.** Xcode built the Core tests but the sandbox denied the test
  service. Direct XCTest passed 24 contract and Core tests and 44 mock tests
  with zero failures and two opt-in skips. Release and UI build-for-testing
  passed. Three new UI tests cover clicking **Import…** through confirmed
  installation and both automatic scenes. They compiled only. No UI or
  accessibility tests, real Engine or GPU work ran in this follow-up.

## Studio 0.3.0 on 2026-12-20

The local candidate on `release/0.3.0` awaits a coordinator commit over
`5f79e5d`. The code, project and fixture metadata diff from
`git diff --binary HEAD -- macOS tests | shasum -a 256` has SHA-256
`4facdbdeefb3d8026c00b1802c5db4146f0c622905dedeba274e8d44344ab2d4`.

| Check | Result |
| --- | --- |
| Engine 0.3.0 contracts | Compared the committed blobs at `8d5232b` with both local directories. All 21 v1 schemas and 21 conformance fixtures matched byte for byte and passed the [digest check](../../tests/fixtures/engine/v1/SOURCE.md). Only the source attribution changed. |
| Compatibility | Engine `>=0.3.0, <0.4.0`, CLI and discovery revision 1. The mock reports 0.3.0 with build metadata. The older 0.2.0 scenario gives the found and required versions. |
| Core and mock CLI | 24 contract and Core tests plus 45 mock tests passed, zero failures. Two real-Engine tests skipped. Xcode's test service was denied by the sandbox. The direct XCTest fallback ran the full bundle. |
| Builds | Release and UI build-for-testing passed with the in-process flags above. Debug, Release and UI Testing app metadata each reported 0.3.0. The Release app contained 21 schemas. |
| Preparation scope | No UI automation, accessibility checks, live Engine or GPU work ran in release preparation. See [coordinator checks](#coordinator-checks). |

The seven current mock scenes are listed below. The obsolete size-refusal
scene was removed. Tests compare all three models' presets, exercise QHD
in both orientations, restore large and custom sizes, accept the 2048 square
boundary and reject off-grid, out-of-range and over-cap requests.

### FLUX 3 cold runs

The coordinator supplied these Engine 0.3.0 measurements on the reference
Mac. They illustrate the effect of image size. Prompt length, hardware and
model residency also affect elapsed time. Studio displays no forecast.

| Size | Cold time |
| --- | ---: |
| 1280 × 720 | 2 min 8 s |
| 1024 × 1024 | 2 min 29 s |
| 1536 × 1024 | 3 min 54 s |
| 1920 × 1088 | 5 min 9 s |
| 2560 × 1440 (QHD) | 11 min 8 s |
| 2048 × 2048 | 13 min 25 s |

## Decisions and limits

- Inventory, live capabilities and confirmed plans identify catalog entries.
  Offline plans fill in missing known repositories and may return additional
  supported pins. A compatible build may list only two models. Unknown models
  retain the full repository name. Discovery describes installed conversions.
  The public interface lacks a per-model list of installable precisions.
  Studio offers only BF16 for FLUX 3 and checks other conversion choices
  through plans.
- Model revision keys separate form settings. Restore checks size as a pair,
  step and guidance ranges, seed and installed precision. When the saved
  model is absent, only the prompt is restored to the form. Live capabilities
  are checked on Create, including after a start. The original seed and
  prompt remain in the request and history.
- The optional `max_prompt_tokens` is a hint. The Engine counts the actual
  rendered prompt. Studio keeps the refusal text and numbers. FLUX 3 reports
  8,192 tokens and the same geometry as FLUX.2 and Z-Image, with 256–2560
  pixels per side on a 16-pixel grid and 4,194,304 pixels total at most.
  Elapsed time uses a monotonic clock.
  There is no completion estimate.
- A zero-transfer plan with `supported: false` can describe missing local
  inputs. Cache installation always passes `--offline`. A chosen folder
  goes through pinned `model import` followed by `model convert`. The two
  commands use the same consent, cancellation and restart handling. A
  cancellation between them can leave verified originals for later use.
  The public plan cannot price a specific folder on another volume. The
  full-copy allowance comes from the Engine README. License wording comes
  from that README and the plan. No additional use rights are inferred.
- Tests exercised both local routes, missing files, revision mismatch, disk
  refusal, long unchanged prompts, token counts, size refusal,
  history recovery, 16-step output and cancellation at the first step of
  a slow run. Mock timings, file sizes and token counts are synthetic.

## Launch mock scenes

The following commands record S12. For the current Models scenes and
real-Engine check, use [S13 validation](S13-cached-models.md).

Run from the checkout root in a logged-in review session. This command
only builds the app and UI test targets.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' \
  -scheme 'Resut Studio UI Tests' -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/S12UI build-for-testing
```

Choose one scene per launch. Use `light` or `dark` and `default` or `small`.
The result uses the existing design sample for the mock PNG. It makes no
claim about FLUX 3 output quality.

```sh
studio_scene=flux3-picker
studio_appearance=light
studio_frame=default
studio_products="$PWD/build/S12UI/Build/Products/UI Testing"
studio_profile="$(mktemp -d "$PWD/build/s12-review.XXXXXX")"
mkdir -p "$studio_profile/data" "$studio_profile/mock-engine"
cp -R tests/fixtures/engine/v1/fixtures "$studio_profile/data/fixtures"
cp "$studio_products/ResutStudioMockCLI" "$studio_profile/mock-engine/resut"
cp "$studio_profile/mock-engine/resut" "$studio_profile/mock-engine/resutd"
: > "$studio_profile/mock-engine/mlx.metallib"
printf '%s\n' "$studio_scene" > "$studio_profile/data/scenario"
if [ "$studio_scene" = flux3-result ]; then
  sips -s format png design/ui/samples/fox-3.jpg --out "$studio_profile/data/review.png"
fi
RESUT_STUDIO_REVIEW_PROFILE="$studio_profile" \
RESUT_STUDIO_REVIEW_SCENE="$studio_scene" \
RESUT_STUDIO_REVIEW_APPEARANCE="$studio_appearance" \
RESUT_STUDIO_REVIEW_FRAME="$studio_frame" \
"$studio_products/Resut Studio.app/Contents/MacOS/Resut Studio"
```

| Scene | Expected state without interaction |
| --- | --- |
| `flux3-picker` | Native menu with the three model names, FLUX 3 selected and Manage Models |
| `flux3-ready` | Full scene prompt, 1024 × 1024, More Options open with 16 fixed steps and no guidance field |
| `models-flux3` | Missing local snapshot, terms link, revision, space, cache and folder actions |
| `models-flux3-import` | Cache import in progress with Cancel, then conversion and installed state |
| `flux3-prompt` | Prompt refusal with 8200 and 8192 tokens, editable original text |
| `flux3-slow` | 16 steps over several minutes with elapsed time and Cancel |
| `flux3-result` | Finished mock fox image and FLUX 3 history entry |

## Coordinator checks

Run from the Studio root in a logged-in macOS session.

**Real FLUX 3.** After approval, use the existing shared GPU lock and an
authorized pinned snapshot in the normal cache or `HF_HUB_CACHE`. Allow
36 GiB for a full copy and conversion. Keep the checkout path short for
the daemon socket. The test imports offline, creates and verifies one
1024 × 1024 PNG, then stops the isolated daemon. It leaves the private
store, runtime and data in the printed directory for inspection.

```sh
(
  set -e
  : "${RESUT_GPU_LOCK:?Set the shared GPU lock path}"
  test -f "$RESUT_GPU_LOCK"
  printf 'Absolute path to the Engine 0.3.x resut executable: '
  IFS= read -r cli
  test -x "$cli"
  mkdir -p build
  root="$(mktemp -d "$(pwd -P)/build/f.XXXXXX")"
  printf 'Private test root: %s\n' "$root"
  lockf -k "$RESUT_GPU_LOCK" env \
    TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 \
    TEST_RUNNER_RESUT_STUDIO_FLUX3=1 \
    TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$root" \
    TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$cli" \
    TEST_RUNNER_HF_HUB_CACHE="${HF_HUB_CACHE:-${HF_HOME:-$HOME/.cache/huggingface}/hub}" \
    xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
      -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
      -only-testing:ResutStudioCoreTests/RealEngineTests/testFlux3CacheImportAndImage test
)
```

Confirm that the one selected test passed without a skip.

**UI and accessibility.** Quit open review copies first. The mock suite
includes keyboard and accessibility-label checks, the manual Import action
and both automatic Models scenes.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio UI Tests' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/S12UI test
```

Use the [manual accessibility checklist](S6-qualification.md#reviewer-checks)
for spoken VoiceOver, reading order, larger text, contrast and reduced motion.

## Real-Engine results and review

Claude reviewed the 0.3.0 changes at `ec41dda` on 2026-12-20 and found no blocking defect. On the reference Mac, with
Engine 0.3.0 at `c32c932` (clean Standard release build) and the GPU lock held:

- `testFlux3CacheImportAndImage` passed in 173.5 seconds: offline cache import, conversion, start, one verified
  1024 × 1024 PNG, stop. The image matches its description.
- `testRealEngineJourney` passed with FLUX.2 and Z-Image.

These tests drive Studio's Core code, not its windows.

**UI and accessibility suite.** The first run passed six of nine tests. A Models window restored by macOS from an earlier
run covered the main window and took the clicks and keys of the other three. The tests now launch without
restored windows. All nine then passed in 168.9 seconds, and the captured windows showed no layout defects. The app
code did not change. Spoken VoiceOver, larger text, increased contrast and reduced motion were not checked.
