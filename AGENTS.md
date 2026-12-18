# AGENTS.md — Resut Studio

## Start here

- What this is: [README.md](README.md).
- Requirements baseline (authoritative, stable IDs): [docs/requirements/Resut_Studio_Requirements.md](docs/requirements/Resut_Studio_Requirements.md).
- Open milestones, owners and the exact next action: `PLAN.md` (created when the first milestone is agreed; none open yet).
- Provenance and license records: `docs/provenance/` (created by the first milestone that needs them; follow the Engine's published clean-room process).

Resut Studio builds on the Resut Engine only through the Engine's public CLI and
machine-readable schemas (UI-001). It has no library or
IPC access to Engine internals, no Benchmark dependency (UI-006), and does not copy or
edit Engine requirements; it references them by revision.

## Roles

| Role | Who | Does | Does not |
|---|---|---|---|
| Implementer / tester | Codex implementation session | Implements milestones, writes and runs native tests, explores real behavior, commits on the milestone branch, updates PLAN.md status, README and CHANGELOG. | Read the research corpus or third-party target source; approve its own milestone. |
| Researcher / specifier | Codex research session (separate, isolated context) | Clean-room research (GOV-001/002): reads permitted sources, runs reference implementations as black boxes, writes **sanitized** specs and fixtures into `docs/specs/` and `tests/fixtures/`, records provenance. | Write product code; pass expressive code, line-by-line pseudocode, source screenshots or copied comments to implementers. |
| Milestone reviewer | Claude session | Independent review of each milestone candidate against requirement IDs and acceptance; reviews research handoffs for sanitization. | Implement the milestone it reviews. |
| Decision owner | The user | Approves confirmed-requirement changes, G0, frozen tolerances (G3), publication, releases, keys. | — |

A session holds exactly one role. Never reuse an implementation session for research
or vice versa. The research corpus (third-party source checkouts, notes that quote
source) lives outside every repository in a local research workspace and is never
committed here. Text cannot enforce this isolation: each session records in
`docs/provenance/sessions.md` its role, inputs it actually read and handoff hashes,
and flags any accidental exposure (GOV-002: a compromised process is not labelled
clean-room).

## Project rules

- English for all artifacts, code, UI and docs. MIT for original code (LICENSE).
- Names: app `Resut Studio.app`, bundle identifier `de.brampf.resut.studio`.
  Never invent other owners, bundle IDs, signing identities or keys.
- SwiftUI, native macOS. No tensor runtime, no Python.
- No model weights, tokens or large fixtures in Git. Small deterministic fixtures go
  in `tests/fixtures/`; large/raw evidence in ignored `artifacts/` with a provenance
  note; model downloads use the user's normal Hugging Face cache, never implicit.
- Generated output goes to ignored `build/` (Cargo target via `CARGO_TARGET_DIR=build/target`
  once a workspace exists). Spike code lives in `drafts/<gate>/`; production code must
  never depend on `drafts/`.
- The Engine is source-only (user, 2026-12-18): Studio never downloads, builds, installs
  or updates it. For any Studio updater, never weaken Gatekeeper, strip quarantine or add hash-only fallbacks.
- Never change system settings, permissions or global config to make a test pass.
- Do not publish, make repositories public, create tags/releases or generate signing
  keys without explicit user authorization.
- These repositories are public-release material. Tracked files (above all README and
  project documentation), commit messages and PRs never contain personal information
  or anything identifying the user's specific machine or local environment: absolute
  local paths, home or user names, workspace location, host names, serial numbers or
  device identifiers, local accounts, tool or agent configuration, credentials.
  Describing the reference hardware setup in general (chip, memory, OS version) is
  fine, and so is the configured git author identity. Use repository-relative paths
  and `$RESUT_GPU_LOCK`, and describe workspace-only material (logs, research) without
  its location. Before every commit, check the changed README and documentation for
  such references and remove them.
- Never relax a frozen tolerance, substitute a model, fabricate a measurement or claim a
  check ran on hardware it did not run on (requirements §15).

## Verify and deliver

- No product code exists yet. The first implementation milestone creates the Xcode
  project (or SwiftPM package) with a mock-CLI fixture and real tests; do not add
  placeholder tests. Build products go to `build/` (`-derivedDataPath build/DerivedData`).
- Expected commands once the project exists (keep README in sync): focused
  `xcodebuild test -only-testing:<target/class>`; full suite `xcodebuild test` for all
  test plans including the small UI suite. UI and lifecycle claims need observation
  in the running app; a build or mock alone does not establish them.
- Work happens on a branch per milestone (`m/<ID>-short-name`, spikes `spike/<gate>`).
  Commit each coherent, checked slice with tests and docs. Pushing the milestone branch
  to the private `origin` is allowed for backup.
- A milestone is **ready for review** when its acceptance checks pass: set its PLAN.md
  status to `review`, name the candidate commit, the checks run (with tier) and known
  limits. Claude reviews; blocking findings go back to the same Codex implementation
  context; merge to `main` only after the review passes and the full suite ran on the
  candidate.
- Spike results are findings, not features: write them to `docs/validation/<gate>-*.md`
  with commands, versions, observed results and the go/no-go recommendation.
