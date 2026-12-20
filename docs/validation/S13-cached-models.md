# S13 · Cached models just work

Implementation check on 2026-12-20, branch `m/s13-cache-models`. See
[ADR 0009](../adr/0009-cached-models.md) for the public contract and decisions.

## Results

| Tier | Observed |
| --- | --- |
| Contract | Compared 21 schemas and 21 fixtures with the corresponding Git blobs at Engine `bb9fe9f`. All 42 matched and passed the [SHA-256 inventory](../../tests/fixtures/engine/v1/SOURCE.md). Five schemas changed. |
| Core and mock CLI | 28 contract and Core tests plus 50 mock tests passed. Two opt-in live tests skipped. Zero failures. |
| Build | Xcode 27.3, Swift 6.4.4. Debug Core build-for-testing, arm64 Release build and the separate UI scheme’s build-for-testing passed. The UI target compiled 14 journeys. All three builds report 0.3.0. |
| Scene inputs | The launcher’s setup was exercised for all 26 scenes with a mock inventory query in place of the app launch. All returned three pins. |
| Headless state | Twenty-two isolated mock profiles exercised the Studio and Models state without rendering windows. Checks covered cache-only selection, activation and refresh, stopped and live inventory, synthetic Trash, private removal with shared fallback, file errors, plan preparation, transfer cancellation, inventory cancellation and retry, and a disappearing selection. |

