# Resut Studio interface design

How the app looks and behaves today. Changes to the design are the owner's decision.
The [README](README.md) shows screenshots. Rules for the product are in the [requirements](docs/requirements/Resut_Studio_Requirements.md).

## The idea

People come to describe an image, see it and take it with them. The image gets the window. Everything
else stays out of the way until it is needed.

1. **One canvas.** The image fills the window. History is a sidebar. Details open in an inspector, closed by default.
   One toolbar spans the canvas and inspector, with its buttons at the right. The inspector starts below it.
   The sidebar keeps the full height.
2. **One prompt field.** It floats below the image, with model, size and more options. Return or Command-Return creates.
   **Create** is the only tinted button. It becomes **Cancel** only while the image in progress is selected.
   With any other image, **Create** is disabled until the current one is finished.
   The token count beside **Create** follows the typing and warns when the model will ignore the end or refuse the description.
3. **The Engine stays in the background.** Creating an image starts it when needed.
4. **History restores the prompt** and, when the same model revision is ready, compatible settings. New Image clears the canvas.
   An image opens at its final size and position. The stored preview fills the frame until the full image replaces it.
5. **Problems offer the way out.** A message sits above the prompt field with one action, such as a smaller size.
6. **The eye.** A closed papercut eyelid, after the app icon. In the empty canvas it opens with the progress of a job.
   In the toolbar it shows whether the Engine is on. Text always says the same.

## Engine and models panel

The eye in the toolbar and **Engine and Models** in the Engine menu open the same panel.
If Studio can’t use the chosen Engine, **Choose Engine…** opens Settings.

- **Engine switch** with its state: on, off, starting, a download with progress, or a problem.
- **One line per model** shows the same photo and sparkles icon, the model's name, size on disk, relative speed and strengths.
  A checkmark marks the model in use. Research-only models say so.
- **Memory warning** in the list and on the model page if this Mac may not have enough memory for every size,
  such as **Up to 1920 × 1280 on this Mac**. It also appears before a download and never blocks anything.
- **A page per model** shows the user's latest image made with that model, captioned **Your latest image**.
  Without a picture, the same icon sits beside the name. Back stays at the top left and returns to the same line.
  The page lists the largest fitting size when known, description length, terms with a link, files and one main action
  to use or download the model or follow the publisher's two steps.
- The panel shows the running Engine build or, when off, the chosen build. **Build Details** in Settings lets you copy both builds and their checksums.
- **Settings** hold what rarely changes, on one page: Engine location, folders, history and Advanced.

## Models

The first check explains why it can take a few minutes. Later checks appear on the canvas after one second.
**Cancel** sits below the spinner, or beside the prompt if the canvas shows an image. The panel shows only
a small spinner and **Checking your models…**.

A download with a known total shows a bar on the model page and a ring in the toolbar and list. Both count all files together.
For checks, conversion and removal, a small spinner takes their place.

| State | What the user sees |
|---|---|
| Ready | Checkmark, location and size. Shared files: **Move to Trash…** with a warning that other apps may use them. Private copies: **Remove…** |
| Missing | **Get** in the list. The model page has no status label. Studio’s download button shows the remaining transfer size. |
| Incomplete | **Download Missing Files…**. If a file conflicts, an explanation and the way through the Trash |
| Can't be read | The Engine's message and **Refresh** |
| Needs the publisher's page (FLUX 3, Qwen) | Link to the terms, then a command to copy. Studio finds the files afterwards |

- While Qwen is selected, its restriction and **Read terms** stay beside the prompt. This is information, not an acceptance button.
- Old 8-bit and 4-bit files are listed only so that they can be removed.
- Qwen Turbo is listed before the 40-step model and recommended.

## Sizes and options

- The popover offers familiar ratios and sizes up to QHD, each moved to the model's grid. It always shows real pixels, such as 1920 × 1088.
- While the Engine is stopped, all models except Qwen have a preset limit of 1024 pixels per side. For those models, the form accepts
  any positive multiple of 16 on each side without checking size or total pixels.
- Once the Engine reports its limits, exceeding them blocks **Create**.
- Sizes that may need more memory than the Mac has carry a small orange triangle. They can still be chosen.
- Typed values stay editable. Studio offers a correction and never changes them silently.
- A fixed number of steps is shown as a value, such as **8 (fixed)**. Guidance appears only if the model supports it.
- Changing the model keeps the prompt, the size and a kept seed. Studio fits the size only if the new model can't make it,
  and says so. Steps and guidance stay with each model. The last chosen model is restored at launch.

## While drawing

- Stage in plain words (**Loading model…**, **Reading prompt…**, **Finishing image…**), elapsed time and Cancel.
- During drawing, completed steps and an estimate such as **About 19 min left**, after two measured steps.
- The image in progress is the first row of the history, with a ring and **Step 3 of 8**. Selecting it returns to this view.
  Nothing about it appears beside other images. If it fails meanwhile, a message says so.
- Cancelling shows **Cancelling…** until the Engine confirms.

## Details

**Use These Settings** starts a new image with the same prompt, settings and seed. Copy buttons confirm with **Copied**.

**Technical Details** starts closed and remembers its state until Studio quits. It groups time, memory, calculation, origin and notes.
Drawing shows the total and the median time per step. **Copy All Details** includes the prompt and all measurements.

## Look

- System font, semantic colors and materials. Liquid Glass only on toolbar, sidebar and prompt field, never on the image.
- Accent: the icon's indigo, `#4F4DB3` light and `#6F6CDD` dark. The user's own accent color wins. Sand and coral appear only in the eye.
- Light and dark, from 780 × 560. At the smallest size the sidebar starts hidden and the prompt field stays complete.
- Numbers, times and storage follow the user's region. Pixel sizes do not get separators.

## Accessibility

- Command-Return creates, Command-period cancels and Command-S saves. Share, Image Size, More Options,
  model selection and Details have no assigned shortcut.
- Every control has a name. Menus name their model. Longer explanations are in help tags and VoiceOver hints.
- State is never shown by color or the eye alone. With Reduce Motion, the eye does not animate.
- Focus returns to where it was after a dialog.

Older designs: [prototypes and history](https://github.com/brampf/resut-studio/tree/6b05d4cc497a4242d3d7e9780c382518b9684e1a/design).
