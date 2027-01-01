# Use Resut Studio

[Documentation](README.md) · [Install](install.md) · [Models](models.md)

## Create an image

1. Enter a prompt, select a ready model in **Model**,
   and click **Create** or press Return or Command-Return. Option-Return adds a
   line. Create starts a stopped Engine and checks its available models
   before submitting. You can write a prompt while Studio verifies the models
   for the first time. The **Engine** menu also offers Start and Stop.
   The number next to **Create** shows how long your description is and
   [how long it may be](models.md). It turns orange when the description is too long.
2. Open **Aspect ratio and size** for presets, custom pixels or the swap
   control. Compatible Engine builds offer **QHD** at 2560 × 1440 and
   1440 × 2560. Once the Engine reports the model’s limits, Studio blocks sizes
   that exceed them. An orange triangle marks sizes that may need more memory
   than your Mac has. You can still try them. At QHD, Z-Image Turbo
   may lose detail towards the right edge in landscape or the bottom
   edge in portrait. Open **More options** to set steps, guidance when
   available, and a fixed seed. After a memory refusal, choosing the
   suggested smaller size creates it again.
3. Watch the stage, elapsed time and completed steps. After two measured
   drawing steps, Studio estimates the time left to draw the image.
   Loading, decoding and saving take additional time. **Cancel** or Command-period requests
   cancellation. Wait for the Engine to confirm that the job stopped.
   Meanwhile you can look at other images or write your next prompt with **New Image**.
   The image in progress is at the top of the history. Click it to return.
4. Save the verified PNG with **Save PNG** or Command-S, drag it to Finder
   or another app, or use **Copy Image** or **Share**. **Details** shows the
   settings and reported performance, with memory in the same decimal units
   as the model panel. **Technical Details** shows where the time and memory went, how the picture was
   calculated and which Engine made it. **Copy All Details** copies every measured value.
   **Use These Settings** starts a new image with the same prompt, settings and seed. Unless you change something,
   you get the same picture again. For a variation, turn off **Keep the same seed** in **More options**.

## What Studio remembers

Studio remembers the exact model revision you select or recall from history.
When ready models first appear after launch, Studio restores that choice if
it is ready and you have yet to edit the prompt. Otherwise, it selects the
first ready model and keeps your saved choice for the next launch. The
fallback stays selected while it remains ready.

Studio normally starts at 1024 × 1024 when supported. It remembers
steps and guidance for each model revision. Switching models keeps your prompt,
your size and, with **Keep the same seed**, your seed. More Options shows the count for models with fixed
steps.

FLUX.2 klein and Z-Image read roughly the first 350 to 400 English words of a description
and ignore the rest. With Engine 0.7.1 or later, Studio shows a note when that happens.

## Qwen

Qwen Turbo uses 8 fixed steps and base uses 40. Both omit guidance. Each side
must be 256–2560 pixels in multiples of 32, with at most 4,194,304 pixels
in total. Wide presets include 1280 × 736 and 1920 × 1088. Your
size stays when you switch models. If the new model can't make it, Studio
picks the closest one and tells you. For custom sizes, review the suggested correction before
applying it. A prompt can have about 8,000 tokens, which is roughly 6,000
English words. The Engine refuses longer ones.

## FLUX 3

For FLUX 3, describe the full scene, placement, lighting and any lettering
in quotes. Longer prompts take more time. The limit is about 8,000 tokens, roughly
6,000 English words. If the Engine refuses the prompt, shorten it.
Like FLUX.2 and Z-Image, FLUX 3 accepts sides from 256 to 2560 pixels in
steps of 16, up to 4,194,304 pixels total. Start the Engine to see the
full range of presets, including QHD.
FLUX 3 always uses 16 steps and has no guidance setting. Only the last eight hexadecimal seed digits affect the noise.

## History

The sidebar lists your last 200 images by date, and you can search them. Select
one to get its description back. If the same version of the model is ready, its
settings come back too. An image made with an old 8-bit or 4-bit copy can look
different with the full model, and Studio tells you so.

If the Engine is stopped, click **Open Full Image**. The Engine deletes its own
copies after 30 days or when they fill 10 GiB. Then only a small preview remains,
so save the images you want to keep. Delete a selected entry
or choose **History → Clear History…**.

<a id="repeat-an-image-exactly"></a>

## Repeat an image

For images made with the full model, in **Details → Reproduce**, choose **Copy Command** or **Copy Request**.
Review the command before running it with the same Engine build and model
revision. Another build or other Engine settings can change the picture.
The command includes the selected executable, submitted request and
explicit environment overrides. To check a built executable from a terminal:

```sh
(
  printf 'Absolute path to the selected resut executable: '
  IFS= read -r resut_cli
  "$resut_cli" --version --json
)
```
