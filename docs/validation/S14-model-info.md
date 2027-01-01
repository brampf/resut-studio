# S14 · Model information

Implementation check on 2026-12-20 for the working tree on `m/s14-model-info`
over `059b369`. The owner approved the changes to UI-014, UI-016 and NFR-005
for 0.3.0. This record distinguishes published measurements from this
session’s mock checks. No new generation measurements were made.

## What the comparison means

The following sources are public Engine records at [`687134b`][engine].
Studio still uses the [S13 schema fixtures](../../tests/fixtures/engine/v1/SOURCE.md).
Each ratio divides elapsed seconds for the named model by elapsed seconds
for FLUX.2 klein at the same dimensions. Only the rounded comparisons
appear in Models.

| Source and size | Z-Image Turbo vs FLUX.2 klein | FLUX 3 Image Klein vs FLUX.2 klein |
| --- | --- | --- |
| [P4 regression][p4] and [N5 observations][n5], 1920 × 1088 | Cold CLI 91.821 / 34.381 ≈ 2.67×. Warm CLI 69.378 / 23.743 ≈ 2.92×. | Cold run / cold CLI 309.4 / 34.381 ≈ 9.00×. |
| [P4 pear][pear] and [N5 observations][n5], 2560 × 1440 | Cold CLI 165.595 / 58.703 ≈ 2.82×. Warm CLI means 140.905 / 48.978 ≈ 2.88×. | Cold runs 667.5 / 58.675 ≈ 11.38×. |

- P4 used the same pear prompt for FLUX.2 and Z-Image. Its smaller-size
  diagnostic retry for Z-Image gave 85.109 and 65.747 seconds, about
  2.48× and 2.77× against the original FLUX.2 measurements. The original
  observations and QHD repeats support “about 3 times as long.”
- N5 used fresh daemons and different prompts and builds. Its run times
  include loading and exclude CLI startup and export. P4 gives only CLI
  time for the smaller comparison. At QHD both records give run time.
  The two cold comparisons support a rough “about 10 times as long.”
  There is no paired warm FLUX 3 comparison here.
- FLUX.2 was fastest of the three in these comparisons. Timing varies
  with the Mac, prompt, size, version and residency. The estimates describe
  the tested profiles. They do not predict a particular request.

## Image observations and prompts

