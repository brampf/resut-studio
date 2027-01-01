# Changelog

## 0.7.1 (January 2027)

[Release notes](docs/validation/0.7.1-release-notes.md) · Source only.

Points marked ¹ need Engine 0.7.1.

**Create and compare**

- The image in progress is now in the history, with its steps. Look at other images or write your next prompt meanwhile,
  and click it to return. **Cancel** is no longer shown beside other images.
- Images from the history open at their full size at once. Before, a small preview flashed up first.
- Your image size and a kept seed stay when you switch models. Studio changes the size only if the new model can't
  make it, and tells you.
- **Use These Settings** starts a new image with the same prompt, settings and seed.

**Prompt length** ¹

- The prompt field counts tokens while you type and shows how many the model allows. It warns you when a description
  is too long. A note appears when a model read only the beginning. The writing tip for FLUX 3 is gone.

**Engine and models**

- The panel shows how large each model is. It warns you if your Mac may not have enough memory for every image size,
  also before a download ¹. The size menu marks the sizes in question.
- All models have the same neutral icon. Your latest image with a model is only on that model's page, and labeled as such.
- Models show how fast they are compared with each other. Times from our test Mac are gone, because yours will differ.
- The model check shows a spinner instead of a bar that jumped back and forth, and one **Cancel** button.
- If the Engine is missing, **Choose Engine…** takes you straight to the right setting.
- The question before stopping the Engine now says that your own image will be cancelled.

**Details and versions**

- **Technical Details** are sorted into time, memory, calculation and origin, with one line per fact.
  **Copy All Details** copies every measured value. Copy buttons now show that they worked.
- For Z-Image, they say how many of its steps were calculated.
- The details sit below the toolbar, and its buttons no longer float over them.
- The Engine panel shows which Engine is running. **Settings → Build Details** has its version, build and checksums.
- The About window names the Git commit that Studio was built from.

## 0.7.0 (January 2027)

[Release notes](docs/validation/0.7.0-release-notes.md) · Source only.

- Explain that file names contain the first words of a prompt, and that the Engine deletes its copies after a while.
- Shorten the plan, design, decisions and session log to what applies today, and describe [testing](docs/testing.md)
  on one page. Older records and prototypes stay in the Git history.
- The README shows what Studio looks like and how to get started. The manual
  moved to [its own pages](docs/README.md).
- The toolbar eye shows Engine status and download progress. Open it to
  start or stop the Engine, choose a model, check its terms or manage files.
  Shift-Command-M opens the same panel.
- Each model shows its latest preview. With Engine 0.7 or later, you can
  compare measured image times. Qwen’s terms stay beside the prompt.
- Settings now fits on one page with the Engine, folders, history and
  advanced options.

- Supports the native Swift Engine 0.7.x. Studio checks for its four resource
  bundles and names any missing bundle when you choose the Engine.

- Accepts Engine 0.6.x with CLI and discovery revision 1. Z-Image Turbo’s
  default schedule still has nine steps, with progress and timing reported
  for eight drawing evaluations by Engine 0.6.

## 0.5.0 (2026-12-29)

[Release notes](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/docs/validation/0.5.0-release-notes.md) · Source only.

- Supports Engine 0.5.0 and adds Qwen-Image-2.1 Turbo, the recommended
  Qwen model. Turbo uses eight fixed steps. Both Qwen models are for
  research and evaluation only.
- Studio remembers the exact model revision chosen in the picker or
  recalled from history.
- Studio generates with full models (BF16). Models lists older private
  8-bit and 4-bit files for removal. History retains their recorded
  precision and warns that recalling their settings in BF16 can give
  a different image.
- Image details hide the load-phase memory row when its measured value
  is zero. Technical Details retains the measurement.

## 0.4.0 (2026-12-29)

[Release notes](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/docs/validation/S15-release-notes.md) · Source only.
Build Studio and the Engine separately.

- Qwen-Image-2.1 requires Engine 0.4.0. Studio still works with the
  three models in Engine 0.3.x. CLI and discovery stay at revision 1.
- Qwen is for research and evaluation only. The prompt bar and Models
  link to its terms. Models shows three reference times. Hover over the
  timings or use VoiceOver for all eight measurements. Copy Command
  gives you the Hugging Face command for the complete pinned revision.
