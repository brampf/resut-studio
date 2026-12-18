# S2 validation · Complete P0 generation client

## CPU core and launch

The full [README test command](../../README.md) passed on Apple Silicon with
Xcode 27.2 (27B52) and macOS 27.2.1 (26B131). It ran 25 passing CPU tests
with zero failures and skipped the opt-in GPU test. The CPU suite uses the
pinned Engine conformance fixtures and native mock CLI. It exercises all 16 valid structured errors, the invalid fixture
labels, exits 2–7 and an unknown exit, stream truncation and duplicate or
out-of-order observations, durable interruption, and responsiveness
during a fake job. It also checks Minimal with absent telemetry, explicit
estimated and unavailable measurements, request and shell quoting,
preferences migration and unknown revisions, bounded staging, and simulated
out-of-space save and export. The export simulation uses the public
`export_destination_io` error and leaves a partial stage for Studio to clean
up. The save simulation injects the Cocoa out-of-space write error and
verifies the existing destination bytes survive.

Build products and test results are under `build/DerivedData/`. For a launch
probe, run the Debug executable with `CFFIXED_USER_HOME` pointing to an empty
private directory under `build/` and an empty preference profile. Check that
it stays running and creates the isolated Application Support session
directory. The launch probe passed. The Debug app stayed running for six
seconds and created the isolated session directory. The probe then ended
its own process.

## GPU core

The opt-in test passed in 42.444 seconds. Both original and copied
invocations produced the verified PNGs below. The 2048×2048 request returned
`resource_refused` before queueing. After the daemon restart, Studio
observed the acknowledged job as `interrupted` and the separate status
query confirmed the durable outcome. Explicit stop returned `stopped`.

From the Studio root, supply the existing shared GPU lock and the Engine
`66a060d` release pair. The example uses the read-only Engine worktree and
the existing BF16 store. Keep the Engine default memory budget. The test
creates private data and runtime roots, generates each model, runs the
**exact** copied CLI text through a separate shell process, and verifies both
exported PNGs byte-for-byte. It also asserts refusal before acknowledgement at
2048×2048. For the restart case it identifies the daemon by the isolated
socket using `lsof`, interrupts only that process after an acknowledged job
starts running, starts a new epoch with the same roots, checks the durable
`interrupted` outcome and explicitly stops the daemon.

```sh
mkdir -p build/tmp
s2_root="$(mktemp -d "$(pwd -P)/build/s2.XXXXXX")"
engine_cli="$(cd ../worktrees/engine-main-66a060d && pwd -P)/build/target/release/resut"
engine_store="$(cd ../resut-engine && pwd -P)/build/g6a-model-store"
: "${RESUT_GPU_LOCK:?set to the existing shared GPU lock file}"
test -f "$RESUT_GPU_LOCK" && lockf -k "$RESUT_GPU_LOCK" env \
  TMPDIR="$(pwd -P)/build/tmp" \
  TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 \
  TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$s2_root" \
  TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$engine_cli" \
  TEST_RUNNER_RESUT_STUDIO_TEST_STORE="$engine_store" \
  xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
    -only-testing:ResutStudioCoreTests/RealEngineTests test
```

Both runs used the locked seed `000000000000002a` with the same Engine
build and BF16 store. The CLI and daemon reported Engine 0.1.0, commit
`66a060d9fea7a21790c86808e2080bae9d39f001`, clean, Standard, release,
`aarch64-apple-darwin`, feature `telemetry`, Rust 1.99.1
(`58cf8f9c3 2026-10-13`) and lockfile SHA-256
`b7bd38a10ea166cf5ad1442c8deb7c654c4d82d7352ecfe6a48bab701445129d`.

| Executable | SHA-256 |
|---|---|
| `resut` | `412faaa002054f4e1e50b00a238a7a99c61a1ec40f0afdaee24db106ab84128a` |
| `resutd` | `b61d854e9ce5cdb11f4a5a561ecded50dfd990ec0f6f47b2aed76eaa125cb8bb` |

| Model at 256×256 | Events | Measurements | Admissible square side | PNG bytes | Original and replay PNG SHA-256 |
|---|---:|---:|---:|---:|---|
| FLUX.2 Klein 4B | 12 | 29 | 1888 | 140480 | `4f34c7a0816dd714aea6f7f5b0a503cba3e329ba56510cc0312cf0108e55f670` |
| Z-Image-Turbo | 17 | 34 | 1680 | 137531 | `5ea34ef6738be2f917350ba553927c92f67d5d5c47e3d75a07965a1284e43da1` |

