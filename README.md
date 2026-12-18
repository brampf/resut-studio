# Resut Studio

A native SwiftUI client for Resut Engine on Apple Silicon. Studio uses the Engine's
public CLI to generate images, watch jobs and save PNGs. The app bundle is
`Resut Studio.app` (`de.brampf.resut.studio`).

## Build and test

Use Xcode 27 on Apple Silicon with macOS 27 or later. For a release, clone
Studio and check out the tag named in the release notes, or unpack the
source archive for that tag. Run these commands from the Studio repository root.
Xcode signs the local app without a developer account.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  test
```

The Debug app is at `build/DerivedData/Build/Products/Debug/Resut Studio.app`.
Open it from Finder. For a Release configuration, use `-configuration Release`
and open the app under `Build/Products/Release` in the same DerivedData directory.
Choose About Resut Studio from the app menu to see the Studio version.

To update, quit Studio, check out a newer tag or unpack its archive, and rebuild.
Open the rebuilt app or replace your previous app copy. Preferences and the
selected Engine path stay with the same app identifier. The Engine is updated separately.

## Get and choose the Engine

Build the Engine from source on this Mac using the
[official Engine README](https://github.com/brampf/resut-engine). From Studio’s
first-run screen, click **Choose resut…**, or use **Settings → Resut Engine**.
Choose the `resut` executable in `build/target/release` inside the Engine
checkout unless you built to a different target directory. Keep `resut`,
`resutd` and `mlx.metallib` together. Use the Engine README to prepare models.

Studio shows the selected build’s version, variant and short commit. It marks
dirty builds and supports Engine `>=0.1.0, <0.2.0` with CLI and discovery
revision 1. If a file moved, choose its new location. If a file is unusable,
choose `resut` from a complete, supported build. Studio gives the reason and
next step. Generation works offline with a prepared local model store.

To switch builds, select the other build’s `resut` in Settings and click
**Apply**. After rebuilding at the same path, return to Studio or click
**Refresh**. Studio also checks the build before submitting a job. Switching
keeps your preferences, current preview, saved outputs and model store.
If another build is running, Studio shows its identity. Compatible running
builds can still generate. To switch the running build, click **Stop** and
then **Start**. Studio asks for confirmation if the Engine has queued or
active jobs. Quitting Studio leaves the Engine running.

## Generate an image

Choose a compatible `resut` executable in Settings, then select Start in the
main window. The available models and generation controls come from the Engine.
Select a model, enter a prompt and press Command-Return. Command-period cancels
a running Studio job once the Engine acknowledges it. Command-S opens Save PNG
for the most recent successful image.

Metrics shows the Engine's result measurements and their availability.
Provenance shows the last successful image's effective settings, build and
digest. Copy request JSON or Copy CLI invocation to reproduce it with the same
Engine build and model conversion. The invocation includes the configured CLI
path and explicit advanced environment values.

## Remove Studio

Quit Studio and remove the app copy and any Studio build output you no longer
need. To also remove preferences, run `defaults delete de.brampf.resut.studio`.
Remove Studio’s session cache by moving the `de.brampf.resut.studio` folder
in your user Library’s Application Support folder to the Trash. Saved PNGs
remain in the locations you chose. For Engine removal, follow the
[Engine README](https://github.com/brampf/resut-engine).

## Documents

- [Requirements](docs/requirements/Resut_Studio_Requirements.md)
- [Milestone plan](PLAN.md)
- [Architecture decisions](docs/adr/)
- [Source Engine validation and opt-in review procedures](docs/validation/S4-source-engine.md)
- [Repository workflow](AGENTS.md)

## License

MIT for original code. See [LICENSE](LICENSE).
