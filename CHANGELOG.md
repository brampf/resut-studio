# Changelog

## 0.3.0 (unreleased)

First planned source release. Build Studio with Xcode 27 on Apple Silicon
and macOS 27 or later. There are no binaries or updater.

- Requires Resut Engine `>=0.3.0, <0.4.0` with CLI and discovery revision 1.
  Studio identifies older builds and asks you to select a compatible one.
- The Models window lists the Engine catalog. Import FLUX 3 Image Klein from an
  authorized Hugging Face cache or snapshot folder after reviewing the
  publisher terms, space requirements and verification steps.
- Compare models and keep separate settings for each revision. New settings
  start at 1024 × 1024 when supported. FLUX 3 uses 16 fixed steps and no
  guidance. Its presets include QHD, with the same pixel cap as the other models.
- A scene-writing hint and the Engine's reported token counts help with long
  prompts. Elapsed time and Cancel remain available during long runs.

See the [release notes](docs/validation/S12-release-notes.md) for setup and coverage.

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
