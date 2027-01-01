# 0009 Models, downloads and removal

Requirements UI-014–016, NFR-005, REL-013. Covers 0008 to 0010 of the earlier numbering.

## What is ready

- **Only the Engine decides** whether a model can be used. File sizes, folders or a download plan never prove it.
- Studio asks at launch, when it becomes active and on Refresh, in one shared check. With the Engine stopped it uses
  `model list --events jsonl`, so the check shows progress and can be cancelled. With the Engine running it uses `capabilities --json`.
- `available`, `loading`, `resident` and `unloading` count as **Ready** only for a usable full model (BF16).
  With only 8-bit or 4-bit copies, the full model is missing. The chosen model stays selected during a check.
  Before each job the exact model and limits are checked again.

## Downloads

- Studio first asks the Engine for an offline plan. After approval, Studio requests the same repository,
  revision and precision. It checks the returned model identity and precision but does not compare file lists or byte counts.
- Cancel sends an interrupt and keeps reading until the command ends. The next attempt continues where it stopped.
- A download continues when the panel is closed.
- For changes that require a restart, **Stop and Continue** is disabled while the Engine is busy.
  Studio checks again before stopping. If the check fails, the user must try again. Studio restarts the Engine after the change.
- FLUX 3 and Qwen cannot be downloaded through Studio. It shows the link to the terms and a command for the pinned version, and
  never runs text from an error message.

## Repair and removal

- If a file is missing, Studio offers to download it. If a wrong file is in the way, the user must move the model to the Trash first.
  Studio finds out by checking the named path, not by reading the message's text.
- Moving a model to the Trash affects its folder in the shared cache. Studio checks the folder again immediately before and
  leaves files shared with other models. It cannot know whether another app is using them, so it warns.

## Sizes and time

- Before the Engine reports limits, Qwen uses its known limits. Other presets stop at 1024 pixels per side.
  For those other models, the form checks only that each side is a positive multiple of 16.
  Before submission, Studio checks both sides and the total pixel count against the running Engine’s limits.
- When a saved size does not fit a new model's grid, Studio rounds it and says so. History entries are never changed.
- Time left is estimated only from finished drawing steps of the current job.
