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
2. **One prompt field.** It floats below the image with three compact controls: model and
   precision, aspect ratio and size, and more options. Return or Command-Return creates an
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
   A separate, small control offers optional smaller versions. Show each shared
   model’s size separately from Resut storage.
7. **The eye.** A closed papercut eyelid, after the app icon, appears in empty states. It
   opens with the job's progress. A standard progress bar and text carry the information.

The size popover offers **QHD** as a fifth preset for 16:9 and 9:16 when
the model allows it. A size above the model’s pixel cap blocks Create and
shows the same limit in the notice and the popover. Other sizes may show
the advisory memory warning. At QHD, Z-Image Turbo shows a secondary
caption about detail towards the right or bottom edge.

## S12 model controls

The model menu has one item for one ready version and a group
of choices when several are available. Size, steps, guidance, precision
and seed options belong to the selected model revision. A fixed step count
is a value in More Options. Guidance appears only when supported. Switching
models retains the typed prompt. Unavailable history models restore the
prompt without applying their controls to another model.

The menu and Models share short descriptions of speed and image quality.
New model settings start at 1024 × 1024 when the limits allow it.
Saved sizes take precedence. The FLUX 3 seed caption appears with the
seed field only while Keep the same seed is on.

FLUX 3 adds a short caption below the prompt. Its help uses the live token
limit when supplied. Errors above the prompt retain the Engine’s counts
and size details. The canvas keeps the stage, progress and elapsed clock
during long jobs. Cancel stays in the prompt bar. Viewing history during
a run keeps the stage and clock there too. No finish time is predicted.

## S13 cached models

The owner’s 2026-12-20 decision updates the Models flow in the selected S10
design. Keep the grouped form, semantic colors, native controls, menu and
keyboard commands. The offline design sample predates this change.

- A checkmark and **Ready** cover shared full quality and private versions.
  Show their locations and sizes. Cached files have only **Move to Trash…**
  with the shared-use warning. Each private version has **Remove…**.
- **Not downloaded** shows the full size and **Download…** for FLUX.2 and
  Z-Image. The plan gives the actual transfer and space. Its terms link
  exposes the revision in help. **Add from Link** checks full quality.
- **Incomplete** offers **Download Missing Files…** without a size estimate.
  If a file conflicts with the pin, explain why the user must move the model
  to the Trash and download it again. Keep the existing confirmation.
  **Can’t be read** keeps the Engine diagnostic and offers **Refresh**.
- FLUX 3 has two steps. Link to the model page to accept the terms, then
  offer **Copy Command** for the user to run in Terminal. End with
  “Resut finds the model automatically.”
- **Create smaller version…** opens a segmented choice of remaining 8-bit
  and 4-bit versions. Show size, free space and the tradeoff between lower
  memory use and image quality. Omit download details for a local conversion.
  Keep any required restart consent.
- **Other models on this Mac** groups unrelated cache entries under
  **Not used by Resut**. The all-apps cache total stays in Storage settings.
- Verification keeps the prompt editable. A slow check shows progress and
  Cancel. A failed or cancelled check offers a retry. Returning to Studio
  or pressing Command-R in Models rechecks availability. Loading and unloading
  keep the model ready. Hold the model and version through creation, then
  announce any fallback or offer Models if none remain.
- If an older Engine cannot report shared files and no model is ready,
  show **Update the Engine** and **Open Settings…** in the main window.

See [S13 scenes](docs/validation/S13-cached-models.md) for both appearances.
The [S12 scenes](docs/validation/S12-new-models.md) still cover FLUX 3 generation.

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
