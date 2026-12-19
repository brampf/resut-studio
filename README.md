# Resut Studio

Resut Studio is a native macOS app for generating images locally with Resut Engine.
Studio shows job progress and provenance and saves verified PNGs.

## Build and test

Use an Apple Silicon Mac with macOS 27 or later and Xcode 27. Open Xcode once
to finish its first-launch setup. Studio needs no developer account or
package downloads. Build the Engine separately, then use Models in Studio to
set up a model.

Clone the tagged source:

```sh
git clone --branch v0.1.0 https://github.com/brampf/resut-studio.git
cd resut-studio
```

You can also unpack GitHub’s **Source code** archive for the same tag. In either
case, run the commands below from the directory containing this README.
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
Run it, and the separate [UI test command](docs/validation/S6-qualification.md#reviewer-checks),
in a logged-in macOS session. Xcode's test service is unavailable in a terminal opened with `su`. Hosted CI uses the core scheme and runs while the repository is public.

## Get and choose the Engine

Build Resut Engine with the
[official Engine instructions](https://github.com/brampf/resut-engine).
Leave `resut`, `resutd` and `mlx.metallib` together in the build directory.
In Studio, click **Choose resut…** on the first-run screen or in **Settings**
and pick the `resut` executable, typically in the Engine checkout’s
`build/target/release` directory. Click **Apply** if you used Settings.
For a custom model store, set its absolute path in **Settings → Advanced
environment → RESUT_MODEL_STORE_ROOT**.

Studio accepts Engine `>=0.1.0, <0.2.0` with CLI and discovery revision 1.
It shows the selected build’s version, variant and commit and marks dirty
builds. If a build is missing, moved or incompatible, follow the message in
Studio and choose a complete, supported build. Until 1.0, breaking public
changes bump the minor version and document migration, and compatible fixes
bump the patch version.

FLUX.2 Klein 4B and Z-Image-Turbo were exercised with BF16 on the reference
Mac, and FLUX.2 Klein 4B also in 8-bit and 4-bit. Available models, precision and sizes come from the running Engine.
Optimized precision, OS and hardware coverage are listed in the
[qualification matrix](docs/validation/S6-qualification.md#support-matrix).

## Manage models

Open **Models** beside the model picker or press Command-Shift-M. Studio supports
the pinned FLUX.2 Klein 4B and Z-Image-Turbo bundles. Paste a Hugging Face link or
enter an `owner/name`, choose one or more precisions, and click **Check Link**.
The check shows the license, local cache reuse, transfer and free space. On an
installed model, **Add Precision…** preselects the missing precisions.
Choose **Install** to use local files, including verified files left staged
by an earlier download, or **Download and Install** to transfer the displayed
amount. If local files disappear before installation, check the link again.
Cancel a transfer to keep staged files for **Resume Download and Install**.
Closing Models leaves the operation running.

The Engine can download while it runs. If publication or removal needs a
stopped daemon, Studio asks before stopping the idle Engine and restarts it
afterward. The **Manage** menu removes a precision, originals, partial downloads
or the entire bundle after confirmation. A later conversion may need the
originals again.

Models also shows other repositories in the Hugging Face cache. Use
**Settings → Hugging Face cache** to share a custom cache folder with the Engine,
especially when launching Studio from Finder. A cache removal moves the selected
repository to the Trash and leaves shared blobs in place. Space is reclaimed
after emptying the Trash. APFS clones and shared blobs can make disk use
smaller than the reported logical sizes.

## Generate an image

1. Click **Start** to start the selected Engine. Select an available model and
   installed **Precision**, enter a prompt, and click **Generate** or press Command-Return.
2. Choose an **Aspect ratio** and **Size** from separate pickers, type a custom
   width and height, or swap the two dimensions. Changing the ratio keeps the
   size step when available. Studio marks sizes the Engine is likely to refuse
   at its current budget for the selected precision.
3. Watch progress or cancel with **Cancel** or Command-period once the Engine
   acknowledges the job. If the Engine refuses a size at its current memory
   budget, try a smaller image.
4. Drag the preview to Finder, the desktop or an app that accepts promised
   files. Click **Save PNG…** or press Command-S to choose a destination.
   Both actions export the verified PNG using a suggested name based on the
   submitted prompt and the output digest.
   **Metrics** shows reported measurements, including estimates and missing
   telemetry. **Provenance** shows effective settings and the output digest.

Open **Prompt History** beside the prompt to search up to 200 recent entries.
Studio records prompts and submitted settings when the Engine acknowledges a
job. Select an entry to fill the form, use the trash button to delete one, or
choose **Clear History…** to remove all entries. History stays in the app’s
Application Support folder in a private JSON file and survives relaunch.

To reproduce the output, click **Copy CLI invocation** in **Provenance**,
review the copied command, and paste it into a terminal while the same
Engine build is running with the same model conversion. The command includes
the selected executable, submitted request and explicit environment overrides.
For a read-only check of your chosen executable, enter its path when prompted:

```sh
(
  printf 'Absolute path to the selected resut executable: '
  IFS= read -r resut_cli
  "$resut_cli" --version --json
)
```

## Offline use and boundaries

Once the Engine and the local model store are ready, generation works offline.
Studio uses OS frameworks and the selected local CLI under your account.
Choose an executable you trust. Compatibility checks cannot establish the
origin or integrity of that executable. Studio sends no cloud telemetry and
makes no update checks. It never downloads, builds, installs or updates the
Engine. Model transfers require an explicit action in Models and run through
the Engine CLI. Opening the Engine README needs a browser and network connection.

Studio calls the public CLI with argument arrays. The Engine owns the daemon,
models and job records. Studio verifies the staged PNG before previewing it
or exporting a copy. Studio clears its session cache at launch. Saved files stay
where you put them. Studio supports text-to-image generation and PNG export.
Full Engine controls remain available through the CLI.

## Update or remove Studio

Quit Studio, check out a newer tag or unpack its source archive, and rebuild
using the same commands. Open the rebuilt app or replace the old copy.
The bundle identifier `de.brampf.resut.studio` keeps your preferences and
Engine selection across builds. The Engine is updated separately.

After rebuilding the Engine at the same path, return to Studio or click
**Refresh**. To switch paths, choose the new `resut` in Settings and **Apply**.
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

## License and development

Original code is [MIT licensed](LICENSE). See the [third-party notices and
dependency inventory](THIRD_PARTY_NOTICES.md), [requirements](docs/requirements/Resut_Studio_Requirements.md),
[milestone plan](PLAN.md) and [architecture decisions](docs/adr/).
