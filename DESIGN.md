# Resut Studio interface design

**Status:** selected by the user on 2026-12-19 as the reference for S10, at the commit that
contains this line. Changes to the selected design go back to the user.
**Target:** macOS 27, SwiftUI, system components.
**Demo:** open [design/ui/index.html](design/ui/index.html) in a browser. It runs offline
with sample data. Scenes and appearance can be set with `?scene=…&theme=dark&frame=small`.
Product rules stay in the [requirements](docs/requirements/Resut_Studio_Requirements.md).

## Purpose

People come to Studio to describe an image, see it and take it with them. The previous
window led with Engine administration and a settings form. The image was one of three
tabs. This design gives the window to the image and shows each control where it is used.

## Decisions

1. **One canvas.** The image fills the window's content. History is a sidebar. Details
   open in an inspector that is closed by default.
2. **One prompt field.** It floats below the image with three compact controls: model,
   aspect ratio and size, and more options. Return or Command-Return creates an
   image. The only tinted button is **Create**, which becomes **Cancel** while working.
3. **The Engine stays in the background.** Creating an image starts a stopped Engine.
   Ready models are listed while it is stopped. Status, Stop and build details live
   in Settings and an Engine menu. The window subtitle says what is happening.
4. **History brings an image back.** Selecting an entry restores the prompt and settings and
   shows its image. New Image clears the canvas.
5. **Problems offer the way out.** A message sits above the prompt field with one action,
   such as a smaller size.
6. **Models in plain terms.** Each model has one readiness label and its file
   location. The main action for a missing online model is **Download…**.
   Show each shared model’s size separately from Resut storage.
7. **The eye.** A closed papercut eyelid, after the app icon, appears in empty states. It
   opens with the job's progress. A standard progress bar and text carry the information.

The size popover offers **QHD** as a fifth preset for 16:9 and 9:16 when
the model allows it. A size above the model’s pixel cap blocks Create and
shows the same limit in the notice and the popover. Other sizes may show
the advisory memory warning. At QHD, Z-Image Turbo shows a secondary
caption about detail towards the right or bottom edge.

## S12 model controls

The model menu lists ready models by name. Size, steps, guidance
and seed options belong to the selected model revision. A fixed step count
is a value in More Options. Guidance appears only when supported. Switching
models retains the typed prompt. The picker and deliberate history recall
save the exact model revision. Automatically reloading a history image
preserves the active and saved models. On launch, restore the saved revision
when the first ready models arrive if it is ready and prompt editing has yet
to begin. Otherwise keep a ready fallback selected and retain the saved
revision for the next launch. Unavailable history models restore the
prompt without applying their controls to another model.

The model picker’s help repeats the observation at the top of each model’s entry.
New model settings start at 1024 × 1024 when the limits allow it.
Saved sizes take precedence. The FLUX 3 seed caption appears with the
seed field only while Keep the same seed is on.

FLUX 3 adds a short caption below the prompt. Its help uses the live token
limit when supplied. Errors above the prompt retain the Engine’s counts
and size details. The canvas keeps the stage, progress and elapsed clock
during long jobs. Cancel stays in the prompt bar. Viewing history during
a run keeps the stage and clock there too. S15 adds a drawing-only estimate.

## S13 cached models

The owner’s 2026-12-20 decision updates the Models flow in the selected S10
design. Keep the grouped form, semantic colors, native controls, menu and
keyboard commands. The offline design sample predates this change.

- A checkmark and **Ready** cover shared or private BF16.
  Show their locations and sizes. Cached files have only **Move to Trash…**
  with the shared-use warning. Each private version has **Remove…**.
- **Not downloaded** shows the full size and **Download…** for FLUX.2 and
  Z-Image. The plan gives the actual transfer and space. Its terms link
  exposes the revision in help. **Add from Link** checks BF16.
- **Incomplete** offers **Download Missing Files…** without a size estimate.
  If a file conflicts with the pin, explain why the user must move the model
  to the Trash and download it again. Keep the existing confirmation.
  **Can’t be read** keeps the Engine diagnostic and offers **Refresh**.
- FLUX 3 has two steps. Link to the model page to accept the terms, then
  offer **Copy Command** for the user to run in Terminal. End with
  “Resut finds the model automatically.”
- Verification keeps the prompt editable. A slow check shows progress and
  Cancel. A failed or cancelled check offers a retry. Returning to Studio
  or pressing Command-R in Models rechecks availability. Loading and unloading
  keep the model ready. Hold the selected model through creation, then
  announce any fallback or offer Models if none remain.
- If an older Engine cannot report shared files and no model is ready,
  show **Update the Engine** and **Open Settings…** in the main window.

See [S13 scenes](docs/validation/S13-cached-models.md) for both appearances.
The [S12 scenes](docs/validation/S12-new-models.md) still cover FLUX 3 generation.

## S14 model information

The owner approved these changes on 2026-12-20 for 0.3.0. Keep the S10
grouped form and S13 readiness and storage rules. Models lists only the
Engine catalog. Storage settings retain the cache location and total across
apps. Studio no longer reads model cards or configurations from that cache.

