# Resut Studio 0.4.0 release notes

**2026-12-29 · Source only.** Tagged `v0.4.0`.

Resut Studio generates images locally on Apple Silicon. Version 0.4.0
adds Qwen-Image-2.1, size controls that follow each model’s limits and
a time estimate while Studio draws an image.

## Build and compatibility

Build Studio with Xcode 27 on macOS 27 or later. Build Resut Engine
separately and choose its `resut` executable in Studio. See the
[build instructions](../../README.md#build-and-test). The release
includes no app binary, Engine, model weights or updater. Your saved
settings, Engine selection and history carry over when you rebuild.

**Qwen requires Engine 0.4.0.** Studio also works with Engine 0.3.x
without Qwen. You can continue to use FLUX.2 klein, Z-Image Turbo and
FLUX 3 Image Klein. Both Engine lines use CLI and discovery revision 1.

## Using Qwen-Image-2.1

Qwen is for **research and evaluation only**. Read the
[Qwen Research License Agreement](https://huggingface.co/Qwen/Qwen-Image-2.1/blob/d26bb61231c349cf6b7896fa83353113880e1ba3/LICENSE).
If the terms allow your use, open **Manage Models…** and choose
**Copy Command**. Run it in Terminal with the Hugging Face CLI.
The Engine reads the required files (33.13 GB) from the shared cache.
Studio never accepts terms or downloads Qwen for you.
See [model setup](../../README.md#manage-models).

Try detailed scene descriptions. If Qwen gets a direction or pose wrong,
try a different seed. In **More Options**, turn off **Keep the same seed**
and click **Create** again.

- Qwen uses full quality (BF16) with 40 fixed steps and no guidance.
  Its prompt limit is 8,191 tokens including turn delimiters.
- Each side must be 256–2560 pixels in multiples of 32. The image can
  contain at most 4,194,304 pixels. Studio explains size adjustments
  when you switch models. You can review corrections to typed sizes.
- On the reference Mac, 1024 × 1024 took 2 min 52 s and 2048 × 2048
  took 14 min 13 s. See [all eight observations](S15-qwen-image.md#reference-times).
  Timings vary with the Mac and prompt.

## Progress and cancellation

Studio shows when the Engine switches models, loads a model, reads
the prompt and finishes the image. After two measured drawing steps,
the estimate covers the remaining steps. Decoding and saving take
additional time. Press **Cancel** or Command-period and wait for
confirmation.

See the [Studio checks and limitations](S15-qwen-image.md),
[Engine release notes](https://github.com/brampf/resut-engine/blob/v0.4.0/docs/validation/0.4.0-release-notes.md)
and [changelog](../../CHANGELOG.md).