- [P4 independent review][quality] found coherent FLUX.2 images across
  the frame and Z-Image detail problems toward the right in landscape
  and bottom in portrait at QHD. The review covered five prompts per
  model and one seed per prompt. See also [Studio S12](S12-new-models.md#review-follow-up-on-2026-12-20).
- [N5][n5] records readable shop lettering at 1344 × 768 and 1920 × 1088
  and detailed multi-object scenes with occasional omissions. The
  [Engine release notes][release] recommend describing the whole scene.
  The records support “a strong choice” for lettering and detailed
  scenes. They do not establish a best model in a controlled comparison.
- [ADR 0029][prompt] and [N4 boundary checks][boundary] document the
  16,384 Unicode-scalar input limit for FLUX.2 and Z-Image. A displayed
  character can count more than once. The tooltip and VoiceOver hint
  explain the counting rules for characters and tokens.
  FLUX 3 allows 8,192 rendered tokens including formatting. The
  [release notes][release] estimate 6,000–7,000 English words. Studio
  uses the lower end as a rough guide. A reported `max_prompt_tokens`
  takes precedence. The word estimate applies only at the tested limit.

## Image use

The [Engine license inventory][inventory] identifies the pinned releases.
These summaries point to the terms that govern each model. They do not
determine rights in an individual image.

- [FLUX.2 klein 4B license][klein] and [publisher card][klein-card]
  identify Apache 2.0 and allow commercial use.
- [Z-Image Turbo’s pinned card][z-card] declares Apache 2.0. This
  permits commercial use. The release has no standalone license file,
  so Studio links to the [Apache 2.0 text][apache].
- [FLUX Kommunity License][kommunity] sections 1(e) and 2(a)–(b) cover the
  mainly non-commercial grant and the commercial output exception for
  qualifying users below US$5 million in gross annualized revenue,
  including affiliates. The threshold alone does not establish
  eligibility. The visible summary gives the revenue limit. The tooltip
  and VoiceOver hint explain that gross annualized revenue includes
  affiliates. The link invites the user to read the license.

## Live size and disk use

The [capabilities contract][limits] defines `admissible_max_square` as
an advisory area budget. Use the preferred ready version’s side squared,
falling back to the model estimate only for the primary version. Choose
the largest by pixel area among [Studio presets](../../macOS/Core/SizePresets.swift)
that satisfy both axis limits, the grid, any `max_image_area` and that
budget. For example, 1920² admits 2560 × 1440 by area. The Engine still
checks the request. Omit the line if stopped, unavailable, missing an
estimate or unable to fit any preset. Unknown models and changed pins
get neutral text and only reported limits.

[Model ownership][ownership] separates cache, store and partial bytes.
The four scenes use [E5’s logical snapshot sizes][cache] of 15,980,131,745,
32,848,305,533 and 20,321,000,992 bytes in catalog order. The mock files
remain tiny. In normal use the Engine supplies disk usage. Storage retains
the cache location and whole-cache total. The bounded scan counts files
once by identity and keeps removal information only for supported models.
It no longer parses unrelated model metadata.

## Checks run

- The full Core suite passed with 31 contract and 51 mock tests, two
  opt-in real-Engine tests skipped and zero failures. Coverage includes
  area and grid limits, version selection, absent estimates, new models
  and revisions, prompt overrides, license destinations, shared files
  and safe removal.
- Release build and the UI scheme’s build-for-testing passed. The UI
  target compiled 15 journeys. Builds used the [S4 compiler flags](S4-source-engine.md#commands)
  and the [S6 direct XCTest method](S6-qualification.md#checks-run).
  The temporary directory and synthetic Hub cache were under `build/`.
  Real-Engine opt-ins were unset.
- All four launcher setups passed mock status and inventory checks with
  the app launch replaced by CLI queries. Each had three shared ready
  models and zero store bytes. The two full-size profiles reported sides
  of 2000, the small profile reported 1024 for FLUX 3, and the stopped
  inventory had no estimates. The 22 headless Studio and Models regression
  profiles also passed.
- No UI execution, screenshot capture, GPU, real Engine, personal cache,
  preferences or running Studio instance was needed. Review both appearances,
  keyboard focus, menu activation and VoiceOver, then run the UI journeys.

To repeat the build checks after setting the S4 compiler flags, use a
fresh shell in the repository root.

```sh
mkdir -p build/tmp build/empty-hub
export TMPDIR="$PWD/build/tmp" HF_HUB_CACHE="$PWD/build/empty-hub"
unset RESUT_STUDIO_REAL_ENGINE RESUT_STUDIO_FLUX3 RESUT_STUDIO_CACHE_CHECK
unset TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE TEST_RUNNER_RESUT_STUDIO_FLUX3 TEST_RUNNER_RESUT_STUDIO_CACHE_CHECK
studio_build() {
  xcodebuild -project 'macOS/Resut Studio.xcodeproj' \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
    "OTHER_SWIFT_FLAGS=$studio_flags" "$@"
}
studio_build -scheme 'Resut Studio' build-for-testing
xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'
studio_build -scheme 'Resut Studio' -configuration Release build
studio_build -scheme 'Resut Studio UI Tests' build-for-testing
```

## Screenshot review follow-up

The reviewer reported a clipped FLUX 3 link in both appearances. The card
now takes its full content height. The license link fits beside the summary
or moves directly below it. The redundant section heading is gone.

- Core and mock CLI checks passed again with 82 passes, two live skips and
  zero failures. US English and German checks cover the same local number
  format for token, word and character counts. Release and UI
  build-for-testing passed. The UI journey now checks the shorter labels
  and whether the full license link is visible and reachable.
- An isolated SwiftUI sizing check used the model information and storage
  views with a simplified ready header. It exercised the four mock states
  in light and dark at the default 740 × 690 and small 620 × 470 frames,
  plus a wider frame to check the inline link. Three inset allowances
  per frame gave 72 cases. All retained the content height under vertical
  compression. At 660 and 540 points of available width, the ready FLUX 3
  content measured about 146 and 161 points high respectively. The stopped
  state omitted **On this Mac** even with prior capabilities present.
- No window was opened. Final card padding and clipping in the grouped
  form still need visual confirmation. UI automation and VoiceOver were
  not run.

## Review scenes

After the UI build, run one command at a time from the repository root.
Each uses a fresh mock profile. Append `dark` for dark appearance. The
optional third argument `small` sets the main window to its minimum size. S19 opens the model page in the toolbar panel.

```sh
sh tools/review-models.sh models-info
sh tools/review-models.sh models-info-stopped
sh tools/review-models.sh models-info-small
sh tools/review-models.sh models-info-menu
sh tools/review-models.sh models-info light small
sh tools/review-models.sh models-info dark small
```

1. All three are Ready with QHD, prompt limits, license links and disk usage.
2. All three remain Ready with no **On this Mac** line.
3. FLUX 3 shows **Large (1024 × 1024)**. The others show QHD.
4. The FLUX.2 native menu opens with **Create smaller version…** above
   the file actions. Verify the same choice for Z-Image and its absence
   for FLUX 3. Check that the existing version sheet still opens.

[engine]: https://github.com/brampf/resut-engine/tree/687134b5f843690a9a2ffa22ad32298ed6e93e73
[p4]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/P4-qhd.md#L18-L40
[pear]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/P4-qhd.md#L117-L132
[quality]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/P4-qhd.md#L207-L223
[n5]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/N5-flux3-sizes.md#L10-L74
[release]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/0.3.0-release-notes.md#L41-L47
[prompt]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/adr/0029-flux3-prompt-length.md
[boundary]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/N4-flux3-inference.md#L145-L155
[inventory]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/provenance/license-inventory.md
[limits]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/schemas/README.md#L214-L249
[ownership]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/schemas/README.md#L162-L176
[cache]: https://github.com/brampf/resut-engine/blob/687134b5f843690a9a2ffa22ad32298ed6e93e73/docs/validation/E5-cache.md#L49-L56
[klein]: https://huggingface.co/black-forest-labs/FLUX.2-klein-4B/blob/e7b7dc27f91deacad38e78976d1f2b499d76a294/LICENSE.md
[klein-card]: https://huggingface.co/black-forest-labs/FLUX.2-klein-4B/blob/e7b7dc27f91deacad38e78976d1f2b499d76a294/README.md
[z-card]: https://huggingface.co/Tongyi-MAI/Z-Image-Turbo/blob/f332072aa78be7aecdf3ee76d5c247082da564a6/README.md
[apache]: https://www.apache.org/licenses/LICENSE-2.0
[kommunity]: https://huggingface.co/black-forest-labs/flux-3-image-klein/blob/3b767ff9b5261d71645e2ec49d87d298d955238d/LICENSE.md

## Reviewer-run acceptance

On 2026-12-20 the reviewer accepted `de63ee5` after the review fixes,
using screenshots of the four scenes in light and dark. The full Core and
mock suite passed 84 tests with two live opt-ins skipped. The `Resut Studio
UI Tests` scheme passed all 15 journeys in 218 seconds with the mock CLI.
A manual VoiceOver session was not part of this run.
