# Use Resut Studio

[Documentation](README.md) · [Install](install.md) · [Models](models.md)

## Create an image

1. Enter a prompt, select a ready model in **Model**,
   and click **Create** or press Return or Command-Return. Option-Return adds a
   line. Create starts a stopped Engine and checks its available models
   before submitting. You can write a prompt while Studio verifies the models
   for the first time. The **Engine** menu also offers Start and Stop.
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
   as the model panel. **Technical Details** holds exact measurements and Engine information.

## What Studio remembers

Studio remembers the exact model revision you select or recall from history.
When ready models first appear after launch, Studio restores that choice if
it is ready and you have yet to edit the prompt. Otherwise, it selects the
first ready model and keeps your saved choice for the next launch. The
fallback stays selected while it remains ready.

Studio normally starts at 1024 × 1024 when supported. It remembers size,
steps, guidance and seed options for each model revision. Switching models
preserves your prompt. More Options shows the count for models with fixed
steps.

## Qwen

Qwen Turbo uses 8 fixed steps and base uses 40. Both omit guidance. Each side
must be 256–2560 pixels in multiples of 32, with at most 4,194,304 pixels
in total. Wide presets include 1280 × 736 and 1920 × 1088. On first
switching between models with different increments, Studio carries over
your size and tells you if it changes. A previously saved size takes
precedence. For custom sizes, review the suggested correction before
applying it. Qwen allows 8,191 tokens including turn delimiters.
The Engine adds another 14 system tokens and refuses overlong prompts.
Recalling a base Qwen history entry still uses the base model.

## FLUX 3

For FLUX 3, describe the full scene, placement, lighting and any lettering
in quotes. Longer prompts take more time. The Engine checks the token count
including formatting. If it refuses the prompt, shorten it yourself using
the reported counts. The FLUX 3 limit is 8,192 rendered tokens.
Like FLUX.2 and Z-Image, FLUX 3 accepts sides from 256 to 2560 pixels in
steps of 16, up to 4,194,304 pixels total. Start the Engine to see the
full range of presets, including QHD.
FLUX 3 uses 16 steps, no guidance, BF16 storage and FP32 arithmetic.
Only the last eight hexadecimal seed digits affect the noise.

## History

The sidebar searches up to 200 finished images, grouped by date. Select
one to see its image and restore the prompt and settings. If the Engine
is stopped, click **Open Full Image**. If the Engine has pruned the image,
Studio shows the saved preview when available. Delete a selected entry
or choose **History → Clear History…**. Prompts and small previews stay
in a private file in the app’s Application Support folder. Details keeps
the recorded precision of older images. Recalling an 8-bit or 4-bit entry
restores its settings and seed for the full model and warns that the image can differ.

## Repeat an image exactly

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
