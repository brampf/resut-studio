# S15 · Qwen-Image-2.1

Implementation checks on 2026-12-28 and 2026-12-29 on
`m/s15-qwen-image`, including the Studio 0.4.0 candidate changes after
`d001f31`. Claude owns the candidate commit and independent review.
See the [source release notes](S15-release-notes.md).

## Reference times

The owner supplied the first four reference Mac observations for the
validated Qwen revision. Claude supplied four more during review.
The UI makes no assumptions about cold or warm starts, repetition or
other Macs.

| Pixels | Seconds | Formatted time |
| --- | ---: | --- |
| 256 × 256 | 16 | 16 s |
| 1280 × 736 | 160 | 2 min 40 s |
| 1024 × 1024 | 172 | 2 min 52 s |
| 1536 × 1024 | 262 | 4 min 22 s |
| 1920 × 1088 | 359 | 5 min 59 s |
| 1440 × 2560 | 721 | 12 min 1 s |
| 2560 × 1440 | 723 | 12 min 3 s |
| 2048 × 2048 | 853 | 14 min 13 s |

The card shows 256 × 256, 1024 × 1024 and 2048 × 2048, the largest
measured area. The tooltip and VoiceOver value include all eight times.

Add further measured sizes to `ModelInformation.qwenTimings` in
[ModelManagement.swift](../../macOS/Core/ModelManagement.swift). Studio
makes no comparison against FLUX.2 for Qwen.

Claude reported that a 409-token description was followed almost
completely. A 4,167-token version with mostly repetitive detail lost
one requested object. The card suggests detailed descriptions without
recommending length. The summary tooltip and accessibility hint suggest
another seed for direction or pose mistakes. The Engine notes describe
seed-dependent examples. These observations establish no failure rate.

## Contract and offline CLI