- Size controls, saved settings and history follow the selected model’s
  pixel increments. Studio explains size adjustments and checks the
  current limits again before submitting.
- Notices wrap inside the main window without changing its size.
  VoiceOver identifies the model picker and each model’s actions menu by name.
- Long jobs show completed steps and an estimate during drawing.
  Studio identifies model switches and PNG output. Cancellation stays
  visible while the Engine responds.

## 0.3.0 (2026-12-29)

First tagged version, source only. Build Studio with Xcode 27 on Apple Silicon
and macOS 27 or later. There are no binaries or updater.

- Requires Resut Engine `>=0.3.0, <0.4.0` with CLI and discovery revision 1.
  Studio identifies older builds and asks you to select a compatible one.
- Models shows only supported models. Compare speed, strengths, limitations,
  prompt length and image-use terms, with links to the licenses. A running
  Engine supplies the limits for the largest fitting preset on this Mac.
- **Create smaller version…** is in the model’s More menu. Storage settings
  still show the location and total size of the shared cache.
- Verified FLUX.2 klein, Z-Image Turbo and FLUX 3 Image Klein snapshots in
  the shared Hugging Face cache are ready to use directly. Studio no longer asks you to import or convert them. Earlier Engine builds need
  direct cache support for the new model controls.
- Models checks again when Studio becomes active. Loading and unloading
  leave models ready. Studio keeps the selected model and version through
  creation, then reports any change. An older Engine with no usable model
  now leads directly to Settings.
- Models separates Resut storage from shared files. **Not downloaded**,
  **Incomplete** and **Can’t be read** have distinct next steps. Download
  missing files, refresh after fixing access or review a conflicting model
  before moving it to the Trash.
- FLUX 3 offers a link to the terms and a command to copy into Terminal.
  Local 8-bit and 4-bit plans for FLUX.2 and Z-Image explain the memory
  and image quality tradeoff without download details.
- Compare models and keep separate settings for each revision. New settings
  start at 1024 × 1024 when supported. FLUX 3 uses 16 fixed steps and no
  guidance. Its presets include QHD, with the same pixel cap as the other models.
- A scene-writing hint and the Engine's reported token counts help with long
  prompts. Elapsed time and Cancel remain available during long runs.

See the [release notes](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/docs/validation/S12-release-notes.md) for setup and coverage.

## 0.1.0 (never separately published)

The following features are included in 0.3.0.

### Features

- App icon: a closed eyelid in layered paper, after the Eye of Horus.
- Native macOS app for generating images with a locally built Resut Engine, using the
  Engine's public command line.
- First-run Engine chooser, with build identity and diagnostics in Settings.
  Create starts the Engine when needed. Settings and the Engine menu offer
  separate Start and Stop controls.
- Native main window with a searchable image history sidebar, a glass prompt
  bar and a Details inspector. Finished images keep a small local preview.
  Restoring an entry recalls its settings and opens the full image when available.
- One aspect ratio and size control with presets, custom dimensions and swap.
  The Model menu shows installed Full quality, 8-bit and 4-bit conversions.
  The Engine checks size and precision before generation.
- QHD landscape and portrait presets when the selected model allows them.
  Studio blocks sizes above the advertised pixel cap and shows a separate
  advisory for memory. Z-Image Turbo has an edge-detail note at QHD.
- Animated eye, stage and step progress, cancellation and a smaller-size
  suggestion for memory refusals.
- Verified PNG preview, drag-out, Save PNG, Copy Image and Share. Details
  shows reported performance with decimal memory sizes, reproduction commands
  and technical provenance.
- Models lists per-precision sizes and installs, resumes or removes models
  after confirmation. Add from Link checks the license, space and transfer.
  Other Hugging Face repositories are listed separately with Move to Trash.
- Engine and Storage settings cover model folders, advanced overrides and
  clearing history. Main window controls support keyboard navigation and
  have accessibility names.

### Known limits

- Verified on an M5 Pro with 64 GB and macOS 27.3 only.
- Listening with VoiceOver, larger text, increased contrast and reduced motion are not
  checked.
- Studio was not tested with Observable or Research Engine builds, or with 8-bit and 4-bit
  Z-Image-Turbo on the real Engine.
- A download started from Studio and moving a cached model to the Trash were only tested
  with simulated data.
