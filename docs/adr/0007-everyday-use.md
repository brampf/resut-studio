# 0007 Prompt history, size presets and PNG drag-out

Requirements UI-003, UI-005, UI-007, UI-011 to UI-013 and NFR-005.

- The accepted queued event records the submitted prompt, model revision and
  form settings. Blank steps or guidance remain Engine defaults on recall.
  An unlocked seed is stored for reference and ignored when matching entries.
  The newest 200 entries live in a versioned, owner-only JSON file beside
  the session directory. The root follows the app bundle identifier or the
  isolated review profile. An atomic replacement publishes each change.
  A history file Studio cannot read stays in place and Studio reports the error.
- Presets start from a table of familiar sizes. Each axis is adjusted to the
  nearest legal multiple within the model's bounds. Separate Aspect ratio and
  Size pickers show the available ratios and actual dimensions. Changing the
  ratio preserves the size step if available or chooses the closest pixel
  area. The Size picker shows Custom and stays disabled for typed dimensions
  that match no preset. Preset selection ends dimension editing before writing
  both fields. The size advisory alerts users to likely Engine refusal.
- AppKit promises a PNG to the drop target and writes it through the same
  verified save operation used by Save PNG. Both suggested filenames use the
  submitted prompt, with a generic prefix when it yields no usable characters.
  The output digest supplies the suffix.
