# Changelog

## Unreleased

- Decided that Studio is released as source only and works with Engines the user
  builds from source. The planned Engine installer and app updater are dropped.
- Added the initial native Studio app and its CLI-first core for Engine discovery,
  explicit daemon lifecycle, and capability-driven generation.
- Pinned the Engine revision 1 public schemas and conformance fixtures at
  `20fcaff`. Added the opt-in real-Engine core journey.
- Added a standalone mock CLI and tests for the pinned contracts, live job
  events, cancellation, lifecycle, error handling, and verified PNG export and save.
- Verified the documented `artifact_export` reply with the Engine E3 release CLI.
  The core generated and saved verified PNGs for both models, handled cancellation
  and default-budget refusal, and stopped the isolated daemon.
- Added queue and run status, elapsed time, and Engine measurements with
  estimated and unavailable values identified.
- Added effective settings, output provenance, and copy actions for the exact
  request and a runnable CLI invocation. The last successful image remains
  available after a later job fails.
- Added actionable Engine errors, explicit retry for retryable outcomes, external
  daemon and job status, and recovery of acknowledged jobs after a restart.
- Migrated Studio preferences to revision 2, improved storage error handling
  and bounded verified session staging. Editing a Settings field clears its
  previous Apply error.
- Added source-build guidance and a first-run file chooser. Studio explains
  selection problems and shows the chosen build’s version, variant and commit.
- Studio rechecks replaced executables and shows when the running Engine is
  from a different build. Switching the running build uses explicit Stop and Start.
- Removed the retired Engine release discovery and verification code. Pinned
  the remaining revision 1 contracts to Engine `af6d603`.
- Fixed PNG staging for session paths with symlinked ancestors.
- Kept the prompt editor left-aligned below its label, made text focus visible,
  and used readable metric names and memory units with exact byte counts.
- Added an isolated mock-Engine UI suite and a hosted Release build and core test workflow.
- Fixed VoiceOver names for form controls and kept long Settings paths in
  their own fields. Single-line fields share a left edge in each form, and
  focus outlines follow the editable fields.
