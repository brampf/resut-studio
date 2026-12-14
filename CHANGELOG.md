# Changelog

## Unreleased

- Added the initial native Studio app and its CLI-first core for Engine discovery,
  explicit daemon lifecycle, and capability-driven generation.
- Pinned the Engine revision 1 public schemas and conformance fixtures at
  `20fcaff`. Added the opt-in real-Engine core journey.
- Added a standalone mock CLI and tests for the pinned contracts, live job
  events, cancellation, lifecycle, error handling, and verified PNG export and save.
- Verified the documented `artifact_export` reply with the Engine E3 release CLI.
  The core generated and saved verified PNGs for both models, handled cancellation
  and default-budget refusal, and stopped the isolated daemon.
