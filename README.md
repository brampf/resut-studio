# Resut Studio

Resut Studio is a native macOS app for generating images locally with Resut Engine.
[Studio 0.5.0](docs/validation/0.5.0-release-notes.md) is available as source only.
Studio shows job progress and provenance and saves verified PNGs.

## Build and test

Use an Apple Silicon Mac with macOS 27 or later and Xcode 27. Open Xcode once
to finish its first-launch setup. Studio needs no developer account or
package downloads. Build the Engine separately. Studio can use verified
models directly from your Hugging Face cache.

Clone the tagged source.

```sh
git clone --branch v0.5.0 https://github.com/brampf/resut-studio.git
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
in a logged-in macOS session. Xcode's test service is unavailable in a terminal
opened with `su`.

## Get and choose the Engine

Clone and build [Resut Engine v0.5.0](https://github.com/brampf/resut-engine/tree/v0.5.0#clone-and-build)
separately. The Engine build requires a Git clone.
Keep `resut` and `resutd` together in the build directory with the resources
for your Engine version.

- **0.3.x through 0.6.x** require `mlx.metallib`.
- **0.7.x** requires `Resut_ResutMetal.bundle`, `Resut_ResutModels.bundle`,
  `Resut_ResutEngine.bundle` and `Resut_ResutContracts.bundle`.

In Studio, click **Choose Engine…** on the first-run screen or **Change…**
in **Settings → Engine → Location**. Pick the `resut` executable, typically
in the Engine checkout’s `build/target/release` directory. Put any custom
model store or cache location in **Settings → Storage**. **Engine → Advanced**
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
in Models. Settings shows the selected version and build, with the exact
identity in its help text.

FLUX.2 Klein 4B and Z-Image-Turbo were exercised with BF16 on the reference
Mac. Available models and their BF16 size limits come from the running Engine.
OS and hardware coverage are listed in the
[qualification matrix](docs/validation/S6-qualification.md#support-matrix).

## Manage models

Open **Manage Models…** or press Command-Shift-M. **Ready** means you can
choose the model in the prompt bar right away. The Engine verifies the exact
revision and reads complete snapshots directly from the shared Hugging Face
cache. No second copy is needed. Studio also uses existing full models in the private Resut store.

Models lists the Engine’s supported models. Each entry gives a prompt
limit, image-use summary and license link for the tested release. Read
the license before using images commercially. When the Engine is running,
**On this Mac** shows the largest Studio preset within its reported memory
budget and image limits for the full model. The estimate can change.
The Engine checks the actual request when you create an image.

- **FLUX.2 klein** was fastest in our tests. Its QHD scenes held together
  across the frame.
- **Z-Image Turbo** took about three times as long at the sizes tested.
  Fine detail can break down near the edges at QHD.
- **FLUX 3 Image Klein** took about ten times as long. Try it for lettering
  and detailed scenes. Describe the whole scene, including where things
  belong. The prompt limit includes formatting.
- **Qwen-Image-2.1 Turbo** requires Engine 0.5.0 or later. In tests it did
  well on lettering (including Chinese), portraits and hands. On the
  reference Mac it took 14 s at 640 × 640, 36–37 s at 1024 × 1024 and
  about 2 min 54 s at 2048 × 2048. Engine 0.5.0 keeps follow-up images
  as fast as the first with the same model and settings.
- **Qwen-Image-2.1** is the slower 40-step model. At the two larger square
  sizes it took 2 min 52 s and 14 min 13 s. Both Qwen models are for
  **research and evaluation only**. If a direction or placement is wrong,
  turn off **Keep the same seed** in **More Options** and create again.
  Hover over **Speed in tests** or use VoiceOver for more sizes.

The [comparison and license sources](docs/validation/S14-model-info.md)
explain the test sizes, limits and conditions. These ratios are rough
comparisons with FLUX.2 klein. Timing varies by Mac and request.

The first check or a change to the files can take several seconds per model.
You can type your prompt, cancel or retry. Studio checks again when you return
to the app. In Models, press Command-R to refresh. Loading a model into
memory or unloading it leaves it **Ready**. If the selected model
disappears during creation, Studio waits until the job ends before changing
the selection and telling you what changed.

- **Not downloaded** means you need the full model, even if you have an older 8-bit or 4-bit copy.
- For **Incomplete**, choose **Download Missing Files…** if offered. The
  plan shows how much remains. If a file conflicts with the required version,
  the Engine cannot replace it. Review **Move to Trash…** and its warning
  about other apps before downloading the model again.
- For **Can’t be read**, check folder access and the Hub cache location in
  **Settings → Storage**, then choose **Refresh**. Restart the Engine if it
  was started with a different folder.

### Getting models

- For **FLUX.2 klein** and **Z-Image Turbo**, choose **Download…** or use
  **Add from Link**, enter a Hugging Face link or `owner/name`, and click
  **Check Link**. Review the license, actual transfer and space needed before
  confirming. The full size in Models can exceed the remaining download.
  **Cancel** keeps completed work for **Resume…**. Closing Models leaves
  the operation running. The Engine publishes verified files to the shared cache.
- For **FLUX 3 Image Klein**, request access and accept the
  [FLUX Kommunity License v1.0 on Hugging Face](https://huggingface.co/black-forest-labs/flux-3-image-klein).
  In Models, choose **Copy Command** and run it in Terminal with the
  [Hugging Face CLI](https://huggingface.co/docs/huggingface_hub/en/guides/cli)
  signed in to your authorized account. It downloads the required revision
  to the shared cache and skips optional variants. Resut finds the model
  automatically when you return. Studio never asks for a token or downloads FLUX 3.
- For **Qwen**, read the agreement for your model. If the terms allow
  your use, choose **Copy Command** in Models and run it in Terminal
  with the Hugging Face CLI. Use the same cache as Studio, then return
  to Studio or press Command-R in Models.

  Turbo requires 18 files (32.45 GB). The command skips preview images.
  [Turbo research license](https://huggingface.co/Qwen/Qwen-Image-2.1-Turbo/blob/fc13ba1986fcb905854dc8de2f52eee395f49b5b/LICENSE)

  ```sh
  hf download Qwen/Qwen-Image-2.1-Turbo --revision fc13ba1986fcb905854dc8de2f52eee395f49b5b --exclude 'assets/*'
  ```

  Base requires 27 files (33.13 GB). The Engine ignores the QR image.
  [Base research license](https://huggingface.co/Qwen/Qwen-Image-2.1/blob/d26bb61231c349cf6b7896fa83353113880e1ba3/LICENSE)

  ```sh
  hf download Qwen/Qwen-Image-2.1 --revision d26bb61231c349cf6b7896fa83353113880e1ba3
  ```

### Storage and removal

**Used by Resut** counts private model files and unfinished downloads.
Models shows shared sizes by supported model. **Settings → Storage**
shows the cache location and the size of the whole shared cache across apps.
**Remove…** deletes a private version. Models lists existing 8-bit and
4-bit versions with their sizes so you can reclaim their space. Engine 0.3
and 0.4 can still create these versions through the CLI. Engine 0.5.0
retired their creation and use. Studio 0.5.0 generates with full models (BF16)
across all supported Engine versions.
The **More** menu also offers removal of private originals, partial downloads or
all Resut files for that model. When a change needs a restart, Studio asks
first, checks the Engine is idle and restarts it afterward. Studio checks
whether the model remains ready after removal.

**Move to Trash…** moves the confirmed cache repository, including its
other revisions. Other apps may need those files. Shared blobs outside that
folder stay in place. Space is freed after emptying the Trash. Shared files
and APFS clones can use less space than the listed sizes. Cache cleanup can
also remove snapshots. Studio announces a replacement selection if a model
disappears. Saved history remains available.

## Generate an image

1. Enter a prompt, select a ready model in **Model**,
   and click **Create** or press Return or Command-Return. Option-Return adds a
   line. Create starts a stopped Engine and checks its available models
   before submitting. You can write a prompt while Studio verifies the models
   for the first time. **Settings → Engine** also offers Start and Stop.
2. Open **Aspect ratio and size** for presets, custom pixels or the swap
   control. Compatible Engine builds offer **QHD** at 2560 × 1440 and
   1440 × 2560. Studio blocks sizes above the model’s advertised pixel
   limit. Its separate memory warning is advisory. At QHD, Z-Image Turbo
   may lose detail towards the right edge in landscape or the bottom
   edge in portrait. Open **More options** to set steps, guidance when
   available, and a fixed seed. After a memory refusal, choosing the
   suggested smaller size creates it again.
3. Watch the stage, elapsed time and completed steps. After two measured
   drawing steps, Studio estimates the time left to draw the image.
   Loading, decoding and saving take additional time. **Cancel** or Command-period requests
   cancellation. Wait for the Engine to confirm that the job stopped.
4. Save the verified PNG with **Save PNG** or Command-S, drag it to Finder
   or another app, or use **Copy Image** or **Share**. **Details** shows the
   settings and reported performance, with memory in the same decimal units
   as Models. **Technical Details** holds exact measurements and Engine information.

Studio remembers the exact model revision you select or recall from history.
When ready models first appear after launch, Studio restores that choice if
it is ready and you have yet to edit the prompt. Otherwise, it selects the
first ready model and keeps your saved choice for the next launch. The
fallback stays selected while it remains ready.

Studio normally starts at 1024 × 1024 when supported. It remembers size,
steps, guidance and seed options for each model revision. Switching models
preserves your prompt. More Options shows the count for models with fixed
steps.

Qwen Turbo uses 8 fixed steps and base uses 40. Both omit guidance. Each side
must be 256–2560 pixels in multiples of 32, with at most 4,194,304 pixels
in total. Wide presets include 1280 × 736 and 1920 × 1088. On first
switching between models with different increments, Studio carries over
your size and tells you if it changes. A previously saved size takes
precedence. For custom sizes, review the suggested correction before
applying it. Qwen allows 8,191 tokens including turn delimiters.
The Engine adds another 14 system tokens and refuses overlong prompts.
Recalling a base Qwen history entry still uses the base model.

For FLUX 3, describe the full scene, placement, lighting and any lettering
in quotes. Longer prompts take more time. The Engine checks the token count
including formatting. If it refuses the prompt, shorten it yourself using
the reported counts. The FLUX 3 limit is 8,192 rendered tokens.
Like FLUX.2 and Z-Image, FLUX 3 accepts sides from 256 to 2560 pixels in
steps of 16, up to 4,194,304 pixels total. Start the Engine to see the
full range of presets, including QHD.
FLUX 3 uses 16 steps, no guidance, BF16 storage and FP32 arithmetic.
Only the last eight hexadecimal seed digits affect the noise.

The sidebar searches up to 200 finished images, grouped by date. Select
one to see its image and restore the prompt and settings. If the Engine
is stopped, click **Open Full Image**. If the Engine has pruned the image,
Studio shows the saved preview when available. Delete a selected entry
or choose **History → Clear History…**. Prompts and small previews stay
in a private file in the app’s Application Support folder. Details keeps
the recorded precision of older images. Recalling an 8-bit or 4-bit entry
restores its settings and seed for the full model and warns that the image can differ.

For images made with the full model, in **Details → Reproduce**, choose **Copy Command** or **Copy Request**.
Review the command before running it with the same Engine build and model
revision. It includes the selected executable, submitted request and
explicit environment overrides. To check a built executable from a terminal:

```sh
(
  printf 'Absolute path to the selected resut executable: '
  IFS= read -r resut_cli
  "$resut_cli" --version --json
)
```

## Offline use and boundaries

Once the Engine and model files are ready, generation works offline.
Studio uses OS frameworks and the selected local CLI under your account.
Choose an executable you trust. Compatibility checks cannot establish the
origin or integrity of that executable. Studio sends no cloud telemetry and
makes no update checks. It never downloads, builds, installs or updates the
Engine. Model transfers require an explicit action in Models and run through
the Engine CLI. Opening the Engine guide or publisher terms needs a browser and network connection.

Studio calls the public CLI with argument arrays. The Engine manages the daemon,
its private store and job records. Studio verifies the PNG before previewing it or exporting a copy. Studio clears its session cache at launch. Saved files stay
where you put them. Studio supports text-to-image generation and PNG export.
Full Engine controls remain available through the CLI.

## Update or remove Studio

Quit Studio, check out a newer tag or unpack its source archive, and rebuild
using the same commands. Open the rebuilt app or replace the old copy.
The bundle identifier `de.brampf.resut.studio` keeps your preferences and
Engine selection across builds. The Engine is updated separately.

After rebuilding the Engine at the same path, return to Studio or click
**Engine → Refresh Engine Status**. To switch paths, use **Settings → Engine → Location**.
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
