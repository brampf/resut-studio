# Install Resut Studio

[Documentation](README.md) · [Use Studio](guide.md) · [Models](models.md)

## Build and test

Use an Apple Silicon Mac with macOS 27 or later and Xcode 27. Open Xcode once
to finish its first-launch setup. Studio needs no developer account or
package downloads. Build the Engine separately. Studio can use verified
models directly from your Hugging Face cache.

```sh
git clone https://github.com/brampf/resut-studio.git
cd resut-studio
```

You can also unpack GitHub’s **Source code** archive for a release. In either
case, run the commands below from the source directory.
Xcode signs the local app ad hoc.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  test
```

Open `build/DerivedData/Build/Products/Debug/Resut Studio.app` from Finder,
or run `open 'build/DerivedData/Build/Products/Debug/Resut Studio.app'`.
Use `-configuration Release` in the build command for an optimized app under
`Build/Products/Release` in the same DerivedData directory. **About Resut
Studio** shows the version.

The test command runs the contract, core and mock CLI suite on CPU by default.
Run it, and the separate [UI test command](validation/S6-qualification.md#reviewer-checks),
in a logged-in macOS session. Xcode's test service is unavailable in a terminal
opened with `su`.

## Get and choose the Engine

Build [Resut Engine](https://github.com/brampf/resut-engine) separately. Its
[installation guide](https://github.com/brampf/resut-engine/blob/main/docs/install.md)
takes a few commands. Keep `resut` and `resutd` together with the resources
for your Engine version.

- **0.3.x through 0.6.x** require `mlx.metallib`.
- **0.7.x** requires `Resut_ResutMetal.bundle`, `Resut_ResutModels.bundle`,
  `Resut_ResutEngine.bundle` and `Resut_ResutContracts.bundle`.

In Studio, click **Choose Engine…** on the first-run screen or **Change…**
in **Settings → Engine**. Pick the `resut` executable, for example
`build/engine-0.7.0/resut` in the Engine’s source directory. Put any custom
model store or cache location in **Settings → Folders**. **Settings → Advanced**
holds overrides for the data folder, runtime folder and memory limit.

Studio supports Engine `>=0.3.0, <0.8.0` with CLI and discovery revision 1.
The Engine's catalog determines which models Studio offers.

| Engine | Models |
| --- | --- |
| 0.3.x | FLUX.2 klein, Z-Image Turbo and FLUX 3 Image Klein |
| 0.4.x | The 0.3.x catalog plus Qwen-Image-2.1 (base) |
| 0.5.x | The 0.4.x catalog plus Qwen-Image-2.1 Turbo, the recommended Qwen model |
| 0.6.x | The 0.5.x catalog. Z-Image Turbo’s default nine-step schedule reports eight drawing evaluations |
| 0.7.x | The 0.6.x catalog and schedule on the native Swift Engine |

Direct cache management requires Engine `bb9fe9f` or later. Earlier 0.3.0
builds can generate with existing full models and show an update message
in the panel. Settings shows the selected version. Hover over the Engine
row for the build and over a folder for its full path.

FLUX.2 Klein 4B and Z-Image-Turbo were exercised with BF16 on the reference
Mac. Available models and their BF16 size limits come from the running Engine.
OS and hardware coverage are listed in the
[qualification matrix](validation/S6-qualification.md#support-matrix).

## Update or remove Studio

Quit Studio, check out a newer tag or unpack its source archive, and rebuild
using the same commands. Open the rebuilt app or replace the old copy.
The bundle identifier `de.brampf.resut.studio` keeps your preferences and
Engine selection across builds. The Engine is updated separately.

After rebuilding the Engine at the same path, return to Studio or click
**Engine → Refresh Engine Status**. To switch paths, use **Settings → Engine**.
If a different compatible daemon is already running, Studio displays both
builds. Use **Stop** and then **Start** to switch the daemon. Studio asks for
confirmation when work is queued or running. Quitting Studio leaves the daemon
running.

To remove Studio, quit and remove its app copy and unwanted build output. To
remove its preferences, run `defaults delete de.brampf.resut.studio`. Move the
`de.brampf.resut.studio` folder in your user Library’s Application Support
folder to the Trash to remove its prompt history and session cache. This leaves saved PNGs in
place. Follow the [Engine README](https://github.com/brampf/resut-engine)
to remove the Engine and, if desired, its data.
