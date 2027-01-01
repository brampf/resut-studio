# 0006 Finding, checking and starting the Engine

Requirements UI-001, UI-002, UI-010, REL-003, REL-012, REL-013.

1. **Find.** The user selects `resut` from a source build. Studio does not search for it. A Mac app does not see the
   shell's `PATH`, and a guessed program would be a question of trust.
2. **Check.** Studio calls only `resut --version --json` until the answer is valid (five seconds, 1 MiB).
   It accepts 0.3.x through 0.7.x. Prereleases require a nonzero patch number, so `0.6.1-rc.1` passes and `0.7.0-rc.1` fails.
   The command line and feature report must both support revision 1. Studio checks for these files beside the program:
   `resutd` and four resource bundles for 0.7, `mlx.metallib` for older versions. Before each call it checks that the file is still the same.
3. **Start and stop.** Creating an image or the switch starts the Engine. Stopping is always explicit, and Studio asks if jobs are
   running. Quitting Studio does not stop the Engine, because others may use it.
4. **Different builds.** If the running Engine is another build than the selected one, Studio says so and keeps working as long as
   the formats match.
5. **Settings.** The command inherits Studio’s environment. Studio clears five variables before applying its settings.
   They are `RESUT_MODEL_STORE_ROOT`, `RESUT_DATA_ROOT`, `RESUT_RUNTIME_ROOT`, `RESUT_MEMORY_BUDGET_BYTES`
   and `HF_HUB_CACHE`. Studio always sets the cache path.

Two limits: a program that imitates the version answer passes the check, so choose a build you trust. Two builds from the same
commit with different local changes look the same.

## Foundations of the app

- macOS 27 on Apple silicon, an Xcode project, Apple's frameworks only.
- **No App Sandbox.** Studio must run a program the user chose, which the sandbox forbids.
- One job at a time and no queue of its own. The Engine has one.
- A random 64-bit seed for each image, shown as 16 hex digits. The user can keep or type one.
- The Engine's public formats are copied to `tests/fixtures/engine/v1`, with origin and checksums. Updating them is a deliberate commit.
