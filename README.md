# Resut Studio

A native SwiftUI client for Resut Engine on Apple Silicon. Studio uses the Engine's
public CLI to generate images, watch jobs and save PNGs. The app bundle is
`Resut Studio.app` (`de.brampf.resut.studio`).

## Status

The S1 Debug app builds and its core passes the fixture and mock-CLI suite.
The real-Engine and in-app checks wait for the Engine E3 artifact export
milestone. See the [S1 validation record](docs/validation/S1-first-image.md).

## Build and test

Use Xcode 27 on macOS 27 or later. Run these commands from the Studio repository root.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  -skip-testing:ResutStudioCoreTests/RealEngineTests test
```

The Debug app is at `build/DerivedData/Build/Products/Debug/Resut Studio.app`.
The real-Engine test requires explicit opt-in, an existing local model store and
the shared GPU lock. The [validation record](docs/validation/S1-first-image.md)
has the command and Settings values.

## Documents

- [Requirements](docs/requirements/Resut_Studio_Requirements.md)
- [Milestone plan](PLAN.md)
- [Architecture decisions](docs/adr/)
- [Repository workflow](AGENTS.md)

## License

MIT for original code. See [LICENSE](LICENSE).
