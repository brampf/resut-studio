# 0006 Checking a source-built Engine

S4 implements UI-002, UI-010, REL-012 and REL-013 against Engine `af6d603`.

Studio sends only `--version --json` until the selected executable returns a
valid, supported build identity. The probe has a five-second timeout and a
1 MiB output limit. The Engine README also documents the required sibling
`resutd` and `mlx.metallib`; Studio checks their presence and accessibility.
A checked client records the selected file’s device, inode, size and timestamps
and checks them before each child launch. A path change, app activation after
replacement, manual refresh or the next submission rechecks the selection.
Generation also rechecks capabilities before sending a request.

For a running daemon, Studio compares the status identity with the CLI’s
identity using version, commit, dirty state, variant, build profile, target,
toolchain, lockfile digest, features and compiler flags. Binary digests describe
the individual executables, so a CLI digest and a daemon digest will normally
differ. A stopped status is synthesized by the CLI and has no running identity
(Engine ADR 0001). Studio leaves a different daemon available for status and
generation. Engine ADR 0004 makes compatibility depend on the interfaces and
capabilities of the running endpoint, so different build metadata alone leaves
submission enabled. Stop and Start stay explicit, and Stop asks before
draining queued or running work.

## Proposed Engine follow-ups

The revision 1 build identity has no CLI role discriminator or shared build
identifier. Studio recognizes the documented version response and rejects the
known sibling executable names. A deliberately imitated response could pass
the check, so users should select a build they trust. Two builds with identical
published metadata, including different local changes on the same dirty
commit, can also look the same. A future public contract could identify the
responding program and report a shared build fingerprint for the CLI and daemon.