The [Engine candidate notes](https://github.com/brampf/resut-engine/blob/6d1c2ea/docs/validation/0.4.0-release-notes.md),
[model guide](https://github.com/brampf/resut-engine/blob/6d1c2ea/README.md#qwen-image-21)
and [schema guide](https://github.com/brampf/resut-engine/blob/6d1c2ea/schemas/README.md#model-readiness-and-ownership)
identify the pin, terms, setup and reported limits. The tested CLI was
a clean Standard release build at `6d1c2ea` reporting 0.4.0. The optional
license is present on Qwen even when its files are missing.

- Compared all 21 schema files with the permitted Git blobs at that
  commit. All matched the preview. All 44 [inventory digests](../../tests/fixtures/engine/v1/SOURCE.md)
  passed. Recaptured two of the 111 labelled cases with the 0.4.0 CLI.
  The inventory was unchanged. The inspection message now distinguishes
  the required files from the extra QR image. Two historical JSONL
  replays cover cancellation and a successful switch.
  The earlier conformance examples were retained from Studio. No new
  Engine fixture directory was inspected.
- Built the Standard CLI offline with Cargo 1.99.1 and the published
  native environment. Set `CARGO_TARGET_DIR` and `MLX_RS_METAL_PATH`
  to separate directories under ignored Studio build output. The system
  launcher could not locate the installed Metal compiler. A build-local
  launcher selected that compiler and a writable module cache. Used
  `cargo build --offline --locked --release --jobs 6 --target-dir "$CARGO_TARGET_DIR" --target aarch64-apple-darwin -p resut --bins`.
- Used private, empty data, runtime, store and Hub cache roots under
  ignored build output. With the daemon stopped, checked the following
  public commands.

```sh
pin=d26bb61231c349cf6b7896fa83353113880e1ba3
"$cli" --version --json
"$cli" model list --events jsonl
"$cli" model download Qwen/Qwen-Image-2.1 --precision bf16 --plan --json
"$cli" model inspect Qwen/Qwen-Image-2.1 --revision "$pin" --json
# Add only the empty pinned directory to the isolated cache.
mkdir -p "$HF_HUB_CACHE/models--Qwen--Qwen-Image-2.1/snapshots/$pin"
"$cli" model list --events jsonl
"$cli" model inspect Qwen/Qwen-Image-2.1 --revision "$pin" --json
"$cli" model download Qwen/Qwen-Image-2.1 --precision bf16 --plan --events jsonl
```

The first inventory listed all four models as absent. Qwen inspection
also returned `absent` with its license. The empty snapshot
produced `error` and inspection returned `integrity_failed` on
`.gitattributes` with exit 5. Both plans had `supported: false` and zero
transfer bytes. The full diagnostic is available under **Missing files
in the shared cache**. No Engine download command ran without `--plan`.

Claude reported that a Hugging Face CLI 2.8.0 dry run of the preview’s
filtered command selected only 26 of 27 files, omitting `.gitattributes`.
Studio and the recaptured diagnostic use the same command for the
full revision, including the extra `assets/qr.png` ignored by the Engine.

```sh
hf download Qwen/Qwen-Image-2.1 --revision d26bb61231c349cf6b7896fa83353113880e1ba3
```

The mock test compares the entire line with Copy Command and checks that
`--revision` is the only option. Studio does not run the Hugging Face
command or accept the [publisher’s agreement](https://huggingface.co/Qwen/Qwen-Image-2.1/blob/d26bb61231c349cf6b7896fa83353113880e1ba3/LICENSE).

## Event replay and mock comparison

Claude supplied a public Qwen 1024 × 1024 stream from `b25f8f7` ending
in cancellation after step 1. The [sanitized replay](../../tests/fixtures/engine/v1/fixtures/qwen-cancel.jsonl)
keeps the original timing intervals and event payloads with synthetic
identifiers, build metadata and time origin. The test passes it through
Studio’s normal CLI reader. It checks that one measured step has no
estimate, then simulates a second 8,366 ms interval in memory. This gives
“About 5 min left”. Cancellation clears the estimate. The simulated event
is absent from the capture.

On 2026-12-29 Claude supplied four successful 256 × 256 public CLI
streams at the same pin. All four ended drawing with **`png`**, followed
by the success transition and result. The first run loaded FLUX.2 klein.
Each subsequent switch began with **`model_unload`** before `model_load`.
The [sanitized Z-Image replay](../../tests/fixtures/engine/v1/fixtures/z-image-switch.jsonl)
keeps the complete 18-event sequence through the successful result.
It excludes optional machine telemetry. Tests check the stage labels,
step counts, result state, effective settings and output dimensions.

| Stage | Progress | Studio label |
| --- | --- | --- |
| `model_unload` | Indeterminate | Switching model… |
| `model_load` | Indeterminate | Loading model… |
| `text_encoder` | Indeterminate | Reading prompt… |
| `denoiser` | Steps, starting at zero | Creating image… |
| `png` | Indeterminate | Finishing image… |

The [job event schema](../../tests/fixtures/engine/v1/schemas/job-event.schema.json)
keeps identifiers open. Studio retains `load` and `denoise` from the
older fixtures. Unfamiliar step stages can still drive estimates.
Unfamiliar indeterminate stages show “Working…”.

- **Events.** Compared the four mock streams in the same order against
  the captures. Sequence numbers, revisions, progress payloads, transitions
  and terminal states matched across all 104 events (12 FLUX.2, 18 Z-Image,
  25 FLUX 3 and 49 Qwen). Totals were 4, 9, 16 and 40 steps respectively.
  The mock skips both loading events on warm reuse, as seen in the earlier
  Qwen cancellation stream. The slow scene uses 30 seconds per step.
- **Results.** The cancellation error matches the captured code, message,
  retryability and job reference. Successful recordings include five
  precision rows and stage measurements. Qwen reports BF16 text encoding
  and denoising with FP32 decoding. The generated mock still uses a
  1 × 1 PNG, one transformer precision row and synthetic hardware settings.
  Only the sanitized switch replay supplies the recorded result structure
  with all five precision rows.
- **Capabilities.** The captures contain no discovery response. The
  ready mock agrees with the published pin, license, reference BF16,
  fixed 40 steps, omitted guidance control, scheduler, 32-pixel grid,
  side limits, area cap and 8,205 rendered tokens. Its 2000-pixel square
  is a synthetic budget. The mock simplifies admission to an area test,
  skips tokenization and uses fixture timeouts. Its normal Qwen scenes
  report 0.4.0, while both replays preserve the preview’s 0.3.0. The mock
  previously required explicit steps. An omitted count now also yields
  40, verified with a mock request.

## Build and Core checks

Xcode 27.3 and Swift 6.4.4. Used the [S4 compiler flags](S4-source-engine.md#commands)
and the [S6 direct XCTest method](S6-qualification.md#checks-run).
After defining `studio_flags`, run from the Studio root.

```sh
mkdir -p build/tmp build/empty-hub
export TMPDIR="$PWD/build/tmp" HF_HUB_CACHE="$PWD/build/empty-hub"
unset RESUT_STUDIO_REAL_ENGINE RESUT_STUDIO_FLUX3 RESUT_STUDIO_CACHE_CHECK
unset TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE TEST_RUNNER_RESUT_STUDIO_FLUX3 TEST_RUNNER_RESUT_STUDIO_CACHE_CHECK
studio_build() {
  xcodebuild -jobs 6 -project 'macOS/Resut Studio.xcodeproj' \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
    "OTHER_SWIFT_FLAGS=$studio_flags" "$@"
}
studio_build -scheme 'Resut Studio' build-for-testing
xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'
studio_build -scheme 'Resut Studio' -configuration Release build
studio_build -scheme 'Resut Studio UI Tests' build-for-testing
```

- Core passed 35 contract and 58 mock tests. Two opt-in live tests skipped,
  zero failures. Covered license presence, omission, null and wrong types,
  all five schemas, 0.3 and 0.4 discovery, local-only plans and commands,
  per-axis geometry, cap, presets, switching, saved settings, history,
  variations, fixed steps, cancellation and drawing time estimates.
  The follow-up checks cover the full timing list, three examples,
  US English and German formatting, snapshot bytes and the absence of
  estimates during switching, loading, text encoding and PNG output.
  The final discovery guard blocked malformed sizes before any mock
  generation attempt. The independent Engine area refusal probe uses
  a deliberately invalid request through the copied CLI invocation.
- Debug build-for-testing, arm64 Release build and the UI scheme’s
  build-for-testing passed. The UI target compiled 15 existing journeys.
  Debug, Release and UI Testing bundles all report 0.4.0.

## Qwen UI journeys

- `testQwenSetupAndInformation` checks the four models, live QHD estimate,
  terms, token limit, visible and spoken timings, seed tip and local-only
  setup. It checks the exact pinned command, restores the pasteboard and
  opens the incomplete snapshot diagnostic. It captures the card, missing
  setup and link result.
- `testQwenCreationAndCancellation` checks the 1280 × 720 adjustment to
  1280 × 736, terms, swap, QHD, typed correction, fixed steps, history,
  restored settings and Command-period cancellation. It checks frame
  stability and captures the correction, options, image and progress.

**First desktop run.** Both new journeys failed. A zero-width sizing
probe wrapped vertically fixed text almost one character per line.
The adjustment raised the hosted detail minimum from 741 to 1410 points.
The detail now wraps and scrolls inside its viewport. The timing grid
now exposes one static text with all eight readings, and menu icons no
longer supply unrelated names.

**Second desktop run.** All 15 older journeys passed. The reviewer
confirmed the window frame, timings and menu names. Setup stopped at the
unresponsive missing-files disclosure. Creation clicked the text beside
the unnamed seed switch. With the switch labelled and targeted directly,
the reviewer completed creation in 96 seconds.

Models now uses the full-width Settings disclosure row and keeps its
expanded state by model revision across refreshes. The seed toggle has
an explicit name and the journey targets the switch. Conditions are
checked before starting XCTest polling. The expanded card fit offscreen
in light and dark, so the full diagnostic containment check remains.

**Final desktop run.** All 17 journeys passed on 2026-12-29 in 181
seconds. The reviewer checked the screenshots, and the review scenes
kept the main window at its normal height. On the same source, all 35
contract and 58 mock tests, the Release build and the live four-model
check against Engine `62eb088` passed. VoiceOver listening and a
systematic accessibility audit were not done. The journeys check names,
values and keyboard cancellation. The [offscreen regression](../../tests/WindowLayout.swift)
passed in 11 states at both window sizes. Run `sh tools/check-window-layout.sh`
after the Debug build for testing. The sandbox run used the S4 flags above.

```sh
sh tools/check-window-layout.sh \
  -Xfrontend -in-process-plugin-server-path -Xfrontend "$studio_sdk_plugins/libSwiftInProcPluginServer.dylib" \
  -Xfrontend -plugin-path -Xfrontend "$studio_sdk_plugins/plugins" \
  -Xfrontend -plugin-path -Xfrontend "$studio_toolchain_plugins/plugins"
```

## Opt-in shared-cache check

The follow-up to `952e8b0` built for testing and passed all 93 offline
tests. Both live tests skipped. In a separate offline replay of the four
successful public streams above, Studio mapped all 88 progress events to
specific labels. Qwen produced 35 remaining-time estimates. The extended
live check was not run in that session.

Claude ran it on 2026-12-29 with Studio `2c9a898` and the clean Engine
0.4.0 release build from `62eb088`. **It passed** in 77 seconds for all
four models, without a skip.

With GPU approval, use a fresh shell in the Studio root and a short
checkout path for the daemon socket. Set `RESUT_GPU_LOCK` to the existing
shared lock, `HF_HUB_CACHE` to the authorized cache of complete snapshots
and `RESUT_STUDIO_TEST_CLI` to the release CLI. Use absolute paths for
the lock and cache. Run exactly this command once per Engine version.

```sh
RESUT_GPU_LOCK="$RESUT_GPU_LOCK" HF_HUB_CACHE="$HF_HUB_CACHE" \
  sh tools/check-cached-models.sh "$RESUT_STUDIO_TEST_CLI"
```

The script holds `lockf -k "$RESUT_GPU_LOCK"` around the selected test
and creates a fresh private root under `build/`. Confirm that
`RealEngineTests/testAllSupportedModelsFromSharedCache` passed without
a skip. Engine 0.3.x requires the original three models. Engine 0.4.x
also requires Qwen. The test compares stopped and live inventories,
checks every advertised model’s cache source and progress labels, and
exports and verifies one full-quality 256 × 256 PNG per model. For Qwen
it checks the license, 40 effective steps, no guidance, a remaining-time
estimate and Studio’s adjustment from 1280 × 720 to 1280 × 736 without
a second generation. It stops the private daemon and checks that the
store still reports zero model bytes.

## Offscreen checks

Used isolated mock profiles, SwiftUI sizing with a detached hosting
controller and in-memory rendering, in light and dark. No Studio window
was opened. Tested 540 and 660 points of content width inside the small
620 × 470 and default 740 × 690 Models layouts. The review run produced
62 renders including all four ready cards and the four indeterminate
stages of the Z-Image replay in both appearances. Repeated the Models
checks after refreshing the diagnostic and required-file size wording.
At the narrower width Qwen
needed about 180 points when ready, 249 when missing and 278 when
incomplete, before outer form insets. The 510-point link sheet needed
341 points of height. The three timing rows stayed aligned. The ready
card and setup instructions both showed “33,13 GB” in German. Dimensions
remained ungrouped on all four cards and in the full timing text.

Checked the prompt bar at 490 and 748 points, using the small 780 × 560
main window budget. The size panel measured 335 × 199, or 335 × 260 with
the invalid height and correction. More Options measured 310 × 164.
The isolated selection changed 1280 × 720 to 1280 × 736 with a notice.
Typing 720 again blocked Create. A 40-step mock at 30 seconds per step
showed two steps complete and “About 19 min left”, then confirmed
cancellation. The mock clock tests cover the later steps.

Native controls including links and fields can render as placeholders.
Glass and grouped forms can be blank in the image renderer. Measurements
use the host for these views. Confirm actual clipping, keyboard access,
VoiceOver and focus in the running app. No UI automation, real daemon,
GPU, model generation or personal cache was used.

## Review scenes

Use the UI Testing build. Run one command at a time and quit that review
copy before the next scene. Each gets its own mock profile. Change
`light` to `dark` or omit `small` for the default frame.

```sh
sh tools/review-models.sh models-qwen light small
sh tools/review-models.sh models-qwen-stopped dark small
sh tools/review-models.sh models-qwen-missing light small
sh tools/review-models.sh models-qwen-incomplete dark small
sh tools/review-models.sh models-qwen-link light small
sh tools/review-models.sh qwen-picker dark small
sh tools/review-models.sh qwen-size light small
sh tools/review-models.sh qwen-invalid dark small
sh tools/review-models.sh qwen-options light small
sh tools/review-models.sh qwen-slow dark small
```

1. Models scenes put Qwen first. Check the terms, the seed tip on the
   summary, all eight times on hover and with VoiceOver, and the live
   size estimate and its absence when stopped. Missing and incomplete show **Copy Command**. Expand
   the diagnostic. In **Add from Link**, click **Check Link**.
   There should be no managed Qwen download or smaller version.
2. Check the four-model menu, prompt restriction and terms link. In Size
   check the adjustment, portrait swap, QHD, typed correction and blocked
   Create. More Options shows 40 fixed steps and no guidance.
3. In the slow scene wait for two steps, then check elapsed and remaining
   time and cancel with Command-period. Verify history and reuse of
   effective settings with a successful mock image in the size scene.

Live generation, switching and cancellation in Studio remain for
separately coordinated checks. See [ADR 0010](../adr/0010-qwen-image.md).
