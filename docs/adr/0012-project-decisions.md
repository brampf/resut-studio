# 0012 Project decisions

Collected from the plan on 2027-01-01. These decisions date from 2026-12-14 to 2026-12-19 and still apply.

## How Studio finds and starts the Engine

Studio builds only on the Engine's public CLI and its schemas (UI-001, REL-003). It never links Engine code, never opens the socket directly and never
reads the Engine's private store.

1. **Find.** Studio uses the CLI path the user configured in Settings (REL-013). Without
   one, it shows first-run instructions that point to the Engine's source build. It does
   not search `PATH`: GUI apps do not inherit the shell's `PATH`, and a guessed binary is
   a trust problem.
2. **Check.** Before submitting any work, Studio runs `resut --version --json` (build
   identity) and `resut capabilities --json`, and checks them against its declared range.
   Studio supports Engine `>=0.3.0, <0.8.0`, CLI revision 1 and discovery revision 1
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
   See [ADR 0006](0006-source-engine-builds.md).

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
- **UI verification:** automated tests cover the core without the interface. The interface tests take
  over mouse and keyboard, so they run once at the end of a milestone. Reviews use screenshots in
  between. *(updated 2027-01-01)*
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
