# S11 · QHD sizes

## Checks on 2026-12-19

| Tier | Result |
| --- | --- |
| Contract | All 42 vendored files match Engine `bf39ec3` byte for byte and match the digests in [SOURCE.md](../../tests/fixtures/engine/v1/SOURCE.md). The changed Engine files are the capabilities fixture, capabilities schema and server-hello schema. |
| Core and mock CLI | 55 passed, one real-Engine opt-in skipped, zero failures via direct XCTest. The mock returned `invalid_input` on `/height` for 2560 × 2560 and `resource_refused` for Z-Image at 2016 × 2016, both before queueing. |
| Release build | arm64 Release build passed with Xcode 27.3 (27C47) on macOS 27.3. |
| UI build | The UI scheme passed `build-for-testing`. The app and UI tests compiled. |

The [README command](../../README.md#build-and-test) hit the sandboxed
macro loader. The [in-process macro flags](S4-source-engine.md#commands)
allowed compilation. The normal runner then hit the
`com.apple.testmanagerd.control` sandbox denial. The documented direct
XCTest command ran the full core suite. Both the Release and UI builds
used the same flags and kept their outputs under `build/`.

These checks used no real Engine or GPU. The real-Engine run below followed.
UI tests and the app window run followed, as recorded below.

## Review on 2026-12-19

The reviewer ran the full core scheme with the normal test runner on the
reference Mac: 55 passed, the real-Engine test skipped. They opened all five
scenes in light appearance and `size-qhd` in dark appearance at the small
window size. Each matched the table below. Create stayed available at QHD
and with the memory advisory, and was disabled only above the pixel cap.

While the Engine is stopped, Studio knows no live limits and offers presets
up to 1024 pixels per side. QHD appears once the Engine runs.

## Real Engine on 2026-12-19

With user approval, the reviewer ran the opt-in `RealEngineTests` journey
under the shared GPU lock against a standard release build of Engine
`a89106a` on the reference Mac (M5 Pro, 64 GB, macOS 27.3). Engine
`bf39ec3` differs from that commit only in documentation. The test passed
in 39 s:

- Klein refused 2560 × 2560 with `invalid_input` on `/height`, and Z-Image
  refused 2016 × 2016 with `resource_refused`, both before queueing.
- Both models generated 256 × 256. Copied invocations reproduced the same PNGs.
- The crash and restart journey left the running job `interrupted`.

A temporary copy of the same test, not committed, also selected the QHD
presets from live capabilities, generated and exported verified PNGs:

| Model | Size | Time in client | PNG bytes |
| --- | --- | ---: | ---: |
| FLUX.2 klein 4B | 2560 × 1440 | 57.7 s | 6,699,810 |
| Z-Image Turbo | 1440 × 2560 | 158.3 s | 7,354,119 |

Memory pressure stayed at level 1 and swap did not grow. This covers
Studio's Engine client.

## App window and UI suite on 2026-12-19

The reviewer opened the UI testing build in light appearance with an isolated
profile and the same Engine build and models, under the shared GPU lock:

- With the Engine stopped, the size popover offered no QHD. After Start
  Engine, 16:9 offered it and selected 2560 × 1440.
- FLUX.2 klein created the image in about a minute, with step progress and
  Cancel shown. The stored PNG is 2560 × 1440.
- After the window was closed and reopened, history showed the thumbnail and
  size. Selecting the entry restored the preview, prompt, QHD preset and Details.
- Memory pressure stayed at level 1 and swap did not grow.
- The accessibility tree exposed labels for the prompt, model, size, options,
  Create, Cancel, sidebar, sharing, Save PNG, Details and generated image controls.

The full UI suite then passed: 6 tests, zero failures, in 148 s with the mock
Engine. A first attempt ran no tests because macOS had not yet been
authorized for UI automation.

Not covered: a spoken VoiceOver pass, larger text, increased contrast and
Reduce Motion; Z-Image QHD and the save panel with the real Engine in the
app window. The client run above covers Z-Image QHD generation and export.

## Mock review scenes

Use the [S10 launch recipe](S10-main-window.md#launch-mock-scenes).
Build with its UI `build-for-testing` command, substituting
`-derivedDataPath build/S11UI` and appending
`"OTHER_SWIFT_FLAGS=$studio_flags"` if using the sandbox fallback.
Use these settings in the launch block, changing `studio_scene` for each case.

```sh
studio_scene=size-qhd
studio_appearance=light
studio_frame=default
studio_products="$PWD/build/S11UI/Build/Products/UI Testing"
```

In the launch block, the mock scenario name matches the scene. The app
starts the mock and opens the size popover with the following expected
states, without submitting a job.

| Scene | Model and size | Expected presentation |
| --- | --- | --- |
| `size-qhd` | Z-Image Turbo, 2560 × 1440 | 16:9 QHD selected, secondary caption about the right edge |
| `size-qhd-portrait` | Z-Image Turbo, 1440 × 2560 | 9:16 QHD selected, secondary caption about the bottom edge |
| `size-qhd-klein` | FLUX.2 klein, 2560 × 1440 | 16:9 QHD selected, no quality caption |
| `size-over-cap` | Z-Image Turbo, 2560 × 2560 | Create disabled, 4,194,304-pixel limit in the notice and popover |
| `size-memory` | Z-Image Turbo, 2016 × 2016 | Create available, advisory memory warning in the popover |

In an isolated profile for each of the five scenes, the UI build’s mock
CLI passed `start --json` and `capabilities --json`. All five responses
identified the two pinned models, with 256–2560 sides in multiples of
16, a cap of 4,194,304 pixels, and BF16 admissible squares of 2048 for
Klein and 2000 for Z-Image. Core tests verified the QHD choices, nearest
preset selection, exact caption text and refusal paths. The table’s
presentation column describes what to check in the running app.

The opt-in test checks refusals on a fresh isolated daemon before running
its existing small generations. The pixel-cap probe uses a rectangle
from the advertised axis ranges that exceeds the cap. The memory probe
chooses the first aligned square above the advertised estimate that
still fits the model’s geometry, or reports the memory refusal as
uncovered. Under the P4 default budget this selects Z-Image at 2016 × 2016.
