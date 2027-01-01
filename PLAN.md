# PLAN — Resut Studio

Requirements: [docs/requirements/Resut_Studio_Requirements.md](docs/requirements/Resut_Studio_Requirements.md).
Roles and review flow: [AGENTS.md](AGENTS.md). Engine interface baseline:
`brampf/resut-engine` 0.6.0 candidate at `4438be3`, with CLI, IPC and discovery
revision 1 and unchanged [public schema hashes](tests/fixtures/engine/v1/SOURCE.md)
from the 0.4.0 baseline at `6d1c2ea`.
S11 used P4 at `bf39ec3` with its public `schemas/v1` and
fixtures. S9 used the release’s public model management CLI at `5915b77`.
Earlier milestones used the G10 part A baseline `af6d603`.
Studio uses only that public interface.
(The plan was first written against G6, commit `c5b8643` before the history
rewrite, `9330b49` after it.)

Status values: `todo` · `in-progress` · `review` (candidate named, Claude reviews) ·
`needs-user` (decision pending) · `done` · `blocked` (reason).

**Plan status:** approved by the user on 2026-12-14 ("Resume Studio", decision U0),
after the Benchmark core (M1–M12) and the Engine optimization milestones (G7–G8) closed.
The user decisions at the end only block the milestones named there.

**Engine changes since the first draft (G7–G8), binding for S1 onward:**
- Capabilities report `admissible_max_square` per model next to the registered
  limits (Engine decision D1, G7a). It reflects the running daemon's budget and
  residency. S11 also honors the optional hard pixel cap. Studio marks otherwise
  valid sizes above the admissible square area as a memory advisory and handles
  `resource_refused` as a normal outcome. E1 stays an optional improvement.
- E4 allowed a store to hold multiple precisions in Engine 0.3 and 0.4: BF16
  (`reference`/`bf16`), 8-bit (`optimized`/`u8`) and 4-bit (`optimized`/`u4`).
  S16 uses the profile and limits supplied for BF16 and lists private files
  for removal. Engine 0.5.0 retires reduced-precision creation and generation.
  Choosing a store stays the advanced environment setting.
- Optional build variants (Minimal, Standard, Observable, Research) and the read-only
  `resut-mcp` exist. Studio needs neither; essential job events exist in every build.

**Engine is source-only (user, 2026-12-18), binding from now on:** the Engine ships no
binaries. Users build it and select its `resut` executable in Studio's Settings. Studio
does not download, install, verify or update the Engine (requirements REL-013, UI-009).

**Studio is source-only too (user, 2026-12-18):** releases are a tag and notes, and users
build the app with Xcode. There is no app download, updater or signing key.

## Milestones at a glance

