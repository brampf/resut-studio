# S4 validation · Source-built Engine

Engine public contract `af6d603`. Xcode 27.3 (27C47), macOS 27.3, arm64.

| Tier | Result |
| --- | --- |
| Public contract | All 36 retained schema and fixture files match Engine `af6d603` byte for byte and match their recorded SHA-256 digests. The contract test checks every labelled fixture. |
| CPU and mock CLI | 31 passed and the opt-in real-Engine test skipped. Coverage includes first run, bounded version checks, refusal to run further commands on an unrelated executable, a path switch that preserves preferences and the staged image, recheck decisions while idle or busy, Start after replacement, the checking state, and separate identities for a different compatible daemon. |
| Xcode | Debug app and full test bundle compiled. The normal runner failed on the sandboxed macro loader. With the in-process loader, the sandbox still denied `com.apple.testmanagerd.control`. Direct XCTest ran the complete bundle. Release built successfully. |
| UI and GPU | The sandbox does not provide in-app verification. The reviewer observed the first candidate in the running app and confirmed the selected CLI and daemon agreed on the compared fields for real Engine `af6d603`. The updated activation and screenshot checks and opt-in two-build journey below remain for independent review. |

## Commands

Use the full test command in the [README](../../README.md#build-and-test).
The following reproduces the sandbox fallback. Keep real-Engine opt-in disabled
for the CPU suite.

```sh
mkdir -p build/tmp
export TMPDIR="$PWD/build/tmp"
unset RESUT_STUDIO_REAL_ENGINE TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE
studio_xcode="$(xcode-select -p)"
studio_sdk_plugins="$studio_xcode/Platforms/MacOSX.platform/Developer/usr/lib/swift/host"
studio_toolchain_plugins="$studio_xcode/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host"
studio_flags="\$(inherited) -Xfrontend -in-process-plugin-server-path -Xfrontend $studio_sdk_plugins/libSwiftInProcPluginServer.dylib -Xfrontend -plugin-path -Xfrontend $studio_sdk_plugins/plugins -Xfrontend -plugin-path -Xfrontend $studio_toolchain_plugins/plugins"

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  "OTHER_SWIFT_FLAGS=$studio_flags" test

xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  "OTHER_SWIFT_FLAGS=$studio_flags" -configuration Release build

(
  cd tests/fixtures/engine/v1
  awk '/^`{3}text$/ { block=1; next } /^`{3}$/ { block=0 } block { print }' SOURCE.md |
    shasum -c
)
```

## Debug screenshot states

Build the app and mock by running the full test command or using
`build-for-testing` with the same scheme, destination and DerivedData directory.
Launch the Debug executable directly from the Studio repository root. This
profile starts with blank in-memory Studio preferences and stages previews inside
its own directory. Use a single app instance for the table below.

```sh
s4_mock="$(mktemp -d "$(pwd -P)/build/s4-mock.XXXXXX")"
mkdir -m 700 "$s4_mock/home" "$s4_mock/profile" "$s4_mock/bin" "$s4_mock/data"
cp -R tests/fixtures/engine/v1/fixtures "$s4_mock/data/fixtures"
products="$(pwd -P)/build/DerivedData/Build/Products/Debug"
cp "$products/ResutStudioMockCLI" "$s4_mock/bin/resut"
cp "$products/ResutStudioMockCLI" "$s4_mock/bin/resutd"
touch "$s4_mock/bin/mlx.metallib"
printf '%s' default > "$s4_mock/data/scenario"
printf 'Mock root: %s\n' "$s4_mock"
CFFIXED_USER_HOME="$s4_mock/home" RESUT_STUDIO_REVIEW_PROFILE="$s4_mock/profile" \
  "$products/Resut Studio.app/Contents/MacOS/Resut Studio"
```

Use a second terminal for fixture changes. Set `s4_mock` to the printed root.
Return to Studio after each change and click **Refresh** where indicated.
Crop or mask local paths in screenshots of Settings or file dialogs.

| State | Action |
| --- | --- |
| First run | At the default size, capture the two build and selection steps and check that both action labels fit. Open Settings with Command-comma, set `RESUT_DATA_ROOT` to the mock root’s `data` folder, and Apply. Close Settings. |
| Selected | Use the main window’s **Choose resut…** button and pick `bin/resut` from the mock root. Capture the build details in the main window and Settings. |
| Missing file | Move `bin/resut` to `bin/resut.saved`, return to Studio and refresh. Move the file back and refresh to recover. |
| Wrong executable | Pick `bin/resutd` and capture the message. For an unrelated program response, write `wrong` to `data/scenario`, select `bin/resut` again, and capture the message. |
| Incompatible | Write `version` to `data/scenario` and refresh. Capture the found version and the Engine 0.1.x guidance. Write `default` and refresh before the next row. |
| Rebuilt on activation | With the main window key, activate Finder. From the second terminal, set `rebuilt`, copy the mock to `bin/resut.new` and move it over `bin/resut`. Return to Studio without clicking **Refresh**. Capture the changed commit and dirty marker. Repeat with Settings as the key Studio window, setting `default` and replacing the file again. The original commit and clean state should reappear in Settings. |
| Start after a rebuild | Keep the daemon stopped. From the second terminal, schedule the same replacement and `rebuilt` scenario after a brief delay. Return to Studio before the replacement so it happens while Studio is active. Click **Start** after the replacement. The build details should update and the daemon should become ready. Repeat with `version` to check the error appears and the daemon stays stopped. Restore `default` and refresh. |
| Checking | With a usable selection, set `hang-version` and click **Refresh**. During the check, the status reads **Checking…** and the replacement chooser stays hidden. It appears once the timeout reports the selection problem. Restore `default` and refresh. |
| Different daemon | With the selection valid, start the mock from Studio. Write `other-daemon` to `data/scenario` and refresh. Capture the running build with its state and the selected build on a separate line. To verify the stop confirmation, create `data/queued`, click **Stop**, and dismiss the dialog once before confirming. Remove `data/queued` before starting again. Start selects the current build and clears the notice. |

Use `printf '%s' "$scenario" > "$s4_mock/data/scenario"` to set each scenario.
For the remaining failure messages, use `invalid-version`, `large-version`
or `hang-version` with Refresh, or temporarily move either sibling file.
Check keyboard focus and the order in which VoiceOver reads the guidance,
file chooser, build details, status and lifecycle actions.

## Opt-in review with two real source builds

Run only after GPU use is authorized and while holding the existing shared
`$RESUT_GPU_LOCK`. Build two compatible Engine checkouts with different commits
or variants, using the [Engine README](https://github.com/brampf/resut-engine).
Keep both complete build directories and use an existing verified model store.
Use a private review profile and new, owned data and runtime directories while
sharing the same model store across the two runs. Keep the runtime path short.
For example, launch from the Studio root and keep the following command
running until the review daemon is stopped and Studio quits. Use the same
isolated home again for the rebuild check.

```sh
s4_real="$(mktemp -d "$(pwd -P)/build/s4-real.XXXXXX")"
mkdir -m 700 "$s4_real/home" "$s4_real/d" "$s4_real/r"
: "${RESUT_GPU_LOCK:?set to the existing shared GPU lock file}"
test -f "$RESUT_GPU_LOCK" && lockf -k "$RESUT_GPU_LOCK" env \
  -u RESUT_STUDIO_REVIEW_PROFILE CFFIXED_USER_HOME="$s4_real/home" \
  './build/DerivedData/Build/Products/Debug/Resut Studio.app/Contents/MacOS/Resut Studio'
```

1. With the lock held, open the rebuilt Studio app in the review profile.
   Set `RESUT_MODEL_STORE_ROOT` to the verified store. Set `RESUT_DATA_ROOT`
   and `RESUT_RUNTIME_ROOT` to the new `d` and `r` directories in Settings.
   Select the first build through the first-run chooser and click
   **Start**. Generate a 256×256 pear with an available model. Record the first
   daemon identity, job ID, artifact ID and PNG checksum. Save the PNG outside
   Studio’s session cache.
2. While the first daemon is still running, choose the second `resut` in
   Settings and Apply. Check the second selection’s identity, the first daemon’s
   status and the different-build notice. Check that the first preview and
   overrides are still present. Explicitly stop the first daemon, then start
   the second. Generate again with the same model and verify its PNG.
3. With the second build, use the public `model list --json`, `job status ID --json`
   and `artifact export ID --directory DIR --json` commands with the same overrides.
   Confirm the same model remains available, the first job and artifact can
   still be read, and the exported first image matches the saved checksum.
   Record the second identity and both binary checksums before and after the
   path switch. Stop the review daemon from Studio before releasing the lock.
4. Rebuild Studio and open it again with the same persistent review preferences.
   Confirm the selected Engine and overrides persist and the saved PNG checksum
   is unchanged. Check that rebuilding Studio leaves both Engine binaries intact.

See [ADR 0006](../adr/0006-source-engine-builds.md) for the comparison rules and
the proposed public Engine identifiers.
