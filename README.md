# Resut Studio

A native SwiftUI client for Resut Engine on Apple Silicon. Studio uses the Engine's
public CLI to generate images, watch jobs and save PNGs. The app bundle is
`Resut Studio.app` (`de.brampf.resut.studio`).

## Status

S1 is complete. S2 adds live job status, metrics, output provenance and
restart recovery. Build and test the Debug app below. The
[S2 validation record](docs/validation/S2-generation-client.md) has the
real-Engine core results and the in-app review procedure.

## Build and test

Use Xcode 27 on macOS 27 or later. Run these commands from the Studio repository root.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  test
```

The Debug app is at `build/DerivedData/Build/Products/Debug/Resut Studio.app`.
The real-Engine test requires explicit opt-in, an existing local model store and
the shared GPU lock. The [S2 validation record](docs/validation/S2-generation-client.md)
has the opt-in command and Settings values.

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

## Getting Studio and the Engine

Studio is released as source code too. Build it with the commands above.

The Engine is released as source code. Build it by following the Engine
repository's README, then select the built `resut` executable in Settings.
Studio does not download, install or update the Engine. The release
verification code from S3 is unused and S4 removes it.

## Documents

- [Requirements](docs/requirements/Resut_Studio_Requirements.md)
- [Milestone plan](PLAN.md)
- [Architecture decisions](docs/adr/)
- [Repository workflow](AGENTS.md)

## License

MIT for original code. See [LICENSE](LICENSE).
