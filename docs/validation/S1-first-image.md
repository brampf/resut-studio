# S1 validation · First image through the real Engine

**Status: done (approved and merged 2026-12-14).** Implementation candidate `8ab2a00` passed the CPU suite and
the Settings accessibility check on Apple Silicon. Candidate `b4fff2f` fixed
the first-run launch and candidate `571d555` passed the real-Engine core check.
Claude owns the remaining in-app journey and screenshots. The earlier Engine build
at `20fcaff` rejected the export command
during parsing. E3 implemented that command, and Studio completed the journey
against `66a060d` through the public CLI.

## Commands and results

- **Build and launch.** The current Debug candidate built after the Settings
  fix. Debug and Release previously built for the framework fix with Xcode 27.2
  (27B52) on macOS 27.2.1 (26B131), native arm64. The Debug app is at
  `build/DerivedData/Build/Products/Debug/Resut Studio.app`. See the install-name
  and launch check below.
- **Settings accessibility.** The Debug app opened Settings from first run.
  All four environment overrides appeared as enabled, editable AX text fields.
  Each accepted typed input, and Apply became enabled. The check used an empty
  isolated profile and left Apply unpressed.
- **CPU unit and contract tier.** The [README test command](../../README.md#build-and-test)
  ran 17 tests with zero failures and explicitly excluded `RealEngineTests`.
  All 36 file hashes matched. All 96 fixture cases matched their labels
  (54 accepted, 42 rejected), including the two new artifact-export examples.
  The mock CLI exercised discovery, lifecycle, progress, reconnect, cancellation,
  refusal, error handling, and safe PNG export and save.
- **Real-Engine GPU core tier.** The opt-in XCTest passed under the shared lock
  in 37.443 seconds. Studio checked CLI SemVer and both interface revisions,
  observed the isolated daemon stopped, started it and discovered the BF16
  models. Each 256×256 generation emitted queued, running, progress and terminal
  JSONL events. The CLI exported each PNG into Studio's existing private session
  directory. Studio verified the returned artifact metadata, byte count and
  SHA-256, then verified the saved copy against the staged file.
- **Admission and lifecycle.** A 2048×2048 FLUX request at the default budget
  returned `resource_refused` before queueing. Studio cancelled a subsequent FLUX
  job after its running event and received a terminal `cancelled` result. The
  final explicit stop and status both reported `stopped`.
- **Review limits.** The GPU check used the Standard release build, existing
  BF16 store, and isolated data and runtime roots. The packaging fix was checked
  with CPU tests and a first-run launch. The in-app generation, save, cancellation,
  refusal and process tree, along with screenshots, remain with the reviewer.

| Model | JSONL events | Admissible square side | PNG bytes | PNG SHA-256 |
|---|---:|---:|---:|---|
| FLUX.2 Klein 4B | 12 | 1888 | 140480 | `4f34c7a0816dd714aea6f7f5b0a503cba3e329ba56510cc0312cf0108e55f670` |
| Z-Image-Turbo | 17 | 1680 | 137531 | `5ea34ef6738be2f917350ba553927c92f67d5d5c47e3d75a07965a1284e43da1` |

Both executables reported Engine 0.1.0, commit
`66a060d9fea7a21790c86808e2080bae9d39f001`, clean, Standard, release,
`aarch64-apple-darwin`, feature `telemetry`, and Rust 1.99.1
(`58cf8f9c3 2026-10-13`). The lockfile SHA-256 was
`b7bd38a10ea166cf5ad1442c8deb7c654c4d82d7352ecfe6a48bab701445129d`.

| Executable | SHA-256 |
|---|---|
| `resut` | `412faaa002054f4e1e50b00a238a7a99c61a1ec40f0afdaee24db106ab84128a` |
| `resutd` | `b61d854e9ce5cdb11f4a5a561ecded50dfd990ec0f6f47b2aed76eaa125cb8bb` |

### Framework install name and first-run launch

The review of `8f09f28` found that dyld aborted because the Debug app's dylib
referenced the embedded framework under `/Library/Frameworks`. The
`ResutStudioCore` target now sets `DYLIB_INSTALL_NAME_BASE = @rpath` in both
configurations. The built framework ID and the app's dependency matched the
relative install name in Debug and Release. The test target can load the
framework from the build products directory, so run this check after rebuilding
both configurations whenever framework packaging changes.

```sh
(
  set -eu
  products=build/DerivedData/Build/Products
  framework=ResutStudioCore.framework/Versions/A/ResutStudioCore
  expected="@rpath/$framework"
  for configuration in Debug Release; do
    app="$products/$configuration/Resut Studio.app"
    otool -D "$app/Contents/Frameworks/$framework" | grep -Fx "$expected"
    binary='Resut Studio'
    if [ "$configuration" = Debug ]; then binary='Resut Studio.debug.dylib'; fi
    otool -L "$app/Contents/MacOS/$binary" |
      awk -v expected="$expected" '$1 == expected { print $1; found = 1 } END { exit !found }'
  done
)
```

The launch check ran the Debug executable with an isolated home under `build/`
and an empty Studio preference override. Read-only WindowServer metadata showed
an on-screen window belonging to that process at three and seven seconds, and
the isolated session directory existed and remained empty. The probe then
terminated and reaped only the process it started. The check used no Engine
launch, GPU work, screenshots or GUI automation.

### Settings override disclosure

The review of `b4fff2f` found that the grouped Settings form's disclosure
stayed collapsed. A diagnostic build showed that AXPress returned success
without calling the disclosure's expansion binding. Starting the same form
with the state already expanded exposed all four override fields, so the
window could host the content. The failure was at the disclosure interaction.
Studio now presents the overrides in a permanent section of the native Form.

The check used the built Debug app and an empty profile under `build/`. It
opened Settings with AXPress on Open Settings and focused each override by its
accessibility label. It sent typed input to the launched Studio process and
read it back through AX. The four fields were `RESUT_MODEL_STORE_ROOT`,
`RESUT_DATA_ROOT`, `RESUT_RUNTIME_ROOT`, and `RESUT_MEMORY_BUDGET_BYTES`.
Apply enabled, and the check quit without applying the draft or starting the
Engine. The first-run panel now fills the available vertical space, which keeps
the connection status at the top. AX geometry confirmed the new placement.

### Reproduce the core check

Set `ENGINE_CHECKOUT` to the read-only Engine worktree at `66a060d` with
the release CLI and sibling daemon in `build/target/release/`. Run from the
Studio root and set `ENGINE_MODEL_STORE` to the verified BF16 directory
(`build/g6a-model-store` relative to the Engine checkout that holds the store).
Set `RESUT_GPU_LOCK` to the existing shared GPU lock. Use physical absolute
paths for these values. The test uses the supplied executable and isolated
data, runtime and session directories. It leaves the memory budget at the
Engine default.

```sh
s1_root="$(mktemp -d "$(pwd -P)/build/s1-e3.XXXXXX")"
lockf -n -k "$RESUT_GPU_LOCK" env \
  TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 \
  TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$s1_root" \
  TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$ENGINE_CHECKOUT/build/target/release/resut" \
  TEST_RUNNER_RESUT_STUDIO_TEST_STORE="$ENGINE_MODEL_STORE" \
  xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
    -only-testing:ResutStudioCoreTests/RealEngineTests test
```

### Reviewer journey with Engine E3

Use the Debug app and the same Engine `66a060d` release build and BF16 store
as the core check. Start with an empty CLI setting. Keep the lock for the
entire app journey, including the explicit daemon stop. Run these commands
from the Studio root.

```sh
ui_root="$(mktemp -d "$(pwd -P)/build/s1-ui.XXXXXX")"
printf 'CLI: %s\nStore: %s\nData: %s\nRuntime: %s\n' \
  "$(cd "$ENGINE_CHECKOUT" && pwd -P)/build/target/release/resut" "$ENGINE_MODEL_STORE" "$ui_root/d" "$ui_root/r"
lockf -n -k "$RESUT_GPU_LOCK" \
  './build/DerivedData/Build/Products/Debug/Resut Studio.app/Contents/MacOS/Resut Studio'
```

1. Capture the first-run instructions. Open Settings and enter the printed CLI
   path. In the visible Advanced environment section, set `RESUT_MODEL_STORE_ROOT` to Store,
   `RESUT_DATA_ROOT` to Data and `RESUT_RUNTIME_ROOT` to Runtime. Leave
   `RESUT_MEMORY_BUDGET_BYTES` blank. Apply, return to the main window and click
   Start. Capture the connected idle view.
2. Enter the Studio test prompt, “A ripe green pear on a white ceramic plate,
   soft window light, still life photograph.” Select FLUX.2 Klein 4B, set Width
   and Height to 256, and generate. Capture progress and the finished preview.
   Select Z-Image-Turbo, generate the same prompt at 256×256 and verify its preview.
   Save one PNG to a reviewer-selected file under `build/`. Compare its
   `shasum -a 256` output with the matching artifact descriptor from
   `job status ID --json`. Use `job list --json` to identify the job and pass
   the same Engine overrides to both CLI calls.
3. Start another generation at 256×256 with a higher advertised step count.
   Click Cancel once running and observe the cancelled outcome. Inspect the
   process tree during generation for Studio, its CLI watcher and the Engine
   daemon.
4. Set width and height to 2048, observe the size warning and submit once.
   Capture the budget refusal. To capture a connection error, stop the Engine
   and apply an incompatible executable or a missing CLI path in Settings.
   Restore the approved CLI configuration. Stop the isolated daemon through
   Studio before quitting the app and releasing the GPU lock.

## Reviewer journey result

Claude drove the Debug app at candidate `8ab2a00` on the reference Mac under the
GPU lock with the Engine `66a060d` release CLI, the BF16 store and isolated data
and runtime roots. Every step of the journey above passed except the saved-file
hash comparison (see PLAN.md review limits). The exported FLUX PNG matched the
Engine's SHA-256 `fe22f6a4795c5be293068054674ad615b5fd530176ffc727907cea3a59028b21`
and size 144784 bytes. A missing CLI path showed "The configured Resut Engine CLI
is missing or is not executable." in Settings and was not saved (screenshot not
committed because it shows local paths).

| State | Screenshot |
|---|---|
| First-run instructions | ![First run](S1/01-first-run.jpg) |
| Connected idle view | ![Connected](S1/02-connected-idle.jpg) |
| Run in progress (step progress) | ![Progress](S1/03-in-progress.jpg) |
| Finished FLUX.2 Klein 4B preview | ![FLUX](S1/04-flux-finished.jpg) |
| Finished Z-Image-Turbo preview | ![Z-Image](S1/05-zimage-finished.jpg) |
| Cancelled run | ![Cancelled](S1/06-cancelled.jpg) |
| 2048² size warning and refusal | ![Refusal](S1/07-refusal.jpg) |