## In-app review procedure

The Debug app is at `build/DerivedData/Build/Products/Debug/Resut Studio.app`.
Claude owns the in-app checks, screenshots and manual VoiceOver note. Keep
locally identifying paths and identifiers out of screenshots. The clipboard's
CLI invocation contains the configured paths, so inspect it locally and
capture the Studio actions with no pasted invocation in frame.

### Real Engine

Use the release CLI and BF16 store above. Prepare a new private root under
`build/` for the review profile and Engine runtime. Run this from the Studio
root, with `engine_cli`, `engine_store` and `RESUT_GPU_LOCK` set as above.

```sh
ui_root="$(mktemp -d "$(pwd -P)/build/s2-ui.XXXXXX")"
mkdir -m 700 "$ui_root/profile" "$ui_root/d" "$ui_root/r"
printf 'CLI %s\nStore %s\nData %s\nRuntime %s\n' \
  "$engine_cli" "$engine_store" "$ui_root/d" "$ui_root/r"
test -f "$RESUT_GPU_LOCK" && lockf -k "$RESUT_GPU_LOCK" env \
  CFFIXED_USER_HOME="$ui_root/profile" TMPDIR="$(pwd -P)/build/tmp" \
  './build/DerivedData/Build/Products/Debug/Resut Studio.app/Contents/MacOS/Resut Studio'
```

1. In Settings enter the reported CLI, store, data and runtime paths. Leave
   the budget blank, Apply and Start. Generate a 256×256 pear with each
   model. Select the Metrics tab for the terminal status, elapsed time, and
   the measured and estimated values. A larger admitted size or more steps
   keeps a running stage visible longer.
2. Select Provenance. Capture effective settings and the copy controls.
   Verify the request contains the original prompt, seed and parameters.
   Run the copied invocation in another shell with the same daemon live
   while the review still holds the lock. Compare its reported artifact
   SHA-256 with the one from Studio's previous output. Save a PNG under
   `build/` and compare the file SHA-256. Check the proposed name
   `Resut-<first eight SHA-256 characters>.png` and the PNG extension.
3. Set both dimensions to 2048. Capture the advisory warning and refusal.
   Confirm that the prompt, dimensions and prior preview remain available.
   The warning uses the advertised admissible square. E1 preflight is
   deferred. Cancel an admitted running job and capture its terminal status.
4. To check coexistence, use Copy request JSON to create a request file under
   the isolated review root. Use the same CLI and overrides in a second
   terminal to submit via `generate --request FILE --detach --json`.
   Use an admitted size and high step count so the job spans the status
   polling interval. The Studio connection bar shows the active job and
   queue count. Cancel that job externally with `job cancel ID --json` and
   observe the terminal external status if Studio observed it running.
   Click Stop in Studio before quitting and releasing the GPU lock.

### Mock CLI screenshot states

Use a separate private profile from the real-Engine review. The helper is
built by `xcodebuild test`. Use the following setup from the Studio root.

```sh
mock_root="$(mktemp -d "$(pwd -P)/build/s2-mock.XXXXXX")"
mkdir -m 700 "$mock_root/profile" "$mock_root/data"
cp -R tests/fixtures/engine/v1/fixtures "$mock_root/data/fixtures"
printf '%s' long > "$mock_root/data/scenario"
products="$(pwd -P)/build/DerivedData/Build/Products/Debug"
printf 'CLI %s\nData %s\n' "$products/ResutStudioMockCLI" "$mock_root/data"
env CFFIXED_USER_HOME="$mock_root/profile" TMPDIR="$(pwd -P)/build/tmp" \
  "$products/Resut Studio.app/Contents/MacOS/Resut Studio"
```

Configure the printed CLI and `RESUT_DATA_ROOT` only. Apply, Start, enter any
prompt and generate at 256×256. From a second terminal replace the contents
of `data/scenario` under the mock root before each action, using
`printf '%s' "$scenario" > "$mock_root/data/scenario"` with the selected
scenario value.

