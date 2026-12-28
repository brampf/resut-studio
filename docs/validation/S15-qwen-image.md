# S15 · Qwen-Image-2.1

Implementation checks on 2026-12-28 for the working tree on
`m/s15-qwen-image` over `4d9c321`. Claude owns the candidate commit and
independent review. The app still reports 0.3.0.

## Reference times

The owner supplied the first four reference Mac observations for the
validated Qwen revision. Claude supplied the fifth during review.
The UI makes no assumptions about cold or warm starts, repetition or
other Macs.

| Pixels | Seconds | Formatted time |
| --- | ---: | --- |
| 256 × 256 | 16 | 16 s |
| 1280 × 736 | 160 | 2 min 40 s |
| 1024 × 1024 | 172 | 2 min 52 s |
| 1536 × 1024 | 262 | 4 min 22 s |
| 1920 × 1088 | 359 | 5 min 59 s |

The card shows 256 × 256, 1024 × 1024 and the largest measured area.
The tooltip and VoiceOver value include every measurement.

Add further measured sizes to `ModelInformation.qwenTimings` in
[ModelManagement.swift](../../macOS/Core/ModelManagement.swift). Studio
makes no comparison against FLUX.2 for Qwen. The suggestion to try long
scene descriptions reflects the documented prompt capacity. No judgment
of image fidelity or lettering quality was made here.

## Contract and offline CLI

