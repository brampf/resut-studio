# S1 validation · First image through the real Engine

**Status: needs-user (waiting for Engine E3).** The CPU-only Studio implementation
and tests are complete. The user approved Engine E3 on 2026-12-14 to implement
the published export command. The live core check and the in-app journey resume
after the Engine change merges.

The original Engine build rejected `artifact export ID --directory DIR --json`
with revision 1 `invalid_input` and `unknown or malformed command; see resut --help`.
The parser rejected the command before checking the destination. Studio uses
the published `artifact_export` reply, which carries artifact metadata and a
relative path under the explicitly supplied export directory.

## Commands and results

- **Build.** Xcode 27.2 (27B52), macOS 27.2.1 (26B131), native arm64. The
  Debug build using the [README command](../../README.md#build-and-test) succeeded.
- **Fixture and unit tier.** All 36 pinned files match the recorded SHA-256 values.
  All 94 labelled cases matched their expected validity (52 accepted, 42 rejected).
  Codable projections cover the documents used by Studio. The other documents
  are decoded as Codable JSON values and checked against the pinned schemas.
- **Mock-CLI tier.** The [README test command](../../README.md#build-and-test)
  ran 17 tests with zero failures, including the fixture and unit tier. It
  excludes `RealEngineTests`. The standalone Swift helper covers discovery and
  compatibility, daemon lifecycle, live JSONL progress, cancellation, reconnect,
  both advertised modes, the 2048 refusal, failed outcomes, and the published
  export command and reply. Tests verify PNG size and SHA-256, reject tampered
  and unsafe exports, and confirm a saved file survives session cleanup.
- **Live cancellation regression.** The mock initially timed out because the
  fixed-length pipe read delayed JSONL delivery until exit. Reading available
  bytes enabled cancellation while the mock generation process was still running.
- **Original GPU core integration.** The opt-in test ran on the reference Mac under the
  shared lock. It checked CLI SemVer and both interface revisions, observed the
  isolated daemon stopped, started it, read live capabilities, and generated
  the FLUX.2 Klein 4B pear at 256×256. Assertions passed for the queued and running
  events, progress, terminal success and model identity. The export request then
  failed. Cleanup returned `stopped`. Z-Image generation, SHA-256 and size
  verification, cancel, and actual 2048×2048 refusal remain unverified. Discovery
  did advertise 2048 in the registered dimensions and a lower admissible square.
  The CPU-only continuation excluded the real-Engine test and did not use the GPU.
- **Manual UI tier.** The Debug app was built. The reviewer owns its runtime journey
  and screenshots once the Engine export interface is available.

The CLI and daemon reported Engine 0.1.0, commit
`20fcaff55cffe4e88c12d342e073c0766830ecec`, clean, Standard, release,
`aarch64-apple-darwin`, feature `telemetry`, and Rust 1.99.1
(`58cf8f9c3 2026-10-13`). Binary SHA-256 values:

| Executable | SHA-256 |
|---|---|
| `resut` | `d45f18859ba6b5107502afb515e06cd6b9ecc7a9f57471191e0b31c46cd326db` |
| `resutd` | `1c9685b660d581332ca3d1d8bd3634e12e7f208c87fe2cd60d9f47c54bb46c35` |

### Reproduce the core check

The original run used `20fcaff`. For the next run after E3 merges, set
`ENGINE_CHECKOUT` to the approved, read-only checkout with the E3 release CLI.
Run from the Studio root and set `ENGINE_MODEL_STORE` to the verified BF16 directory
(`build/g6a-model-store` relative to the Engine checkout that holds the store).
Set `RESUT_GPU_LOCK` to the existing shared GPU lock. Use physical absolute
paths for these values. The test uses the supplied executable and isolated
data, runtime and session directories. It leaves the memory budget at the
Engine default.

```sh
s1_root="$(mktemp -d "$PWD/build/s1.XXXXXX")"
lockf -n -k "$RESUT_GPU_LOCK" env \
  TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 \
  TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$s1_root" \
  TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$ENGINE_CHECKOUT/build/target/release/resut" \
  TEST_RUNNER_RESUT_STUDIO_TEST_STORE="$ENGINE_MODEL_STORE" \
  xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
    -only-testing:ResutStudioCoreTests/RealEngineTests test
```

After the failed GPU check, CLI `--help`, `artifact --help` and
`artifact export --help` were queried with separate isolated data and runtime
overrides. The first printed the list of commands. Each artifact help form
returned the same parse error. `artifact inspect s1-contract-probe --json`
returned `unavailable` for the stopped endpoint, confirming the CLI recognized
the inspect command.

### Reviewer journey after E3

Build the Debug app using the README command. Start with a Studio profile
with an empty CLI setting. Keep the lock for the entire app journey, including
the explicit daemon stop. From the Studio root:

```sh
ui_root="$(mktemp -d "$PWD/build/s1-ui.XXXXXX")"
printf 'CLI: %s\nStore: %s\nData: %s\nRuntime: %s\n' \
  "$ENGINE_CHECKOUT/build/target/release/resut" "$ENGINE_MODEL_STORE" "$ui_root/d" "$ui_root/r"
lockf -n -k "$RESUT_GPU_LOCK" \
  './build/DerivedData/Build/Products/Debug/Resut Studio.app/Contents/MacOS/Resut Studio'
```

1. Capture the first-run instructions. Open Settings and enter the printed CLI
   path. Under Advanced environment, set `RESUT_MODEL_STORE_ROOT` to Store,
   `RESUT_DATA_ROOT` to Data and `RESUT_RUNTIME_ROOT` to Runtime. Leave
   `RESUT_MEMORY_BUDGET_BYTES` blank. Apply, return to the main window and click
   Start. Capture the connected idle view.
2. Enter the Studio test prompt, “A ripe green pear on a white ceramic plate,
   soft window light, still life photograph.” Select FLUX.2 Klein 4B, set Width
   and Height to 256, and generate. Capture progress and the finished preview.
   Select Z-Image-Turbo, generate the same prompt at 256×256 and verify its preview.
   Save one PNG to a reviewer-selected file under `build/`. Compare its
   `shasum -a 256` output with the matching artifact descriptor from the public
   CLI `job status ID --json`, with the same Engine overrides.
3. Start another generation at 256×256 with a higher advertised step count.
   Click Cancel once running and observe the cancelled outcome. Inspect the
   process tree during generation for Studio, its CLI watcher and the Engine
   daemon.
4. Set width and height to 2048, observe the size warning and submit once.
   Capture the budget refusal. To capture a connection error, stop the Engine
   and apply an incompatible executable or a missing CLI path in Settings.
   Restore the approved CLI configuration. Stop the isolated daemon through
   Studio before quitting the app and releasing the GPU lock.
