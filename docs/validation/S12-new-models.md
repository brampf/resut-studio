# S12 · New image models

## Candidate and results on 2026-12-20

The candidate is the working tree on `m/s12-new-models` over `9154e56`.
The Git index was read-only. The checked implementation and contract diff
has SHA-256 `85cffca34137ebef4fe09943d2fdcc50aaf19e1c3885fcf99cb4baf93d55a9b2`
from `git diff --binary HEAD -- macOS tests | shasum -a 256`.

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

No UI or accessibility tests ran. The app windows were not opened.
No real Engine, model files or GPU were used. Scene appearance, menu placement,
the folder panel and live installation still need independent review.

## Decisions and limits

- Inventory, live capabilities and confirmed plans identify catalog entries.
  Offline plans fill in missing known repositories and may return additional
  supported pins. An older two-model Engine remains usable. Unknown models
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
  rendered prompt. Studio keeps the refusal text and numbers. Discovery
  cannot express a discrete list of valid size pairs, so a valid preset by
  range and area may still be refused. Elapsed time uses a monotonic clock.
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
  refusal, long unchanged prompts, two synthetic token caps, size refusal,
  history recovery, 16-step output and cancellation at the first step of
  a slow run. Mock timings, file sizes and token counts are synthetic.

## Launch mock scenes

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
| `flux3-prompt` | Prompt refusal with 338 and 300 tokens, editable original text |
| `flux3-size` | The mock refuses 640 × 480 and suggests 512 × 512 |
| `flux3-slow` | 16 steps over several minutes with elapsed time and Cancel |
| `flux3-result` | Finished mock fox image and FLUX 3 history entry |

## Later real-Engine check

Only after approval, run the focused
`ResutStudioCoreTests/RealEngineTests/testFlux3CacheImportAndImage` under
`lockf -k "$RESUT_GPU_LOCK"`. Supply the selected CLI in
`RESUT_STUDIO_TEST_CLI`, an existing short, private test directory in
`RESUT_STUDIO_TEST_ROOT`, and the authorized pinned snapshot in the normal
cache or `HF_HUB_CACHE`. Set both `RESUT_STUDIO_REAL_ENGINE=1` and
`RESUT_STUDIO_FLUX3=1` for the test process. The test requires a fresh
`flux3` child directory, uses its own store, runtime and data, imports
offline, creates and verifies one 1024 × 1024 PNG, then stops the isolated
daemon. It leaves the private store and evidence for inspection.