| Screenshot state | Scenario and action |
|---|---|
| Live stage, steps and elapsed time | `long`. Generate and watch the status above Preview. |
| Estimated and explicitly unavailable values | `metrics` or `long`. Finish a job and open Metrics. |
| No telemetry from Minimal | `minimal`. Generate successfully, then open Metrics. |
| Provenance and copy actions | `metrics`. Finish and open Provenance. Focus each copy button. |
| Missing CLI | Launch with a fresh mock profile and capture the first-run message. |
| Invalid Settings path and clearing the error | In the fresh profile, type a relative CLI path and Apply. Capture the error with only the example relative value in view. Correct the field and verify the error clears before Apply. |
| Incompatible installation | `version`, then Refresh. `discovery` and `cli` exercise revision mismatches. Restore `default` and Refresh before returning to generation. |
| Individual structured errors | Use `error:<label>` and click Generate at 256×256. The labels are `invalid_input`, `unsafe_path`, `unsupported_field`, `unsupported_capability`, `incompatible_version`, `unavailable`, `not_found`, `permission_denied`, `execution_failed`, `integrity_failed`, `deadline_exceeded`, `cancelled`, `interrupted`, `queue_full`, `resource_refused` and `size_limit_exceeded`. |
| Explicit retry | `error:queue_full`. Confirm Retry is visible. Change to `metrics`, press Retry and observe success with the same submitted settings. |
| Bare exit fallback and lost acknowledgement | `exit:2` through `exit:7` or `exit:70` for fallback. Use `lost-submit` for truncation before acknowledgement. Generate once and check that no Retry button appears. |
| Terminal failure or cancellation after admission | `failed` then Generate, or `cancel` then Generate and Cancel when running. |
| Recovery of an acknowledged job | `reconnect` drops the stream and finishes after wait resumes. `interrupted` simulates loss and restart. In the mock root's data directory, create the mock markers `running` and `restarted` after the UI says Reconnecting. The next status poll reads the interrupted outcome. |
| Export permission, integrity, or destination I/O | Generate with `export-denied`, `bad-digest`, or `export-full`. First generate with `metrics` so the earlier image is available for comparison. An actual disk-full volume is unnecessary. |

### Keyboard and VoiceOver

For the keyboard-only capture use the system's existing keyboard navigation
configuration. Use Command-comma to open Settings. Use Tab and Shift-Tab
through the path fields, Choose and Apply, then Command-W to close Settings.
Use Tab and Space to activate Start and select the model. Type in Prompt,
then continue through Width, Height, any supported parameters, Seed and Lock
seed. Use Command-Return to generate and Command-period after acknowledgement
to cancel. Use Command-S after a successful run. Use the keyboard to operate
the save panel and the Preview, Metrics and Provenance tabs, and activate
both copy controls. Capture focus on a field and on the generation or copy
controls.

With VoiceOver, follow the same basic flow and record labels and reading
order for the Engine connection, generation fields, buttons, stage and step
progress, errors, Preview, Metrics and Provenance. Check that status and
unavailable telemetry remain understandable when read without the image.

## Reviewer result

Claude approved S2 on 2026-12-14 at candidate `340bbea`. Details and limits are
in PLAN.md. Real Engine `66a060d`: the copied CLI invocation reproduced Studio's
PNG SHA-256 `70e5c45ec5e9f6a4e82e56678db9d06d9f6c555dab21a156ea672c1d1210b200`.

| State | Screenshot |
|---|---|
| Running with stage and elapsed time | ![Running](S2/01-running.jpg) |
| Succeeded | ![Succeeded](S2/02-succeeded.jpg) |
| Metrics, measured and estimated (real Engine) | ![Metrics](S2/03-metrics.jpg) |
| Provenance and copy actions | ![Provenance](S2/04-provenance.jpg) |
| 2048² advisory warning | ![Warning](S2/05-size-warning.jpg) |
| Resource refusal, no Retry | ![Refusal](S2/06-refusal.jpg) |
| Telemetry unavailable (Minimal, mock) | ![Minimal](S2/07-telemetry-unavailable.jpg) |
| Retryable error with Retry (mock `queue_full`) | ![Retry](S2/08-error-retryable.jpg) |
| Estimated and unavailable values (mock) | ![Mock metrics](S2/09-metrics-estimated-unavailable.jpg) |
| Lost acknowledgement, no Retry (mock) | ![Lost](S2/10-lost-submit-no-retry.jpg) |
| Export disk full (mock) | ![Disk full](S2/11-export-disk-full.jpg) |
| Incompatible Engine version (mock) | ![Incompatible](S2/12-incompatible.jpg) |