| ID | Outcome | Depends on | Status |
|---|---|---|---|
| S1 | Usable app: generate an image with the real Engine CLI/daemon and see and save it | Plan approval (U0, given 2026-12-14) | `done` |
| S2 | Complete P0 generation client: progress, metrics, provenance, every error, accessibility | S1; E1 for size preflight (optional) | `done` |
| S3 | Verify Engine release metadata against signed fixtures (installer core, no network) | S1; Engine follow-up E2 (done 2026-12-15) | `retired` (done 2026-12-15; unused since the source-only decision, S4 removes it) |
| S4 | Work with a source-built Engine: first-run guidance, remove the unused release verification | S2; Engine G10 part A (done 2026-12-18) | `done` (2026-12-18) |
| S5 | Studio release pipeline and Sparkle self-update | | `retired` (user, 2026-12-18: source only) |
| S6 | Qualification and source release: the single final UI-test and accessibility pass, clean source build, hardware/OS matrix, notices, docs, CI (G9, G10) | S2, S4 | `done` (2026-12-18) |
| S7 | P1 capability controls (editing, multi-reference, LoRA) | Engine advertises them; approved P0 | `blocked` (Engine) |
| S8 | Everyday use: prompt history, size presets, dragging the image out | S6 | `done` (2026-12-19) |
| S9 | Model manager: disk use, supported models, download by link, precision, removal | S8; Engine E4 | `done` (2026-12-19) |
| S10 | Interface redesign | S9 | `done` (2026-12-19) |
| S11 | QHD presets, pixel cap and Z-Image quality note | S10; Engine P4 | `done` |
| S12 | New image models and local FLUX 3 import | S11, Engine N4 | `done` |
| S13 | Cached models just work | S12, Engine E5 | `done` (2026-12-20) |
| S14 | Model information | S13 | `done` (2026-12-20) |
| S15 | Qwen-Image-2.1 and Engine 0.4 compatibility | S14, Engine revision 1 | `done` (2026-12-29) |
| S16 | Full models only | S15 | `done` (2026-12-29) |
| S17 | Qwen-Image-2.1 Turbo | S16, Engine T1 and P7 | `done` (2026-12-29) |
| S18 | Engine 0.7 (native Swift) compatibility | S17, Engine SW7 | `done` (merged 2027-01-01: core tests passed; engine journey, five cached models with Engine `585a329` and all 19 interface tests passed; VoiceOver listening not run) |
| S19 | Engine and models panel, one-page Settings | S18, [DESIGN.md](DESIGN.md#s19-engine-and-models-panel) | `done` (merged 2027-01-01: candidate `302e1d1`; core tests and all 20 interface tests passed there; engine journey and five cached models with Engine `585a329` passed at `064b8c1`; VoiceOver listening not run) |

Each milestone is implemented by a Codex **implementation** session on its own branch
and closed by a Claude review before merge (AGENTS.md). The implementer makes the
technical choices inside a milestone and records them as short ADRs in `docs/adr/`.
Only changes to confirmed requirements, scope or identity go to the user. Studio
implements no third-party algorithm, so S1–S6 need no research role. Every session
still records its role and the inputs it read in `docs/provenance/sessions.md`
(GOV-001). Any check that runs real models holds the shared GPU lock
(`lockf -k "$RESUT_GPU_LOCK" <command>`) on the reference Mac.

## How Studio finds and starts the Engine

Studio builds only on the Engine's public CLI and its schemas (UI-001, REL-003). It never links Engine code, never opens the socket directly and never
reads the Engine's private store.

1. **Find.** Studio uses the CLI path the user configured in Settings (REL-013). Without
   one, it shows first-run instructions that point to the Engine's source build. It does
   not search `PATH`: GUI apps do not inherit the shell's `PATH`, and a guessed binary is
   a trust problem.
2. **Check.** Before submitting any work, Studio runs `resut --version --json` (build
   identity) and `resut capabilities --json`, and checks them against its declared range.
   Studio supports Engine `>=0.3.0, <0.7.0`, CLI revision 1 and discovery revision 1
   (ADR 0001). If either is out of range, Studio reports the Engine as incompatible and
   names both versions (UI-002). Builds with `dirty: true` are accepted for development
   but marked as such.
3. **Start and stop.** Only an explicit user action runs `resut start --json` or
   `resut stop --json` (UI-002, ADR 0008: only `start` launches the daemon). `status --json`
   drives the daemon indicator. Quitting Studio never stops the daemon, because other
   clients may use it. Stop asks for confirmation when other jobs are queued or running.
4. **Run.** Every call is an argument array through `Process` with no shell. Studio parses
   stdout as JSON or JSONL and branches on stable error codes and exit codes (ADR 0001).
   Request files are written to Studio's private temporary directory. Studio applies a
   client-side timeout only to its own child process, never to the daemon or the job:
   a disconnect never cancels admitted work (ADR 0003).
5. **Environment.** CLI children inherit the normal per-user defaults. An advanced
   setting allows only `RESUT_MODEL_STORE_ROOT`, `RESUT_DATA_ROOT`, `RESUT_RUNTIME_ROOT`
   and `RESUT_MEMORY_BUDGET_BYTES` (absolute paths or an integer). Studio also sets
   `HF_HUB_CACHE` to match its cache scan. Studio applies these settings
   identically to every invocation, so all calls reach the same daemon. Development
   needs this setting to use the verified store on the reference Mac. Users can
   choose a custom memory budget here.
6. **Artifacts.** Studio takes the artifact ID from the result. It exports the image with
   `resut artifact export ID --directory <Studio session dir> --json` into
   `~/Library/Application Support/de.brampf.resut.studio/session/` and shows that copy
   after checking its SHA-256 and size against the result. "Save PNG" copies the staged
   file to a location the user picks, and never touches the Engine artifact (UI-005).
7. **Update.** The user updates the Engine by building a newer version and, if its
   location changes, selecting the new path. Studio checks the version again (step 2).
   The build files stay together. If a running daemon reports a different build,
   Studio shows both identities and keeps status and compatible generation available.
   The user can stop and start the daemon to use the selected build.
   See [ADR 0006](docs/adr/0006-source-engine-builds.md).

## Decision: geometry and memory limits

Capabilities advertise each model’s width and height ranges and can include
a hard `max_image_area` in pixels. Engine P4 advertises 256–2560 in increments
of 16 for Klein and Z-Image, with a 4,194,304-pixel cap. Studio uses live
geometry for presets, custom sizes and history restoration. Older Engine
responses can omit the cap.

The Engine also reports `admissible_max_square`. Studio uses the BF16
estimate under the Engine’s current memory plan as an advisory and
handles `resource_refused` as a normal outcome. At the default 48 GiB budget,
P4 reports 2048 for Klein BF16 and 2000 for Z-Image BF16. The Engine checks
the actual rectangle and memory plan at submission, and re-plans at FIFO
dispatch. E1 remains an optional preflight improvement.

## Proposed Engine follow-ups (not edited here; for the Engine plan)

These are proposals only, and they wait with Studio: none is scheduled before Studio
resumes. Each needs the user's approval and an Engine milestone. Studio
does not depend on Engine internals for any of them.

- **E1. Admission preflight (additive, small).** Add a read-only CLI command, for example
  `resut admission check --request FILE --json`, that runs today's admission plan without
  creating a job. It returns admissible yes/no and the estimated peak. It also returns the
  effective budget and whether the other model would be retained or unloaded, in the
  same units as the existing result fields. It returns `resource_refused` context when
  the request does not fit. Also report the effective memory budget in `status --json`.
  Without it, a client cannot show the budget. Before 1.0, a new command or member
  follows ADR 0004 (minor bump, schema plus fixtures). Close the item in the Engine's
  "After G6" list as "clients handle refusal; preflight added".
- **E2. First installable release contract** (done 2026-12-15, retired 2026-12-18 by the
  source-only decision). Studio needed:
  - a packaged native arm64 archive per variant (REL-007);
  - a signed release manifest schema with verification fixtures (REL-009): valid
    packages plus tampered package, substituted manifest, wrong key, wrong repository,
    wrong product, missing signature, unsupported platform and digest mismatch;
  - compatibility and freshness fields (REL-012);
  - the managed install layout and launcher contract, i.e. the `versions/` and `current`
    rules of ADR 0002 frozen (REL-013);
  - a documented lifecycle for drain, lock, activation and health (REL-014).

  Studio needs the fixtures and the public key format first. A real signed release
  comes later, for S4.
- **E3. Exporting into a client-owned directory.** S1 assumes that
  `artifact export --directory` accepts a user-owned absolute directory under Studio's
  Application Support (ADR 0002 restricts daemon file operations to configured roots).
  If S1 shows that export refuses it, file an Engine follow-up to make an
  explicitly passed directory an authorized export root. Approved on 2026-12-14.
  Engine E3 merged in `66a060d`. The published command verifies the PNG and
  creates it exclusively inside an existing caller-owned directory reached
  through a physical absolute path.

## Technical decisions (recorded so they are not re-asked)

- **Project form:** an Xcode app project under `macOS/` (requirements §13 layout), with a
  core framework target without UI code, plus its unit-test target. Tests use a mock CLI executable built
  as a separate test-helper target, which replays the vendored Engine fixtures. It uses no
  Python and no shell scripts (ARC-002: builds without sibling checkouts).
- **Contract pinning:** keep the public schemas and conformance examples
  in `tests/fixtures/engine/v1/`, with a `SOURCE.md` recording each origin and the
  SHA-256 of each file. Tests decode every labelled fixture with Studio's Codable types
  and compare against `valid`. Studio rejects non-object JSON and unknown revisions.
  Updating the copy is a deliberate commit.
- **Deployment target:** macOS 27, arm64 only (derived default; OD-02 is settled by S6
  testing).
- **No App Sandbox:** Studio must execute a user-chosen external binary and reach the
  per-user Unix socket through it. The sandbox forbids both. Users build Studio
  themselves with Xcode's local ad-hoc signing.
- **UI verification:** there are no automated UI or accessibility tests before S6.
  Automated tests cover the core framework and its non-UI logic (CLI parsing, state,
  errors, persistence) against the mock CLI. Each milestone also delivers a few
  screenshots of the relevant UI states in its `docs/validation/` note. Claude reviews
  from those screenshots plus the unit tests. Accessibility is still built as UI-007
  asks (standard controls, labels, focus and VoiceOver order). Until S6 it is checked
  by screenshot or manual review only. S6 adds the one UI-test target and runs it as
  few times as possible, with a manual accessibility check where automation is
  unreliable. Reason: the user's preference. UI tests are slow and brittle,
  especially for accessibility.
- **Generation flow:** S1 uses `generate --request FILE --events jsonl`. The first
  `queued` event carries the job ID used for `job cancel ID --json`. If the stream
  breaks, Studio resumes with `job wait ID --events jsonl` (ADR 0001). Studio runs one
  job at a time, with no client-side queue (UI-006: no orchestration).
- **Seed:** a random 64-bit seed per generation, shown as 16 hex digits. The user can
  lock it or type it.
- **Studio data:** preferences in `UserDefaults`. Session images are staged in Studio's
  own Application Support folder. Studio clears the previous session's staging at launch
  and never deletes user exports (DAT-003). The staging is bounded to the last few
  outputs.
- **Dependencies:** none beyond Apple frameworks.

## S1 — First image through the real Engine

- **Status:** done (merged 2026-12-14) · **Candidate:** `8ab2a00` · **Role:** Codex implementation session · **Branch:** `m/s1-first-image`
- **Outcome:** Resut Studio starts and finds a configured `resut` CLI, checks its version
  and capabilities, and starts the daemon on request. It generates an image with
  FLUX.2 Klein 4B or Z-Image-Turbo, shows progress, can cancel, previews the PNG and
  saves it. This is the first usable app.
- **Do:**
  - Create the Xcode project (`Resut Studio.app`, `de.brampf.resut.studio`, arm64,
    macOS 27), the core module, unit tests and the mock-CLI helper. No UI test target
    (see UI verification). Build products go to `build/`. Add README build and test commands.
  - Vendor the Engine contracts (see Technical decisions). Add Codable types for build
    identity, capabilities, daemon status, generation request, job event, generation
    result, structured error and IPC responses for `artifact`/`job`. Add fixture tests.
  - Add an Engine connection: CLI path setting with validation, allowlisted environment
    overrides, version/capabilities check and range check, plus status, start and stop.
  - Add a generation view. Model picker and size come from capabilities (steps and
    guidance only where the selected model advertises a range); add prompt and seed.
    Add Generate and Cancel, a progress stage/step display and a terminal state.
    Use the same job path for both models, with no model-specific branches (ARC-003).
  - Export the artifact into the session directory, verify its digest, preview it and
    "Save PNG…" through the standard save panel.
  - Show a visible error for each failure class that S1 can hit: no CLI, incompatible
    version, daemon unavailable, `resource_refused`, `cancelled`, `failed`. Full error
    mapping is S2.
- **Acceptance:**
  - Unit and contract tests pass. Every vendored fixture decodes or is rejected as
    labelled. Against the mock CLI: discovery, start, generate with events, cancel and
    the S1 errors.
  - `xcodebuild test` passes for the core and unit-test targets.
  - **Real-Engine journey (reference Mac, GPU lock, observed in the running app):** use
    a release `resut` from Engine `66a060d` or later, with the verified store selected
    through the advanced environment setting. Run: fresh launch without a configured CLI
    shows instructions → configure the CLI → Start → generate the pear prompt at 256²
    with FLUX and then Z-Image → both previews appear → cancel one running job → save one
    PNG. The saved bytes match the result's SHA-256. The process tree shows only Studio,
    `resut` children and `resutd` (no Python).
  - A 2048² request at the default budget shows the refusal message rather than a
    generic error.
  - The implementer records commands and the Engine build identity in
    `docs/validation/S1-first-image.md`, plus a few screenshots: first-run
    instructions, the connected idle view, a run in progress, a finished preview, the
    refusal message and an error state. Claude reviews the UI from these screenshots.
- **Stop:** if `artifact export` refuses Studio's directory, stop and report (E3). Do not
  read `objects/` directly. Model import and download UI, installer and updater, and
  metrics panels are out of scope. Any change to Engine contracts goes back to the user
  as an Engine follow-up.

- **Checks (2026-12-14):** the Debug app opened with an empty profile and all four
  Settings override fields accepted typed input through AX-focused controls.
  All 17 CPU tests passed again, covering 96 labelled cases across 36 pinned
  files. Earlier Debug and Release builds verified the embedded core framework's
  `@rpath` install name. The prior
  opt-in GPU core test against Engine `66a060d` passed both 256² generations with JSONL
  progress and verified PNG export and save, the 2048² default-budget refusal,
  running-job cancellation, and daemon stop.
- **Review limits:** the GPU run used the Standard release CLI and BF16 store.
  Claude owns the in-app journey, process tree observation and screenshots.
  See [S1 validation](docs/validation/S1-first-image.md).

- **Claude review (2026-12-14): approved and merged** at candidate `8ab2a00`
  (branch tip `d6580ff`). Two blocking findings were returned and fixed during
  review: the app did not launch (the core framework had no `@rpath` install name,
  fixed in `b4fff2f`), and the Settings "Advanced environment" disclosure never
  expanded with accessibility presses or real clicks (replaced by an always-visible
  section in `8ab2a00`). The reviewer re-ran `xcodebuild test` on the candidate (17
  passed, the opt-in real-Engine test skipped) and drove the Debug app on the
  reference Mac under the GPU lock with the Engine `66a060d` release CLI, the BF16
  store and isolated data and runtime roots: first-run instructions; Settings and
  Start; FLUX.2 Klein 4B and Z-Image-Turbo pears at 256² with live stage and step
  progress; the exported FLUX PNG in Studio's private (0700) session directory
  matched the Engine's recorded SHA-256 and size; cancel of a running 1024² job
  showed "Generation cancelled"; a 2048² request showed the size warning and the
  resource-refusal message; a missing CLI path showed a Settings error and was not
  saved; Stop returned the daemon to stopped. The process tree during generation was
  Studio, one `resut` child and `resutd`, with no Python. See the screenshots in
  [S1 validation](docs/validation/S1-first-image.md#reviewer-journey-result).
- **Review limits:** the saved-PNG hash was not compared: Save PNG… wrote the file
  through the standard save panel into a folder the reviewer's shell may not read;
  the saved bytes come from the same verified export path. The error-state screenshot
  shows local paths and is described rather than committed. The disclosure's root
  cause was not diagnosed; the replacement is plain native layout.
- **Non-blocking notes for S2:** a Settings error stays visible after the field is
  corrected until the next Apply; consider making the save panel's default name and
  extension behaviour explicit in the S2 save flow tests.

## S2 — Complete P0 generation client

- **Status:** done (merged 2026-12-14) · **Candidate:** `340bbea` · **Role:** Codex implementation session · **Branch:** `m/s2-generation-client`
- **Outcome:** Studio meets UI-002..UI-007 and DAT-003 for P0 generation. It shows
  honest status and metrics, gives reproducible provenance and handles every documented
  outcome. It is built for keyboard and VoiceOver use; that is checked manually here and tested in S6.
- **Do:**
  - Status (UI-004): queued, running and terminal; stage/step progress; elapsed time;
    the result measurements with `unavailable` and `estimated` labelled as such. A
    Minimal-variant fixture with absent telemetry still works.
  - Provenance (UI-005): effective settings from the result. "Copy request JSON" and
    "Copy CLI invocation" reproduce the job. The last successful output is retained for
    the session.
  - Errors: map every structured error code and exit code (ADR 0001) to an actionable
    message. Retry is offered only when `retryable` is true, and never automatically
    after a broken submission acknowledgement. Implement the 2048 memory-refusal
    handling for the S2 Engine baseline. If E1 has landed, add the preflight indicator.
  - Daemon interplay: Studio reflects jobs and daemon state changed by other CLI clients
    and recovers from a daemon restart (orphaned job shown as `interrupted`).
  - Accessibility (UI-007): standard controls, labels, focus order and a keyboard-only
    basic workflow.
  - Data (DAT-003): migration of a preferences revision, bounded staging, and disk-full
    handling on save and export.
- **Acceptance:**
  - Core tests cover every error fixture, event ordering, stream break and resume,
    and missing telemetry.
  - A fake long job from the mock CLI runs off the main actor and keeps delivering
    state updates (core test).
  - Real-Engine journey on the reference Mac: generate both models; copy the CLI
    invocation and run it in Terminal to the same PNG SHA-256 (same seed and build);
    restart the daemon mid-job and observe `interrupted`; trigger and read the 2048
    refusal.
  - Screenshots in `docs/validation/S2-generation-client.md`: status with metrics,
    unavailable telemetry, provenance and copy actions, each error class, and
    the focus ring along the keyboard-only workflow. The implementer adds a short
    written note on a manual VoiceOver walk-through. Automated UI and accessibility
    tests wait for S6.
- **Stop:** no gallery, history database, comparison or benchmark UI (UI-006). No
  automatic resubmission.

- **CPU core tier:** full `xcodebuild test` passed with 25 CPU tests, zero
  failures and the separately run opt-in GPU test skipped. Coverage includes
  all structured errors, exit fallback, event ordering, lost acknowledgement,
  recovery, Minimal telemetry, the long mock job, migration, staging and
  simulated out-of-space errors.
- **Real-Engine GPU core tier:** one opt-in test passed with Engine
  `66a060d` under the shared lock. Both models produced matching PNG SHA-256
  values through their copied CLI invocations. The Engine refused 2048²
  before admission, the orphaned job became `interrupted` after restart,
  and explicit stop succeeded.
- **Debug launch tier:** the app under `build/` launched on an isolated
  profile and stayed running for six seconds until the probe ended it.
- **Review limits:** Claude owns the in-app workflow, screenshots and manual
  VoiceOver check. GPU validation used the Standard release and BF16 store.
  Missing telemetry and disk-full behavior used simulations. E1 preflight
  is deferred. Commands and screenshot states are in the
  [S2 validation record](docs/validation/S2-generation-client.md).

- **Claude review (2026-12-14): approved and merged** at candidate `340bbea`
  (branch tip `e1f22b4`), no blocking findings. Code: the copied CLI invocation
  quotes every value with single-quote escaping and passes the request JSON through
  `printf '%s'` into a private temporary file; Retry is offered only when the
  Engine marks an error retryable, never after a lost acknowledgement or stream.
  The reviewer re-ran `xcodebuild test` (25 passed, opt-in real-Engine test
  skipped) and drove the Debug app on the reference Mac. Real Engine `66a060d`
  (BF16 store, isolated roots, GPU lock): live stage and elapsed time, Succeeded,
  Metrics with measured and estimated values, Provenance; the copied CLI
  invocation, run unchanged in a separate shell, produced the same PNG SHA-256 as
  Studio's export (`70e5c45e…`, same seed and build) and Studio then showed the
  external job; the 2048² request showed the advisory warning and the refusal
  without Retry, keeping inputs and the previous result; Command-Return generated;
  Tab moved Width, Height, Steps in order. Mock CLI: Minimal telemetry ("Telemetry
  unavailable"), labelled estimated and unavailable values, `queue_full` with
  Retry that succeeded, `lost-submit` without Retry, export disk-full message with
  the previous output kept, incompatible Engine version. Screenshots in
  [S2 validation](docs/validation/S2-generation-client.md#reviewer-result).
- **Review limits:** no audible VoiceOver walk-through was done (the reviewer
  cannot listen to speech output); labels were checked in source and the AX tree
  only: standard labelled SwiftUI controls. Daemon restart to `interrupted` and
  Z-Image are covered by the implementer's GPU core test, not repeated in the app.
  Saving a PNG and Command-period cancel were not re-observed (the warm job finished
  first). Remaining error labels were checked in the core tests, not one by one in
  the app.
- **Non-blocking notes (for S6 or later polish):** Generate looks enabled while the
  Engine is stopped or disconnected but does nothing; grouped-form text fields show
  a caret but no visible focus ring; the multi-line prompt text is right-aligned
  under a separate "Enter a prompt" label; metric labels are derived from keys
  ("Mlx Active Bytes") and show raw byte counts; the incompatible-version message
  could name the problem ("Incompatible Engine 0.2.0 …"). The validation
  procedure's `CFFIXED_USER_HOME` isolates Application Support but not Studio's
  preferences.

## S3 — Engine release metadata verification

- **Retired 2026-12-18:** the source-only Engine has no release metadata to verify. S4
  removes this code; the record below is history.
- **Status** done (merged 2026-12-15) · **Candidate** `ff61c72` · **Role** Codex implementation
  session · **Branch** `m/s3-release-verify` · **Engine revision** `9cebce0`
- **Outcome:** a pure, tested verifier decides whether an offered Engine package may be
  installed. It checks the signature, the bound identity, compatibility, variant and
  freshness, and the exact size and SHA-256, before any byte is extracted or executed
  (REL-009, REL-012, part of AT-23). This completes the installer half of Studio's G4.
- **Do:** vendor the Engine release schema and fixtures as in S1. Implement manifest
  decoding, signature verification against a pinned key, the compatibility, variant,
  OS and downgrade/replay policy, and a release-discovery client limited to the official
  `brampf/resut-engine` GitHub Releases (prerelease only by explicit opt-in).
  Write the trust-boundary ADR.
- **Acceptance:** every valid and tampered fixture passes or fails closed exactly as
  labelled. Wrong repository, wrong key, missing signature, digest or size mismatch,
  incompatible version and unexpected downgrade are all rejected, with tests. Discovery
  is tested against recorded responses only, with no live network in tests.
- **Stop:** no key generation (U2) and no publishing. If the Engine signature scheme
  needs a third-party library, record its license before adding it.
- **Checks (2026-12-15).** Offline CPU tier verified all 26 signed cases and all
  six release schema rows. The complete native XCTest bundle ran directly with
  37 passes, one opt-in GPU skip and zero failures. Debug and Release compiled.
  All recorded fixture hashes matched.
- **Review limits.** The sandbox denied communication with the Xcode test
  manager after compilation, so the reviewer still needs the ordinary
  `xcodebuild test` invocation. Release verification fails closed without
  a G10 pin. S4 owns downloads, extraction, activation and the in-app installer.
  See the [S3 checks](docs/validation/S3-release-verify.md) and
  [trust ADR](docs/adr/0005-engine-release-trust.md).
- **Claude review (2026-12-15): approved and merged** at candidate `ff61c72`
  (branch tip `7286b65`), no blocking findings. The Swift verifier checks the
  CryptoKit Ed25519 signature against the compiled pins over the exact bytes before
  reading any field. It denies the two published fixture keys in release mode and
  ships no trusted pin (`noTrustedPin`, fail-closed until G10). It then checks
  identity, platform, OS, version range, revisions, variant, freshness, key window,
  sequence floor and checkpoint, and finally filename, exact size and SHA-256
  without extracting. Discovery builds URLs only from the fixed repository and tag,
  refuses redirects for API calls and caps response size. The reviewer re-ran
  `xcodebuild test` through the normal test runner, unsandboxed (37 passed, opt-in
  real-Engine test skipped); the release test iterates all 26 vendored cases from
  Engine `9cebce0`.
- **Non-blocking notes:** unlike the Engine reference verifier, Studio does not
  require `dirty: false`, `profile: release` or all four variants in a release
  manifest. ADR 0021 does not state these as normative, so the Engine should clarify
  them (G10). S4 must allow GitHub's asset-download redirects (ADR 0021) while
  keeping the exact signed basename and the hash check.

## S4 — Work with a source-built Engine

- **Status:** done (2026-12-18) · **Candidate:** `a643383` ·
  **Role:** Codex implementation session · **Branch:** `m/s4-source-engine`
- **Outcome:** someone with a fresh Studio and no Engine learns where to get and how to
  build it, selects the built `resut` and generates an image (UI-002, REL-013, AT-21,
  AT-22). Studio carries no Engine installer or package-verification code.
- **Do:**
  - Remove the Engine release verifier, discovery client, their tests and the vendored
    release fixtures from S3. Mark ADR 0005 superseded and update the README.
  - First-run view: say that the Engine is built from source, link to its official
    repository and build instructions, and offer the file chooser. Say what to do when
    the selected file is missing, is not a `resut` CLI or is incompatible.
  - Show the selected Engine's version, variant and commit. Recheck them when the file
    changes after a rebuild. When a running daemon comes from another build than the
    selected CLI, say so and offer the existing explicit stop and start.
- **Acceptance:** core tests against the mock CLI cover a missing, wrong, incompatible
  and rebuilt CLI and a daemon from another build. The existing tests pass after the
  removal. Screenshots show the first-run, selected, incompatible and rebuilt states.
  On the reference Mac, after the user confirms GPU use: select a source-built Engine,
  generate, switch to a second build, generate again, with models and outputs intact.
  There are no automated UI tests.
- **Independent review of `eadeb12` (tip `19d4207`):** the normal Xcode
  runner had 29 passes and one opt-in skip. The reviewer observed the mock
  states in the running app and confirmed that the real Engine `af6d603` CLI
  and daemon agreed on the compared fields. Activation after replacing the
  selected executable required a fix. The follow-up also rechecks before Start
  and Stop and revises the first-run actions and connection status labels.
- **Checks on `a643383`:** contract tier, all 36 pinned files match Engine `af6d603` and
  their SHA-256 records. Build tier, Debug and Release compiled with Xcode
  27.3. CPU tier, 31 tests passed and the opt-in GPU test skipped in direct
  XCTest after the full Xcode test action reached the sandboxed test manager.
- **Review (2026-12-18):** approved. The normal Xcode runner had 31 passes and the
  opt-in skip. The reviewer confirmed the fixes in the running app. On the reference
  Mac, two source builds (`e4fac9c`, `af6d603`) gave byte-identical images for the same
  seed, with models, earlier jobs and images intact. Details, screenshots and what was
  not checked: [S4 validation record](docs/validation/S4-source-engine.md).
  [ADR 0006](docs/adr/0006-source-engine-builds.md) records the proposed Engine
  role and shared build identifiers.
- **For S6:** keyboard and VoiceOver order of the new views, the stop confirmation, and
  preferences after rebuilding Studio.
- **Stop:** Studio never clones, builds, downloads or changes an Engine.

## S5 — Studio release pipeline and self-update

- **Status:** retired (user decision 2026-12-18: source only). Nothing was implemented.
  CI and release preparation move to S6.

## S6 — Qualification and source release (G9, G10)

- **Status:** done (2026-12-18) · **Candidate:** `35df1a4` · **Role:** Codex implementation
  session · **Branch:** `m/s6-qualification`
- **Outcome:** Studio is release-ready on paper and on hardware. The deliverables are:
  - **the final UI-test and accessibility pass (the only one):** add the UI-test target
    with a few journeys: first run without an Engine, the generate/cancel/save
    workflow, and an error. Also a keyboard-only workflow and a
    VoiceOver label check. Run it once on the candidate, with reruns only for a fix,
    and no repeated full runs. Accessibility that automation cannot check reliably,
    such as VoiceOver reading order, is checked manually and recorded (UI-007, AT-15);
  - a reproducible build;
  - a clean source build on a second account on the reference Mac, connected to a
    source-built Engine (AT-21);
  - CI with pinned Actions and read-only permissions for the build and core tests;
  - a scan of the published tree and complete Git history for credentials, personal or
    machine details and unlicensed material;
  - a verified and unverified hardware and OS matrix (NFR-001, OD-02);
  - `THIRD_PARTY_NOTICES.md` and a dependency inventory (GOV-003, GOV-006);
  - README covering prerequisites, source build, update and removal, quickstart,
    compatibility, offline use and security boundaries
    (REL-006, REL-016);
  - a release checklist covering AT-15, AT-18 and AT-26.
- **Acceptance:** the final UI-test run passes on the candidate. The manual
  accessibility checklist is recorded with any gaps. An independent reviewer follows the
  README for a clean source build. The checklist is complete, with every claim backed by a test
  (NFR-010).
- **First review (`f2934ce`):** the ordinary Xcode core suite ran 34 tests with one
  opt-in skip and zero failures. All four UI journeys stopped at the Settings path
  lookup. The reviewer found that the form field name came from `AXTitleUIElement`,
  which the query did not match. CI configuration, test isolation, notices and
  release documentation were accepted. `3f9f28c` removed display profiles from
  all 25 screenshots in the current tree.
- **Checks on `5fb376f`:** contract tier, 36 pinned files match. CPU and mock tier,
  33 passed, one real-Engine opt-in skipped, zero failures via direct XCTest after
  sandbox macro and test manager failures. Build tier, two clean-clone Debug
  builds, Release, a Git source archive build and the isolated UI scheme's
  `build-for-testing` passed. The Debug bundle comparison reproduced the resource
  matches and Debug path/signature differences recorded on `7091398`. The revised
  UI journeys were not executed in the sandbox.
- **Follow-up review:** the reviewer confirmed the three form fixes on `5fb376f`
  and corrected the mock packaging, tab lookup and keyboard journey in `b2a6ded`.
  The corrected keyboard test passed on its own. The complete candidate run
  remains open. See [reviewer runs](docs/validation/S6-qualification.md#reviewer-runs).
- **Checks on `bf34851`:** contract tier, 36 pinned files match. CPU and mock tier,
  34 tests with one opt-in skip and zero failures via direct XCTest. Build tier,
  Debug, Release and clean UI `build-for-testing` passed. Verified the test
  bundle and both mock executable signatures. UI execution and minimum-width
  alignment remain for the reviewer.
- **Final review (2026-12-18):** approved. The complete UI suite, core suite, real-Engine
  checks, Studio replacement and the second-account build passed. See the
  [final review result](docs/validation/S6-qualification.md#final-review-result).
- **Open for publication:** U4. Publish from a newly created repository, because
  GitHub still serves the commits replaced on 2026-12-18 by ID (earlier screenshots held
  a device identifier). Hosted CI runs only once the repository is public (user decision,
  2026-12-18); a completed, passing run on the release commit comes before the tag.
  VoiceOver listening and system accessibility settings were not checked.
- **Stop:** going public, the tag and the GitHub Release (notes only, no binaries) wait
  for U4.

## S7 — P1 capability controls

- **Status:** blocked (Engine advertises no editing, multi-reference or LoRA tasks; P1) ·
  **Role:** Codex implementation session · **Branch:** `m/s7-p1-capabilities`
- **Outcome:** controls appear only for models that advertise the capability, through the
  same CLI-first path (UI-008). Planned when the Engine schedules MOD-008.

## S8 — Everyday use

- **Status:** done (2026-12-19) · **Role:** Codex implementation session ·
  **Branch:** `m/s8-everyday-use` · **Candidate:** `923ec8a`
- **Outcome:** requested by the user on 2026-12-19 (UI-011 to UI-013):
  - **prompt history:** recent prompts with the settings used, stored on this Mac only.
    Choosing one fills the form and starts nothing. Single entries and the whole history
    can be deleted. It holds text and settings, no images;
  - **size presets:** aspect ratio and size, limited to what the selected model accepts.
    Custom width and height stay available;
  - **drag-out:** dragging the generated image to the desktop or another app creates the
    same verified PNG that Save writes. Save stays;
  - **precision:** show the converted model's precision in plain language. The
    provenance view retains the Engine's exact values.
- **Acceptance:** core tests for storage and presets, a mock run, and a reviewer check of
  dragging, keyboard use and labels.
- **Candidate checks:**
  - **Contract tier:** all 36 pinned schema and fixture digests matched.
  - **CPU and mock tier:** 36 passed, one real-Engine opt-in skipped, zero failures.
    The README test command hit the sandbox macro loader restriction. With the
    documented in-process macro flags, the test build completed and the sandbox
    denied access to `com.apple.testmanagerd.control`. Ran the resulting bundle
    with the [direct XCTest fallback](docs/validation/S6-qualification.md#checks-run).
  - **Build tier:** Debug, Release and UI `build-for-testing` passed using the
    documented in-process macro flags.
- **Known limits:** UI tests were compiled and await execution in a logged-in review
  session with the isolated mock profile. Review the running form at minimum
  width, keyboard navigation, accessible labels, and PNG drag to Finder and
  another app, including the dropped file's digest. No real Engine or GPU check
  was run for S8.
- **Design:** [prompt history, size presets and PNG drag-out](docs/adr/0007-everyday-use.md).
- **Stop:** no gallery or image database, no model management (S9), no Engine change.
- **Final review (2026-12-19):** approved. Core suite 37 tests, one opt-in skip, zero
  failures outside the sandbox. A test program ran the drag file writer on a background
  queue: the file matched the artifact byte for byte, and a tampered artifact produced no
  file. In a separate copy with the mock Engine, generation stored one owner-only history
  entry and the popover listed it. The reviewer changed the initial size to 512×512 so it
  matches a preset.
- **Open:** a real drop in Finder. The journey for presets and history passed with S9.

## S9 — Model manager

- **Status:** done (approved 2026-12-19) · **Role:** Codex implementation session ·
  **Branch:** `m/s9-models` · **Candidate:** `1bbf5b9`
- **Outcome** The owner requested one window for the Engine store and local
  Hugging Face cache on 2026-12-19. S9 introduced download by link, progress,
  precision choices and removal with a size and sharing warning. S13 and
  S14 define the current catalog, cache behavior and actions.
- **Engine first (E4):** complete at `fe3db74`, with offline installation added
  by the release revision `5915b77`. Studio uses offline planning, local
  installation, resumable model operations, multiple installed precisions and
  targeted removal through the public Engine CLI.
- **Design:** [model management](docs/adr/0008-model-management.md).
- **Review of `62aede7` (2026-12-19):** The reviewer accepted the structure,
  cache scan, Trash safety, Engine stop consent and CLI use. All builds and
  39 enabled core and mock tests passed outside the sandbox. A live run with
  a cloned store and real cache verified disk sizes and install from cache
  with stop and restart. The reviewer found that hashing at first inventory
  could exceed the client timeout and requested the follow-up wording,
  cache classification and volume display changes.
- **Review of `589aa57`:** The reviewer accepted the follow-up in the real Engine
  and cache. The remaining request was to use the Engine’s new `--offline` option
  for staged-only installation, show the initial inventory as pending or unknown
  until the Engine reports it, and simplify the shared free-space label.
- **Candidate checks:**
  - **Contract tier:** all 42 vendored schemas and fixtures match the Engine
    release tree and pinned digests. The conformance fixtures passed.
  - **CPU and mock tier:** 43 passed, one real-Engine opt-in skipped, zero failures.
    Verified offline installation using only staged files after a deferred
    publication, and mapped `download_required` to a new link check when
    local files disappear. The follow-up also checks size-step retention and
    the closest available area after a ratio change.
    The README test command hit the sandbox macro loader restriction. With the
    documented in-process flags, the test build completed and the sandbox denied
    `com.apple.testmanagerd.control`. Ran the resulting bundle with the
    [direct XCTest fallback](docs/validation/S6-qualification.md#checks-run).
  - **Build tier:** Debug and UI `build-for-testing` passed using the
    documented in-process macro flags. Release passed on `f002eeb`.
- **UI check:** The reviewer ran the suite for `d9e857d` outside the sandbox.
  Five of six journeys passed, including Models. The preset and history journey
  failed at the first width assertion, with 257 instead of 1152. The focused
  rerun on `98680a7` waited ten seconds for both dimensions and failed. The
  recording showed the nested submenu closing while its parent stayed open and
  the preset action did not run. The reviewer confirmed that both separate
  pop-up pickers on `f002eeb` worked in the running app. On `896c2b4`, four of
  six UI journeys passed. The main-window labels and preset/history journeys
  could not find a pop-up button named Aspect ratio, while Model and Precision
  were discoverable. The candidate uses the same labeling pattern for all four
  pickers. Both journeys passed on it, with the same build's names confirmed through
  the accessibility tree. The other four passed on `896c2b4`. The only app change after
  that is the labeling of the two pickers, so they were not repeated.
- **Review:** approved. Outside the sandbox, core and mock tests passed on `f002eeb`, and
  the Release and UI builds on the candidate.
- **Live run after the merge:** with the Engine release revision `5915b77` on the reference
  Mac, Studio installed 8-bit and 4-bit Klein offline, stopping and restarting the Engine
  after consent. It then generated 768×512 images with Klein in 4-bit, 8-bit and BF16 and
  with Z-Image-Turbo in BF16. The Engine's job records show the chosen precision each time.
- **Not exercised live:** a transfer started from Studio with the real Engine, and moving a
  real cache entry to the Trash. The mock journey covers transfer and store removal, core
  tests cover the Trash rules.
- **Known facts:** the Engine runs two pinned models, so most links are unsupported.
  Nothing is downloaded before an explicit click (NFR-005, MOD-007). The Hugging Face
  cache is shared with other apps, and its repositories can share files through a common
  `blobs` folder, so removal must not break another entry.

## S10 — Interface redesign

- **Status:** done (2026-12-19) · **Branch:** `m/s10-redesign`
- **Outcome:** requested by the user on 2026-12-19 before the first public release:
  a native macOS 27 main window, Models and Settings.
- **Design:** [DESIGN.md](DESIGN.md) and its selected runnable reference.
- **Candidate:** `cb63ee3` includes the final Models, Settings and prompt
  polish, with retained screenshots in the existing UI journeys.
  [Mock launch and eye rendering commands](docs/validation/S10-main-window.md)
  cover the main window and auxiliary windows.
- **Reference Mac review:** the reviewer opened all scenes on `39360ae`
  and accepted the main window, eye, launch/cancel/history behavior and
  consent flow. They reported 48 passing tests and passing Release and UI
  builds. The [review observations](docs/validation/S10-main-window.md#models-comparison-and-installed-sizes)
  record the load-inclusive timings and installed sizes used in Models.
- **Candidate checks (CPU and build tiers):** 48 core and mock tests passed,
  with one opt-in real-Engine test skipped. Test service access was denied by
  the sandbox, so the documented direct XCTest fallback ran the core bundle.
  Release and UI `build-for-testing` passed with no new Swift warnings.
- **Visual check (offscreen, part 2):** the eye was rendered at 0, 0.5 and 1
  in light and dark appearance and compared with the reference SVG geometry
  and colors. The reference filter parameters were checked separately.
- **Review:** approved at `fc95273` (Claude, 2026-12-19). 48 core and mock
  tests passed, with the real-Engine test skipped, and all six UI journeys
  passed on that commit on the reference Mac. The reviewer compared the main
  window, popovers, model menu, Details, Models and Settings with the design.
  The [interface runs](docs/validation/S10-main-window.md#interface-run-on-fc95273)
  list the defects found and fixed on the way.
- **Merged follow-up:** the reviewer confirmed Create starts the Engine and
  both models generate in BF16 on `5436ac2` with Engine `5915b77`.
  [Real-Engine observations](docs/validation/S10-main-window.md#real-engine-follow-up-on-5436ac2).
  Branch `m/s10-first-check` adds first-inventory feedback and retry, and
  shows decimal memory sizes in Performance. Approved at `9072ea5` (Claude,
  2026-12-19): 51 core and mock tests and all six UI journeys passed on the
  reference Mac, with the real-Engine test skipped. The reviewer also checked
  cancelling and repeating the first model check in the running app.
- **Known limits:** VoiceOver, sharing, dragging an image to Finder by hand
  and input methods that use Return were not tested. The public CLI reports
  a waiting count without an individual image position.
- **Release gate:** repeat the release checks on the merged commit.

## S11 — QHD sizes

- **Status:** done · **Role:** Codex implementation session · **Branch:** `m/s11-qhd`
  · **Candidate:** `b16dbd8`.
- **Scope:** honor Engine P4’s optional pixel cap in request validation and
  history restoration. Offer landscape and portrait QHD where geometry allows,
  keep memory advisory, and show Z-Image Turbo’s orientation-specific quality
  caption. Pin the updated Engine contract and provide five mock review scenes
  (UI-001, UI-003, UI-004, UI-011).
- **Checks:** 55 core and mock tests passed through direct XCTest, with one
  real-Engine opt-in skipped. All 42 fixture and schema files matched the Engine
  pin and recorded hashes. The arm64 Release build and the UI build-for-testing
  passed. The mock CLI reported the expected capabilities for all five scenes
  and separately refused excessive area and memory before queueing.
- **Limits:** no spoken VoiceOver, larger text, increased contrast or Reduce
  Motion pass. QHD presets need a running Engine, because Studio has no live limits
  while it is stopped. See [S11 validation](docs/validation/S11-qhd.md).
- **Review:** no blocking findings at `b16dbd8` (Claude, 2026-12-19). The core suite
  passed with the normal test runner and all five mock scenes matched the
  design. A second review found no blocking findings and the approved real-Engine
  run passed, including one QHD image per model. The final
  interface run passed: 6 UI tests and one QHD image created, shown and restored
  from history in the app. Merged into `release/0.1.0` as `ec43b97`
  (2026-12-19): 55 core and mock tests passed with the real-Engine test skipped,
  and the arm64 Release build passed. The merged tree equals the reviewed branch,
  so the UI suite was not repeated.

## S12 — New image models

- **Status** `done` · **Role** Codex implementation · **Branch** `m/s12-new-models`
- **Review** Claude accepted the code and scenes after `21d12ea` and
  `5f79e5d` followed the initial candidate `b56f2f7`, `663e18e` and `1a1014d`.
- **Scope** Engine-driven catalog, per-model settings and history, FLUX 3
  generation, gated local installation, clear refusals, long jobs and mock
  scenes (UI-001, UI-003, UI-004, UI-011, UI-012, UI-014–016).
- **Checks** Direct XCTest passed 68 tests with two real-Engine opt-ins
  skipped. Release and UI build-for-testing passed. The reviewer checked
  all eight scenes. A headless mock check covered both Models startup
  orders after the fix.

## Studio 0.3.0 release preparation

- **Status** `done`, tagged `v0.3.0` on 2026-12-29. Initial candidate
  `ec41dda`, followed by S13 and S14. The initial 0.1.0 work was never
  published separately. See the [release notes](docs/validation/S12-release-notes.md).
- **Compatibility** Engine 0.3.x, revision 1. All three models use the same
  advertised size grid and area cap. FLUX 3 reports 8,192 rendered tokens.
- **Checks** All 42 contract files match `8d5232b`. Direct XCTest passed
  69 tests with two live opt-ins skipped. Release and UI build-for-testing
  passed. The real FLUX 3 import and image, the FLUX.2 and Z-Image journey
  and all nine UI tests passed. See the [S12 record](docs/validation/S12-new-models.md).

## S13 — Cached models just work

- **Status** `done` · **Role** Codex implementation · **Branch** `m/s13-cache-models`
  over `7d181d3`, merged into `release/0.3.0`.
- **Decision** On 2026-12-20 the owner requested direct use of verified
  Hugging Face snapshots. [ADR 0009](docs/adr/0009-cached-models.md) supersedes
  the affected S9 and S12 model setup rules. Engine E5 keeps revision 1.
- **Checks** All 42 contract files match the Engine pin. Direct XCTest passed
  78 Core and mock tests with two live opt-ins skipped. Release and UI
  build-for-testing passed. See [S13 validation](docs/validation/S13-cached-models.md)
  for scene commands and results.
- **Review** Claude accepted `fb0892e` after corrections A–G. The live check
  with all three cached models and all 14 UI journeys passed.
- **Approval** On 2026-12-20 the owner approved the merge into 0.3.0 and the
  amended UI-014, UI-015, NFR-005 and REL-013.

## S14 — Model information

- **Status** `done` · **Role** Codex implementation · **Branch** `m/s14-model-info`
  over `059b369`, merged into `release/0.3.0`.
- **Scope** The owner approved the 2026-12-20 amendments to UI-014, UI-016
  and NFR-005 for 0.3.0. Models lists the Engine catalog, shows information
  for verified pins and live size estimates, and puts smaller versions in
  the row menu. Storage retains the whole-cache total and location.
- **Checks** 82 Core and mock tests passed with two live opt-ins skipped.
  Release and UI build-for-testing passed. The mock inputs for four
  [review scenes](docs/validation/S14-model-info.md) were checked headlessly.
- **Review** Claude reviewed `de63ee5` with screenshots in light and dark,
  stopped and smaller-Mac scenes and the model menu. Fixes for a clipped
  license link, number formatting, wording and a redundant heading passed.
  84 Core and mock tests (two live opt-ins skipped) and all 15 UI journeys
  passed. A manual VoiceOver session was not part of this review.

## S15 — Qwen-Image-2.1

- **Status** `done`, merged on 2026-12-29 through `release/0.4.0`
  (`4f3c04f`) into `main` and tagged `v0.4.0`. Candidate `ecb3d70`.
  See the [0.4.0 release notes](docs/validation/S15-release-notes.md).
- **Compatibility** Qwen requires Engine 0.4.0. Engine 0.3.x remains
  supported with its three models. CLI and discovery stay at revision 1.
- **Scope** Studio 0.4.0 includes
  model-specific geometry, Qwen selection, terms and local setup, and
  progress during long jobs (UI-001–004, UI-011–012, UI-014–015).
  See [ADR 0010](docs/adr/0010-qwen-image.md).
- **Checks** 21 schemas matched `6d1c2ea` and all 44 recorded digests
  passed. Direct XCTest passed 93 Core and mock tests with two live
  opt-ins skipped. Release and UI build-for-testing passed. Isolated
  CLI and layout checks are in [S15 validation](docs/validation/S15-qwen-image.md).
- **Review** Claude accepted the implementation approach. Follow-up fixes
  cover the complete pinned download, card text, timing rows, localized
  counts, ungrouped pixel sizes and drawing estimates. After `1fe6bd8`,
  verified stage order against successful streams for all four models.
  Tests replay a sanitized switch through success and a cancellation.
  The 0.4.0 CLI supplied the final inspection diagnostic and inventory.
  Models includes all eight reference sizes and a seed tip for direction
  or pose errors.
- **Live check** The four-model shared-cache test passed on `ecb3d70`
  against the Engine 0.4.0 build from `62eb088`.
- **UI pass** All 17 journeys passed on `ecb3d70`, including two new Qwen
  journeys. They found and now guard against a window that grew off
  screen. VoiceOver listening was not done.
- **Merge check** The merged tree equals the reviewed branch. All 93
  offline tests, the Release and UI test builds and the window layout
  check passed on it.

## S16 — Full models only

- **Status** `done` (2026-12-29) · **Role** Codex implementation · **Branch** `m/S16-cached-models-only`
  · **Candidate** `b2c0b7a`.
- **Decision** The owner approved the UI-014 and UI-015 amendments on
  2026-12-29 (“Ja, entfernen”). [ADR 0011](docs/adr/0011-full-models-only.md)
  records BF16-only generation, the memory tradeoff and the owner’s
  follow-up decision for the Engine (E7) and Benchmark. Engine 0.3 and
  0.4 can still create smaller versions through the CLI. Engine 0.5.0
  retains inventory and removal.
- **Acceptance** Mixed and reduced-only mock inventory, explicit BF16
  requests with its memory limits, targeted private removal, history
  recall and legacy saved choices. Later Engine error-state leftovers keep
  their removal actions without triggering cache diagnostics. Download,
  resume, shared-cache protection and required stop consent follow the
  existing flows.
- **Checks** Contract tier, all 44 retained fixture and schema digests
  matched. CPU tier, direct XCTest reported 97 tests, 95 passed, two
  real-Engine opt-ins skipped, zero failures. Build tier, both schemes
  passed `build-for-testing` with Xcode 27.3 (27C47), arm64 and `-jobs 6`.
  The ordinary `xcodebuild test` hit the sandboxed macro loader. With the
  [S4 in-process flags](docs/validation/S4-source-engine.md#commands), it
  built but the sandbox denied `com.apple.testmanagerd.control`. Ran the
  Core bundle via the [direct XCTest route](docs/validation/S6-qualification.md#checks-run).
- **Review** Claude passed code review, unit tests and screenshots on
  `c9507c0` and requested the E7 follow-up and wording fixes. On
  `b2c0b7a` Claude repeated `xcodebuild test` (95 passed, two real-Engine
  opt-ins skipped), checked the changed views in dark appearance and
  accepted the milestone.
- **UI pass** All 18 journeys passed, including the flat model picker and
  the removal of files left by earlier Engines. VoiceOver listening was
  not done.
- **Real Engine** `testAllSupportedModelsFromSharedCache` passed against
  the E7 build, one 256² image from each of the four cached models.

### S16 DEBUG review scenes

After building the **Resut Studio UI Tests** scheme for testing in
`build/DerivedData`, use the mock-only launcher from the repository root.
Use `dark` in place of `light` for the other appearance.

```sh
sh tools/review-models.sh full-model-picker light
sh tools/review-models.sh models-packed light
sh tools/review-models.sh models-leftovers light
sh tools/review-models.sh models-owned light
sh tools/review-models.sh models-info light
sh tools/review-models.sh models-remove light
sh tools/review-models.sh history-reduced light
```

These open the flat picker, a reduced-only model with setup and removal,
later Engine leftovers with and without a ready full model, all three
private versions, the live size estimate, the targeted removal alert and
an older history entry with the recall notice and Details.

## S17 — Qwen-Image-2.1 Turbo

- **Status** `done` (2026-12-29) · **Implementer** Codex · **Reviewer** Claude
  · **Branch** `m/S17-qwen-turbo` · **Candidate** `2ac4fb0`.
- **Decision** The owner approved Turbo as the recommended Qwen model on
  2026-12-29. The base model keeps its 40 steps and revision-specific
  settings and history. Studio uses the reported catalog, including on
  Engine 0.4.0 with base Qwen. Turbo requires Engine 0.5.0. See
  [ADR 0010](docs/adr/0010-qwen-image.md#turbo).
- **Evidence** Turbo took 14 s at 640 × 640, 36–37 s at 1024 × 1024 and
  about 174 s at 2048 × 2048 on the reference M5 Pro with 64 GB. The four
  earlier-loader sizes are shown as upper estimates, rounded upward to
  whole seconds. In the strict 20-image prompt comparison, Claude scored
  Turbo 9, base 9 and FLUX 3 13. The model card summarizes observed strengths.
  [Engine T1 review](https://github.com/brampf/resut-engine/blob/0d7154a/docs/validation/T1-qwen-turbo.md)
  · [Engine P7 review](https://github.com/brampf/resut-engine/blob/8a22322/docs/validation/P7-repeat-jobs.md)
- **Contract tier** All 21 Studio schemas matched Engine revision 1 byte
  for byte. All 44 retained fixture and schema digests passed.
- **Build tier** Both schemes passed `build-for-testing` with Xcode 27.3
  (27C47), arm64, `-jobs 6` and the [S4 in-process flags](docs/validation/S4-source-engine.md#commands).
  The UI scheme compiled 19 journeys, including Turbo setup and lookup
  and the extended Qwen creation, recall and cancellation journey.
- **CPU tier** The ordinary Xcode test action hit the sandboxed macro
  loader. After the in-process build, `test-without-building` was denied
  access to `com.apple.testmanagerd.control`. The [direct XCTest route](docs/validation/S6-qualification.md#checks-run)
  passed 36 contract and 63 mock tests, skipped both real-Engine opt-ins
  and reported zero failures. Coverage includes each installation
  combination, older Engine discovery, per-pin steps and commands,
  size correction, drawing estimates and exact base history recall.
- **Layout tier** The mock-only `tools/check-window-layout.sh` probe
  passed 11 states at both window sizes with the S4 compiler flags.
- **Review** Claude accepted `2ac4fb0` with no blocking findings. The
  ordinary Xcode test action passed 99 tests with both real-Engine
  opt-ins skipped, and the UI scheme built for testing. With a release
  Engine at `8a22322`, `tools/check-cached-models.sh` then created a
  256 × 256 image with each of the five models. Seven review scenes were
  inspected as screenshots, six light and one dark.
- **Not run** UI automation, VoiceOver listening and the store-based
  `testRealEngineJourney`.

### S17 DEBUG review scenes

Build the **Resut Studio UI Tests** scheme for testing in
`build/DerivedData`. Run from the repository root and quit each isolated
review copy before starting the next. The loop opens every scene in both
appearances. Remove `small` for the default window size.

```sh
for appearance in light dark; do
  for scene in models-qwen-turbo models-qwen-turbo-stopped models-qwen-turbo-missing \
      models-qwen-turbo-link qwen-turbo-picker qwen-turbo-size qwen-turbo-invalid \
      qwen-turbo-options qwen-turbo-slow qwen-turbo-result qwen-history; do
    sh tools/review-models.sh "$scene" "$appearance" small
  done
done
```

- In Models, compare the two cards, inspect the timing help, and check the
  license and command in the missing and link scenes. In the link scene,
  click **Check Link**. Use `models-qwen` to see the older catalog.
- In the prompt scenes, check ordering, terms, 1280 × 736 adjustment and
  typed correction, 8 fixed steps, cancellation after two steps, and the
  Turbo result’s Technical Details. The history scene selects the base
  revision. Open **More Options** to see its 40 fixed steps.

## Studio 0.5.0 release

- **Status** `done`, merged on 2026-12-29 through `release/0.5.0` into
  `main` and tagged `v0.5.0`. **Code candidate** `478a3da`. The branch also includes the release documentation and the
  test-only review follow-up.
- **Authorization** On 2026-12-29 the owner authorized the source-only
  Studio 0.5.0 release with Engine 0.5.0, merge to `main` and tag `v0.5.0`.
  Claude reviewed the changes since `v0.4.0` and owns the final checks,
  merge and tag. See [release notes](docs/validation/0.5.0-release-notes.md).
- **Contract tier** All 21 public revision-1 schemas match the Engine
  0.5.0 candidate byte for byte. All 44 recorded schema and fixture
  hashes passed.
- **Review follow-up** The cached-model check requires base Qwen on
  Engine 0.4.x and 0.5.x, and Qwen Turbo on 0.5.x. The tracked window
  layout probe selects models through `chooseModel`.
- **CPU tier** On the test-only follow-up, direct XCTest reported 108 tests.
  All 37 core and 69 mock tests passed. Both real-Engine opt-ins skipped,
  with zero failures.
  The original candidate’s ordinary `xcodebuild test` hit the macro loader
  failure. After the [in-process build](docs/validation/S4-source-engine.md#commands),
  `test-without-building` was denied access to `com.apple.testmanagerd.control`.
  See the [direct XCTest route](docs/validation/S6-qualification.md#checks-run).
- **Build tier** Both schemes passed `build-for-testing` again on the
  test-only follow-up with Xcode 27.3 (27C47), arm64, `-jobs 5` and the
  in-process flags. Products are under `build/DerivedData`.
- **Layout tier** The repaired `tools/check-window-layout.sh` probe passed
  all 11 mock states at both window sizes (1180 × 760 and 780 × 560).
- **Documentation checks** All repository-local links and anchors in the
  changed Markdown resolved. Public dependency and publisher links
  returned HTTP 200. Private Engine links returned HTTP 404 without
  credentials. The 0.5.0 README anchors exist in the Engine checkout.
- **Release checks** Claude’s [final checks](docs/validation/0.5.0-release-notes.md#release-verification)
  passed on `843dcc5`, including all five models with Engine 0.5.0.
  UI automation and VoiceOver listening did not run for this version.

## Engine 0.6 compatibility

- **Status** `review`. The candidate is on `m/engine-0.6`. Claude reviewed
  the change without findings. The check with a real Engine 0.6.0 is pending.
- **Scope** Accept Engine 0.6.x under UI-002 and preserve the existing
  prerelease rule. Under UI-004 the UI displays the job event’s completed
  and total evaluations. The estimate uses the same total minus completed
  evaluations and clears at eight of eight for a default Z-Image Turbo job
  on Engine 0.6. Settings continue to use nine steps.
- **Contract tier** All 21 public revision-1 schemas at Engine `4438be3`
  matched. The one fixture refresh adds the upstream retired-precision
  IPC response. The two Studio-only captures in labelled fixtures and
  both older JSONL replays retain their original inputs. All 44 recorded
  digests passed after the refresh.
- **Build and CPU tiers** The Codex sandbox could not run Xcode. Claude ran
  the build and core tests below outside it on 2026-12-30. 108 tests, 0
  failures, 2 skipped because they need a real Engine. No UI tests ran.
- **Next action** Run the real-Engine check with the 0.6.0 candidate.

```sh
nice -n 10 xcodebuild -jobs 4 -project 'macOS/Resut Studio.xcodeproj' \
  -scheme 'Resut Studio' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

RESUT_STUDIO_REAL_ENGINE=0 nice -n 10 xcodebuild -jobs 4 \
  -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  -only-testing:ResutStudioCoreTests test
```

## Decisions for the user

Only product and identity choices. Each has a recommendation. Everything technical is
decided above.

| ID | Decision | Recommendation | Blocks |
|---|---|---|---|
| U0 | Approve this plan and the 2048 answer ("clients handle refusal; the Engine adds a preflight") | **Approved 2026-12-14** ("Resume Studio"); the 2048 answer is refined by the Engine's `admissible_max_square` (see Plan status) | S1 start |
| U1 | Signing intent: Apple Developer ID or unsigned (OD-13) | **Closed 2026-12-18:** source only, no Developer ID. | None |
| U2 | Authorize generating signing keys | **Closed 2026-12-18:** no keys; nothing is signed or updated in the app. | None |
| U3 | Final icon and legal name review (OD-01) | **Decided 2026-12-18:** keep the name Resut after a web, app store and TMview search, without formal trademark clearance. The icon is the papercut eyelid in `tools/app-icon.swift`. | Publication |
| U4 | When to make repositories public and publish the source releases | Keep private until the user approves publication. | Publication |
| U5 | Model setup inside Studio (import/convert UI), or CLI only | **Closed 2026-12-19:** S9 model setup in Studio approved before first public release. | None |
| U6 | Approve the proposed Engine follow-ups and their order | E3 approved and done 2026-12-14. E2 approved and planned 2026-12-14 (plain Ed25519, fixture-only test keys; production key at G10); retired 2026-12-18. E1 remains deferred. | S2 preflight, S3 |
| U7 | Release Studio as source only, like the Engine, or as an app download | **Decided 2026-12-18: source only.** | None |

## Next action

S19 is ready for coordinator inspection against UI-002 and UI-014–016.
The candidate is the uncommitted change on `m/S19-engine-panel` based on
`b0a2d15`. The CPU tier passed in direct XCTest (110 passed, two opt-in
tests skipped). Xcode built the unit bundle but could not contact the test
service. The UI scheme compiled for testing. UI and live Engine runs remain
outside this implementation session.

The coordinator checks the running app, including small windows, keyboard
focus, VoiceOver, confirmation dialogs and reopening during a download.
Use `sh tools/review-models.sh panel dark small` or substitute `panel-off`,
`panel-detail`, `panel-attention`, `settings` or the existing model scenes.
Record the candidate commit for Claude’s independent review. Publication
remains with the owner (U4).