The [Engine release draft](https://github.com/brampf/resut-engine/blob/b25f8f7/docs/validation/0.4.0-release-notes.md),
[model guide](https://github.com/brampf/resut-engine/blob/b25f8f7/README.md#qwen-image-21-development-preview)
and [schema guide](https://github.com/brampf/resut-engine/blob/b25f8f7/schemas/README.md#model-readiness-and-ownership)
identify the pin, terms, setup and reported limits. The tested CLI was
a clean Standard release at `b25f8f7` reporting 0.3.0. The optional
license is present on Qwen even when its files are missing.

- Compared all 21 schema files with the permitted Git blobs at that
  commit. Five differed from the old pin. All 43 [inventory digests](../../tests/fixtures/engine/v1/SOURCE.md)
  matched. Two of the 111 labelled cases come from the public CLI.
  The inspection fixture includes the review correction below. The
  separate eight-event replay is a JSONL file.
  The earlier conformance examples were retained from Studio. No new
  Engine fixture directory was inspected.
- Used private, empty data, runtime, store and Hub cache roots under
  ignored build output. The first attempt with precreated non-private
  store directories returned `unsafe_path`. Fresh private roots worked.
  With the daemon stopped, checked the following public commands.

```sh
pin=d26bb61231c349cf6b7896fa83353113880e1ba3
"$cli" --version --json
"$cli" model list --events jsonl
"$cli" model download Qwen/Qwen-Image-2.1 --precision bf16 --plan --json
# In another isolated cache, create only the empty pinned directory.
mkdir -p "$HF_HUB_CACHE/models--Qwen--Qwen-Image-2.1/snapshots/$pin"
"$cli" model list --events jsonl
"$cli" model inspect Qwen/Qwen-Image-2.1 --revision "$pin" --json
"$cli" model download Qwen/Qwen-Image-2.1 --precision bf16 --plan --events jsonl
```

All four models were absent in the first inventory. The empty snapshot
produced `error` and inspection returned `integrity_failed` on
`.gitattributes` with exit 5. Both plans had `supported: false` and zero
transfer bytes. The full diagnostic is available under **Missing files
in the shared cache**. No Engine download command ran without `--plan`.

Claude reported that a Hugging Face CLI 2.8.0 dry run of the preview’s
filtered command selected only 26 of 27 files, omitting `.gitattributes`.
Studio and the mock inspection fixture now use the pending Engine text.

```sh
hf download Qwen/Qwen-Image-2.1 --revision d26bb61231c349cf6b7896fa83353113880e1ba3
```

Only the command line in the captured message changed. Recapture it
and verify the contract when the final Engine pin arrives. The mock
test compares the entire line with Copy Command and checks that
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

The [job event schema](../../tests/fixtures/engine/v1/schemas/job-event.schema.json)
requires a stage identifier but defines no closed list. It distinguishes
`steps` from `indeterminate`. The pinned public guides do not enumerate
decoder stage names. Studio uses steps even for unfamiliar identifiers,
excludes known setup and finishing stages and resets on stage changes.
Unknown indeterminate stages show “Working…”.

Compared the replay with an independently generated slow mock stream
cancelled after step 1. Also inspected mock capabilities and a successful
mock result for the same dimensions against the public guides.

- **Events.** The old mock used `load` and `denoise`. It now sends
  `text_encoder` with indeterminate progress, then `denoiser` starting at
  0 of 40. Only steps advance the extra simulated time. After excluding
  timestamps and build identity all eight mock events matched the replay,
  including the cancelling and cancelled transitions. The slow mock uses
  30 seconds per step. Its successful path adds a synthetic `decoder`
  stage to exercise the end of drawing.
- **Results.** The cancellation error now says “job was cancelled”.
  The state, code, retryability and job reference matched. The capture
  has no successful result. The success mock uses a 1 × 1 PNG, a single
  synthetic transformer precision row, zero effective guidance and no
  Qwen measurements. It cannot verify real output dimensions, component
  details for the BF16 language model and denoiser or FP32 decoder,
  warnings, timings or exact finishing stage names.
- **Capabilities.** The capture contains no discovery response. The
  ready mock agrees with the published pin, license, reference BF16,
  fixed 40 steps, omitted guidance control, scheduler, 32-pixel grid,
  side limits, area cap and 8,205 rendered tokens. Its 2000-pixel square
  is a synthetic budget. The mock simplifies admission to an area test,
  skips tokenization and uses fixture timeouts. Its normal Qwen scenes
  report 0.4.0, while the replay preserves the preview’s 0.3.0. The mock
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

- Core passed 34 contract and 56 mock tests. Two opt-in live tests skipped,
  zero failures. Covered license presence, omission, null and wrong types,
  all five schemas, 0.3 and 0.4 discovery, local-only plans and commands,
  per-axis geometry, cap, presets, switching, saved settings, history,
  variations, fixed steps, cancellation and drawing time estimates.
  The follow-up checks cover the full timing list, three examples,
  US English and German formatting, snapshot bytes and the absence of
  estimates even after multiple decoding events.
  The final discovery guard blocked malformed sizes before any mock
  generation attempt. The independent Engine area refusal probe uses
  a deliberately invalid request through the copied CLI invocation.
- Debug build-for-testing, arm64 Release build and the UI scheme’s
  build-for-testing passed. The UI target compiled 15 existing journeys.
  Debug, Release and UI Testing bundles all report 0.3.0.

## Offscreen checks

Used isolated mock profiles, SwiftUI sizing with a detached hosting
controller and in-memory rendering, in light and dark. No Studio window
was opened. Tested 540 and 660 points of content width inside the small
620 × 470 and default 740 × 690 Models layouts. The review run produced
54 renders including all four ready cards. At the narrower width Qwen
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

1. Models scenes put Qwen first. Check the terms, all five times on
   hover and with VoiceOver, the live size estimate and its absence
   when stopped. Missing and incomplete show **Copy Command**. Expand
   the diagnostic. In **Add from Link**, click **Check Link**.
   There should be no managed Qwen download or smaller version.
2. Check the four-model menu, prompt restriction and terms link. In Size
   check the adjustment, portrait swap, QHD, typed correction and blocked
   Create. More Options shows 40 fixed steps and no guidance.
3. In the slow scene wait for two steps, then check elapsed and remaining
   time and cancel with Command-period. Verify history and reuse of
   effective settings with a successful mock image in the size scene.

Larger measured times, real generation, switching and cancellation remain
for separately coordinated checks. See [ADR 0010](../adr/0010-qwen-image.md).
