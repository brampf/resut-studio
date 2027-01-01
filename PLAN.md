# Plan — Resut Studio

[Requirements](docs/requirements/Resut_Studio_Requirements.md) · [Roles and review](AGENTS.md) · [Design](DESIGN.md) · [Changelog](CHANGELOG.md)

## Current state

Studio 0.7.0 works with the native Swift Engine 0.7 and has the new Engine and models panel.
Core tests, all 20 interface tests and a check with the real Engine and five models passed.
The repository is public.

The release is [`v0.7.0`](https://github.com/brampf/resut-studio/releases/tag/v0.7.0). Changes since then
are in the [changelog](CHANGELOG.md). Before the next release: run the interface tests and take new README pictures,
because the current ones still show times and the old toolbar.

## Open items

1. **VoiceOver:** tests check labels, Tab access to the prompt and the visual order of model rows. Check the reading order by ear.
2. **Editing, reference images and LoRA (S7)** wait for an Engine that offers them.
3. **Memory preview:** Studio warns with the Engine's estimate for the longest description. The Engine decides
   when the job is submitted. An exact preview for your own description needs an Engine addition.

## Milestones

| Result | Date |
|---|---|
| First image, generation client, work with an Engine you build yourself | 2026-12-14/18 |
| Accessibility, interface tests and source release | 2026-12-18 |
| History, model management, new main window, sizes up to QHD | 2026-12-19 |
| FLUX 3, shared Hugging Face cache, model information | 2026-12-20 |
| Qwen-Image-2.1 and Turbo, full models only | 2026-12-29 |
| Engine 0.7 in Swift, [Engine and models panel](DESIGN.md#engine-and-models-panel) | 2027-01-01 |

Signed Engine downloads and a self-updater were built early and removed again. Both projects are source only.

[The full plan up to 0.7.0](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/PLAN.md)
keeps the assignments, decisions and candidate commits.
