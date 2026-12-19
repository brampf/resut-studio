# Changelog

## 0.1.0 (unreleased)

First source release. Build it with Xcode; there are no binaries and no updater.

### Features

- App icon: a closed eyelid in layered paper, after the Eye of Horus.
- Native macOS app for generating images with a locally built Resut Engine, using the
  Engine's public command line.
- First-run file chooser for the Engine, with its version, variant and commit shown and
  clear messages for missing, moved or incompatible builds.
- Explicit Start and Stop of the Engine's daemon, with a confirmation while work is
  queued or running, and a notice when the running Engine is a different build.
- Models, precision and sizes come from the running Engine.
- A Models window with Check Link, offline installation, resumable downloads, disk use,
  targeted store removal, and read-only Hugging Face cache inventory with a
  separate Move to Trash action.
- Generation remembers each model’s selected installed precision and uses its
  capacity warning. Prompt history recalls the selected conversion.
- Searchable local prompt history with settings recall, individual deletion and
  Clear History.
- Separate model-aware Aspect ratio and Size pickers, plus custom dimensions and a swap
  button. The Precision menu shows Full (BF16), 8-bit or 4-bit for known conversions.
- Queue and run progress, cancellation, retry where the Engine allows it, and recovery
  of acknowledged jobs after a restart.
- PNGs are verified before preview and saving. The last successful image stays available
  after a later job fails.
- Drag the preview out as a verified PNG. Dragging and saving suggest the same
  prompt-based filename.
- Metrics with estimated and unavailable values marked, and provenance with the effective
  settings, the exact request and a command that reproduces the image.
- Keyboard operation for generating, cancelling and saving, and accessibility names for
  every control in the main window and Settings.

### Compatibility

- Resut Engine `>=0.1.0, <0.2.0`, CLI and discovery revision 1.
- macOS 27 or later on Apple Silicon.

### Known limits

- Verified on an M5 Pro with 64 GB and macOS 27.3 only.
- Listening with VoiceOver, larger text, increased contrast and reduced motion are not
  checked.
- Studio was not tested with Observable or Research Engine builds, or with 8-bit and 4-bit
  Z-Image-Turbo on the real Engine.
- A download started from Studio and moving a cached model to the Trash were only tested
  with simulated data.