- Keep the name, status and native ellipsis menu on the first line. Follow
  with one practical observation, then short aligned lines for speed in
  tests, the largest fitting preset, prompt length and image use. Keep the
  file location and size beneath them. Use system text styles and colors.
- Format prompt counts using the current locale. Show “16,384 characters”
  or “8,192 tokens, roughly 6,000 words” for the tested releases in US
  English. Explain counting rules in the tooltip and VoiceOver hint.
- Compare to FLUX.2 klein without predicting a duration. The live size
  estimate uses the model’s BF16 budget. Give the preset name and dimensions. Omit the
  estimate without a running Engine and a reported budget.
- Keep the FLUX 3 image-use summary short. Explain how affiliates count
  toward the revenue limit in its tooltip and VoiceOver hint. Place the
  native license link beside the summary when it fits or directly below.
  Let the card grow with the text. Keep model-specific claims tied to the
  tested revision. A new model or revision gets its name and publisher,
  plus whatever limits the Engine supplies.
- Name the menu **More actions for** followed by the model name for
  VoiceOver. Keep the file removal actions and confirmation, with keyboard
  activation and cancellation.

See [S14 evidence and scenes](docs/validation/S14-model-info.md).

## S15 Qwen-Image-2.1

The S15 request extends S14 to a fourth catalog entry. It also updates
the S12 defaults for switching between grids and the progress display.

- Keep the S14 card. Suggest detailed scenes without recommending prompt
  length. On the Qwen summary, explain in help and the VoiceOver hint that
  a different seed may help with direction or pose errors.
- Under **Speed in tests**, align dimensions and times
  for 256 × 256, 1024 × 1024 and the largest measured area. Prefer
  landscape when both orientations tie for largest area. Include all
  measurements and their context in the tooltip and VoiceOver value.
  Keep pixel dimensions ungrouped (1024 × 1024) in every view, tooltip
  and accessibility value. Localize counts, durations and storage sizes.
  Show “8,191 tokens” in US English and explain counting in the hint.
  Keep the research and evaluation restriction and agreement link visible
  in every state. Omit the live memory estimate while stopped.
- Repeat the restriction and **Read terms** beside the prompt whenever
  Qwen is selected, including selection from history. This is information,
  with no acceptance action or stored consent. A missing snapshot and
  **Add from Link** ask the user to read the terms first, then offer a
  selectable command for the pinned files and **Copy Command**.
  Keep the full inspection diagnostic available without repeating the
  instructions on the face of the card.
- Use the selected grid for each axis. The 16:9 family includes 1280 × 736
  and 1920 × 1088 on Qwen’s 32-pixel grid. Show actual pixels in the fields.
  A grid change carries the old dimensions into a new model’s first settings.
  Saved settings take priority. Announce adjustments and restored sizes in
  the prompt bar. Keep typed values editable, offer a valid correction and
  block Create until valid. More Options shows **40 (fixed)** and no guidance.
- Keep the elapsed clock and Cancel visible through long runs. Show completed
  steps and a short estimate such as **About 19 min left** only during
  drawing, after two measured steps. Use the job event’s total for progress
  and the estimate. With Engine 0.6, the default Z-Image Turbo settings show
  nine steps and drawing progress completes at eight of eight.
  Show **Switching model…** during unload, **Loading model…** during load,
  **Reading prompt…** during encoding and **Finishing image…** during PNG
  output. Use **Working…** for
  unfamiliar indeterminate stages. Explain the estimate on hover and in
  the VoiceOver hint. Keep the same information beside the prompt
  while viewing history. Clear estimates during a reconnect, stage change
  or cancellation. Show **Cancelling…** until confirmation.

