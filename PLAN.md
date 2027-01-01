# Plan — Resut Studio

[Requirements](docs/requirements/Resut_Studio_Requirements.md) · [Roles and review](AGENTS.md) · [Design](DESIGN.md) · [Changelog](CHANGELOG.md)

## Current state

Studio 0.7.0 works with the native Swift Engine 0.7 and has the new Engine and models panel.
Core tests, all 20 interface tests and a check with the real Engine and five models passed.
The repository is public.

**Next:** the tag `v0.7.0` and the release page, after the Engine's. Both need the owner's approval.

## Open items

1. **VoiceOver:** labels and order are tested automatically. Nobody has listened to the whole app yet.
2. **Editing, reference images and LoRA (S7)** wait for an Engine that offers them.
3. **Memory preview:** Studio shows the Engine's estimate for square images. The Engine decides
   when the job is submitted. An exact preview needs an Engine addition.

## Milestones

| ID | Result | Date |
|---|---|---|
| S1, S2 | First image, then the complete generation client | 2026-12-14 |
| S3, S5 | Signed Engine downloads and a self-updater. Retired: both projects are source only | 2026-12-15/18 |
| S4 | Work with an Engine you build yourself | 2026-12-18 |
| S6 | [Accessibility, interface tests and source release](docs/validation/S6-qualification.md) | 2026-12-18 |
| S8, S9 | Prompt history and model management | 2026-12-19 |
| S10 | [New main window](docs/validation/S10-main-window.md) | 2026-12-19 |
| S11 | [QHD sizes](docs/validation/S11-qhd.md) | 2026-12-19 |
| S12–S14 | FLUX 3, cached models, model information | 2026-12-20 |
| S15–S17 | Qwen-Image-2.1 and Turbo, full models only | 2026-12-29 |
| S18 | Engine 0.7 in Swift | 2027-01-01 |
| S19 | [Engine and models panel](DESIGN.md#s19-engine-and-models-panel) | 2027-01-01 |

Technical decisions are in [docs/adr](docs/adr/). [The full plan up to 0.7.0](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/PLAN.md)
keeps the assignments, decisions and candidate commits.
