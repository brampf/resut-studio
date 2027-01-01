# AGENTS.md — Resut Studio

The Mac app for [Resut Engine](https://github.com/brampf/resut-engine). SwiftUI, no outside packages. It controls the Engine
only through the public `resut` command and its JSON formats.

## Read only what your task needs

| Task | Read |
|---|---|
| Any | This file and [PLAN.md](PLAN.md): current state and open items |
| Interface | [DESIGN.md](DESIGN.md) |
| Starting, calling and checking the Engine | [0006](docs/adr/0006-engine-connection.md), [0001](docs/adr/0001-cli-process-and-job-watch.md), [0003](docs/adr/0003-generation-recovery-and-reproduction.md) |
| Models and downloads | [0009](docs/adr/0009-models.md) |
| Tests and screenshots | [Testing](docs/testing.md) |
| User documentation | [docs/README.md](docs/README.md) |
| Scope or acceptance | The matching IDs in the [requirements](docs/requirements/Resut_Studio_Requirements.md). Search for the ID, the file is long |
| How we work together | [Development process](https://github.com/brampf/resut-engine/blob/main/docs/development-process.md) |

These files describe the app as it is. Older designs and test records are only in Git. If documents disagree, the order
is: requirements, design and decisions, this file, everything else. Report the contradiction.

## Code map

| Path | Contents |
|---|---|
| `macOS/Core` | Everything without an interface: Engine calls, formats, history, sizes, downloads |
| `macOS/Studio` | The app's windows and views |
| `macOS/CoreTests`, `macOS/UITests` | Tests |
| `macOS/MockCLI` | A stand-in for the Engine, used by tests and screenshots |
| `tests/fixtures/engine/v1` | Copies of the Engine's public formats, with origin and checksums |
| `tools` | Review scenes, icon drawing, checks with real files |

## Build and test

The [build and test commands](docs/install.md#build-and-test) need neither the Engine nor a model. Output goes to `build/`.
The **interface tests take over mouse and keyboard** for about five minutes. Ask the person at the Mac first, and run them once
at the end. Use [screenshots](docs/testing.md#screenshots) in between.

## Roles

One role per session. Nobody approves their own work.

| Role | Does | Does not |
|---|---|---|
| Implementer | Writes the app, tests and documentation | Open the Engine's source, research files or the source of other image apps |
| Reviewer | Checks a candidate against requirement IDs and the design, and reports findings | Edit product code |
| Owner | Decides on requirements, design, merges, pushes, tags and releases | |

Add one short line per milestone to [sessions.md](docs/provenance/sessions.md). Include date, role, commit, inputs and any
exposure to restricted material. For each outside source, give its revision and access date. Include full hashes only for handovers.

## Rules

- **Only the public command line.** No Engine library, no direct socket, no reading of its private files. No dependency on Benchmark.
- **Native and small.** SwiftUI and Apple's frameworks only. MIT for original work. English everywhere.
- **Names:** `Resut Studio.app`, `de.brampf.resut.studio`.
- **Source only.** No app downloads, signing keys or updater. Studio never downloads, builds or updates the Engine.
- **Licenses stay visible.** Never hide or accept a model's terms for the user.
- **The user's Mac.** Do not change system settings, the model cache or a running Engine to make a test pass. No weights in Git.
- **Honest reports.** Never claim a check or measurement that did not happen.
- **Privacy.** This repository is public. Files, commits and pull requests contain no personal details, absolute local
  paths, host names, device identifiers, credentials or settings of local tools. Chip, memory and macOS version
  are fine. Check every change for this before you commit.

## Deliver

1. Work on a branch: `m/<ID>-short-name` for milestones, `spike/<name>` for experiments.
2. Add real regression tests. Run `git diff --check`.
3. Update PLAN, CHANGELOG and the affected pages. Documentation describes what **is**. History belongs in the changelog and in Git.
4. Name the commit, the checks you ran and the ones you did not. Then ask for a review.
5. Merging, pushing, tags and releases need the owner's approval.