See [S15 review scenes](docs/validation/S15-qwen-image.md#review-scenes).

## Look

System font, semantic colors and system materials. Liquid Glass only on the toolbar,
sidebar and prompt field, never on content. The accent is the icon's indigo, `#4F4DB3` in
light and `#6F6CDD` in dark appearance, with an increased-contrast variant to define. The
user's own accent color takes precedence. Sand and coral appear only inside the eye.

## Native mapping

| Region | SwiftUI | To prove in the app |
| --- | --- | --- |
| Window | `NavigationSplitView`, `.inspector`, `.navigationSubtitle` | Collapse at the minimum size |
| History | selection `List`, `.searchable(placement: .sidebar)` | Keyboard selection and deletion |
| Toolbar | `ToolbarItemGroup`, `ToolbarSpacer`, `ShareLink` | Verified PNG through sharing |
| Prompt | vertical `TextField` in a `glassEffect` container, `safeAreaBar` | Return, Option-Return, focus |
| Controls | `Menu`, `Picker`, popovers with `Form` controls | Accessible names for every pop-up |
| Create | `.buttonStyle(.glassProminent)` | Contrast with a user accent color |
| Eye | `Shape` with animatable data | Reduce Motion shows a still eye |
| Models, Settings | `Form` with `.grouped`, `Settings` with `TabView` | Window title per pane |

Every toolbar and prompt action also has a menu command. The prompt field sits at the
bottom edge like a message field. Because windows can extend below the screen, creating
and cancelling always remain available from the menu bar and the keyboard.

## Scenes to compare

`result`, `ready`, `generating`, `error`, `firstrun`, `nomodel`, `models` and `settings`,
in light and dark appearance, at 1180 × 760 and at the minimum of 780 × 560. At the minimum
the sidebar starts hidden and the prompt field stays complete.

Native control sizes, symbols, materials and shadows may differ. Hierarchy, the placement
of actions, wording and the closed inspector should match.

The [S11 review scenes](docs/validation/S11-qhd.md) open the size popover
with the QHD presets, pixel limit or memory warning visible.

## Open points

- Images in history and starting the Engine with Create were accepted with the design.
  UI-002 and UI-011 record them. The demo's history switch only served that comparison.
- Model descriptions, setup sizes, times and memory in the demo are illustrative.
- VoiceOver, larger text and increased contrast need checks in the native app.

Guidance consulted on 2026-12-19: Apple's Human Interface Guidelines on toolbars, sidebars,
windows, panels, materials, color, popovers, progress and settings, and "Adopting Liquid
Glass". None of these pages named changes specific to macOS 27.

## S16 full models only

The owner approved BF16-only Studio generation on 2026-12-29. Use one flat
list of ready model names and show the selected name in the prompt bar.
Models displays each private version’s size and **Remove…**. Label reduced
versions **8-bit** or **4-bit** and explain that Studio no longer uses them.
If the full model is missing, show **Not downloaded** and the normal download or
publisher setup alongside any private files. **On this Mac** shows the
BF16 size estimate. History details show the recorded precision. When
recalling a reduced-precision entry, restore the seed and show a notice
above the prompt that using the full model can give a different image.

## S17 Qwen-Image-2.1 Turbo

The owner approved Turbo as the recommended Qwen model on 2026-12-29.
Turbo requires Engine 0.5.0. Engine 0.4.x offers base Qwen.
List it ahead of base within the Engine catalog in Models, the picker
and Add from Link. The Turbo card gives a short recommendation and the
base card explains its slower 40-step run. Use the same S15 layout, terms
and seed tip for both cards, with each model’s own revision link and
command. Show the 640, 1024 and 2048 square Turbo times. Hover and
VoiceOver include the other measured sizes, marked “up to” where the
measurements used the earlier loader.

More Options shows **8 (fixed)** for Turbo. The prompt bar names the
selected model in size adjustments. The drawing estimate uses the
reported step total, and Technical Details shows the recorded model
and steps. Recalling a base history entry requires the base revision.
Hide **Memory while loading** in Details when the measured value is zero.
Keep the exact measurement in Technical Details.
[S17 DEBUG review scenes](PLAN.md#s17-debug-review-scenes)

## S19 Engine and models panel

**Status:** selected by the user on 2027-01-01. It replaces the Models window, the
Settings tabs and the toolbar of the earlier sections where they differ. Demo:
[design/manage/index.html](design/manage/index.html), scenes with
`?scene=panel|closed|off|detail|missing|terms|downloading|attention|empty|settings`,
`&theme=dark` and `&frame=small`. The demo's pictures, sizes and counts are samples.

**Why.** The Models window reads like a data sheet and Settings like a control panel.
Engine status appears in Settings, a menu and Models. Storage appears in Models and
Settings. The only visible way to manage models is the last entry of a pop-up menu.

1. **One status button.** It sits in the toolbar in every window size. The eye is closed
   while the Engine is off and open while it is on. The label names the state: on, off,
   starting, a download with its progress, or a problem. Text carries the meaning.
2. **One panel.** The button opens a popover with the Engine switch, the models on this
   Mac, more models, and the space used. It replaces the Models window. Menu commands
   and the links in the prompt menu and empty states open the same panel.
3. **One line per model.** Latest image made with it, name, what it is good at, and the
   time for 1024 × 1024. A checkmark marks the model in use. Research-only models say so.
4. **Detail on request.** Selecting a model shows three facts, its terms with a link, its
   files and one main action: use, download, or the publisher's two steps. Back returns
   to the same row.
5. **Settings hold what is rarely changed.** One pane: Engine location, folders, history,
   and Advanced. No status and no tabs.
6. **The prompt field stays quiet.** A model's restriction is a caption beside the
   controls. It and the terms link stay visible.

Kept from S13 to S17: readiness rules, exact revisions, confirmations, stopping the
Engine only with consent, repair of incomplete files, private versions, and full
explanations in help and VoiceOver. These appear on the model's page.

**Native mapping.** Toolbar item with `.popover`, `NavigationStack` or a simple page
switch inside it, `Toggle` with the switch style, existing sheets and alerts. To prove
in the app: the popover with a confirmation or file dialog on top, reopening on the
same page during a download, VoiceOver order, and focus on return.

UI-014 in the requirements records the change.
