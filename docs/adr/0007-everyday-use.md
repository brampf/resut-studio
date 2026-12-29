# 0007 Prompt history, size presets and PNG drag-out

Requirements UI-003, UI-005, UI-007, UI-011 to UI-013 and NFR-005.

- Each finished image records its date, job ID, prompt, submitted settings
  and a bounded preview in the newest 200 entries. The owner-only JSON file
  lives beside the session folder and follows the app’s bundle identifier or
  isolated profile. Atomic replacement adds and deletes previews with their
  entries. Revision 1 prompts still load and remain in the Earlier group.
  Studio keeps unreadable or newer files in place and reports the error.
  Selecting a sidebar entry restores settings without generating and uses the
  verified public job export for the full image. If the job was pruned, the
  saved preview remains usable.
- Presets start from a table of familiar sizes. Each axis is adjusted to the
  nearest legal multiple within the model’s bounds. The Aspect ratio and size
  popover groups ratios, size steps and actual dimensions. Changing the ratio
  preserves the size step if available or chooses the closest pixel area.
  Preset selection ends dimension editing before writing both fields.
  The size advisory alerts users to likely Engine refusal.
- AppKit promises a PNG to the drop target and writes it through the same
  verified save operation used by Save PNG. Both suggested filenames use the
  submitted prompt, with a generic prefix when it yields no usable characters.
  The output digest supplies the suffix.