Builds used the [in-process compiler flags](S4-source-engine.md#commands)
and the [direct XCTest method](S6-qualification.md#checks-run). The test
process used a temporary directory and synthetic Hub cache under `build/`
with real-Engine opt-ins unset. To repeat the Core run after setting up the
compiler flags as in S4, use the following commands.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  "OTHER_SWIFT_FLAGS=$studio_flags" build-for-testing
xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData "OTHER_SWIFT_FLAGS=$studio_flags" build
```

No Studio window, UI automation, real Engine, user cache, user preferences
or GPU was used. Verify the running app, keyboard focus, VoiceOver,
appearance, and real model behavior separately. The mock uses tiny synthetic
byte counts. Full download labels use published pinned sizes.

## Independent review follow-up

The reviewer accepted the original ready state and reported the cold-load
selection bug. The reviewer’s captures predate these changes. The following
checks used the revised code.

- Core exercised all four ready states, including a live mock capabilities
  reply during an active job for both `loading` and `unloading`. A headless
  Studio check called the activation handler during each job, then removed
  a synthetic model or precision and called it again. The selection and
  notice stayed unchanged until cancellation. Afterwards the model fell
  back to Z-Image or the version to 8-bit, with a notice.
- Identical integrity error codes on absent and occupied entries led to
  different actions. A synthetic incomplete plan needed 8 bytes and reused
  24 bytes. A conflict offered confirmed Trash and became **Not downloaded**
  after isolated removal. Permission errors, unsafe paths and redirected
  parents offered Refresh. The earlier Engine profile had no selectable model.
- The [official CLI guide](https://huggingface.co/docs/huggingface_hub/en/guides/cli)
  and [command reference](https://huggingface.co/docs/huggingface_hub/en/package_reference/cli)
  document commit hashes for `--revision` and glob patterns for `--exclude`.
  Compared all 26 keys in `assets` in the
  [Engine’s public pin](https://github.com/brampf/resut-engine/blob/bb9fe9f/docs/specs/flux3-image-klein-assets.json).
  None start with `variants/`. The license and notice files are retained.
  Core checked the exact text below and rejected malformed revisions.
  Studio copies this command only. It was never executed in this check.

```sh
hf download black-forest-labs/flux-3-image-klein --revision 3b767ff9b5261d71645e2ec49d87d298d955238d --exclude "variants/*"
```

## Open review scenes

Run from the Studio root. Use the UI Testing build, which requires an
isolated profile. Build it first if needed. The implementation check also passed the S4 compiler flags to this command.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio UI Tests' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build-for-testing
```

Run one command at a time. Quit that review copy before the next scene.
Each launch creates a new profile under `build/`. Add `dark` or `light`
and optionally `small` for the main window, for example
`sh tools/review-models.sh models-checking dark small`.

```sh
sh tools/review-models.sh models-cache
sh tools/review-models.sh models-loading
sh tools/review-models.sh models-unloading
sh tools/review-models.sh models-other
sh tools/review-models.sh flux3-picker
sh tools/review-models.sh models-missing
sh tools/review-models.sh models-terms
sh tools/review-models.sh models-incomplete
sh tools/review-models.sh models-repair-plan
sh tools/review-models.sh models-conflict
sh tools/review-models.sh models-unreadable
sh tools/review-models.sh models-checking
sh tools/review-models.sh models-verifying
sh tools/review-models.sh models-plan
sh tools/review-models.sh models-link
sh tools/review-models.sh models-downloading
sh tools/review-models.sh models-resume
sh tools/review-models.sh models-smaller
sh tools/review-models.sh models-owned
sh tools/review-models.sh models-mixed
sh tools/review-models.sh models-packed
sh tools/review-models.sh models-remove
sh tools/review-models.sh models-trash
sh tools/review-models.sh disappearing
sh tools/review-models.sh models-legacy
sh tools/review-models.sh models-legacy-main
```

- **Cache and picker** show three ready models. **Loading** and **unloading**
  keep FLUX.2 ready. **Other** expands the unrelated cache group.
- **Missing** shows **Not downloaded** and two online downloads. **Terms**
  puts the FLUX 3 steps and Copy Command first. **Incomplete** offers
  **Download Missing Files…**. **Repair plan** shows the smaller transfer.
  **Conflict** offers Trash and **unreadable** offers Refresh.
- **Checking** shows the main window and **verifying** opens Models.
  The mock waits 30 seconds. Cancel to see retry. **Plan** and **link**
  show the download options. **Downloading** runs a cancellable mock transfer
  for up to 45 seconds. **Resume** starts with a staged prefix.
- **Smaller** opens the version choice. **Owned** has private full quality
  and both packed versions. **Mixed** has shared BF16 and private 8-bit.
  **Packed** has only 8-bit. **Remove** and **Trash** present confirmations.
  Changes in a review profile affect only its mock files.
- **Disappearing** drops FLUX.2 on recheck after two seconds. Check that
  Z-Image is selected with a notice and the prompt stays intact. **Legacy**
  shows guidance in Models for a build without ownership fields. **Legacy
  main** shows **Update the Engine** and a button to open Settings.

## Real Engine check, pending authorization

Use an approved cache-aware release build, the existing shared GPU lock and
an authorized Hub cache containing all three complete pinned snapshots.
Set `RESUT_GPU_LOCK`, `HF_HUB_CACHE` and `RESUT_STUDIO_TEST_CLI` to their
absolute paths. Use a short checkout path for the daemon socket.

```sh
sh tools/check-cached-models.sh "$RESUT_STUDIO_TEST_CLI"
```

The script holds the lock around one selected XCTest. Confirm that
`RealEngineTests/testAllThreeFromSharedCache` ran without a skip. It checks
stopped inventory and live capabilities, creates and verifies one 256 × 256
full-quality PNG per model, stops its private daemon and checks for zero
private model bytes. It makes no download or removal request. It leaves
the fresh private root under `build/` for inspection. Live downloads and
real Trash remain outside this check.

## Wording for owner approval

Only these facts change in the [requirements](../requirements/Resut_Studio_Requirements.md).

- **UI-014** List readiness, selectable versions and locations. Keep shared
  cache sizes separate from Resut disk use.
- **UI-015** Offer ready precisions including verified cached full quality
  without conversion. Announce a replacement if the selection disappears.
- **NFR-005** Explicit consent covers downloads and changes to model files.
  Local verification may record private Engine receipts.
- **REL-013** An explicit CLI download may publish verified files to the
  shared cache. Existing consent rules for removal and stop remain.

## Reviewer-run acceptance

On 2026-12-20 the reviewer accepted `fb0892e` after rereading the
corrections and capturing the revised scenes, in light appearance and one
in dark. After owner approval the reviewer ran these checks on the
reference Mac.

- Core and mock suite, 78 passed and 2 live tests skipped.
- `tools/check-cached-models.sh` with the clean Engine build at `bb9fe9f`
  passed in 50 seconds. All three models were ready from the shared cache,
  each created and verified a 256 × 256 PNG, and the private store stayed
  empty. File identities, sizes and timestamps in the three shared
  repositories were unchanged.
- The `Resut Studio UI Tests` scheme passed all 14 journeys in 197 seconds
  with the mock CLI.

A manual VoiceOver session was not part of this run.
