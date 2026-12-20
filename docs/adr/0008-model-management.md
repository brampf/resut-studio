# 0008 Model management

Requirements UI-014 to UI-016, NFR-005 and REL-013. [ADR 0009](0009-cached-models.md)
supersedes the acquisition, readiness and ownership rules for S13.

Studio uses the Engine’s public CLI for store inventory, offline plans,
installation and removal. The check presents the pinned revision and estimated
space requirements. A user action starts the transfer for the planned revision.
For an installation that needs no transfer, Studio passes `--offline` to the
same command. The Engine verifies local inputs from staging, the cache and
the store. If it reports that a download is required, Studio asks for a new
check before offering a transfer.
Studio sends SIGINT to the model CLI and keeps reading its events until the CLI
exits. It refreshes installed state from the store. A later attempt can use the
Engine’s staged data. The operation belongs to the app and stays available
when the window closes.

Models lists known conversions by precision. A check opens from one row or
from Add from Link. The confirmation includes any expected stop and restart.
A download can proceed while the Engine runs. If publication reports
`daemon_running` after that consent, Studio checks that the Engine is idle,
stops it and installs the verified files with the offline command. If the
Engine became active after confirmation, Studio keeps the files and waits
for a safe, explicit continuation. When a running Engine was unexpected,
Studio asks before stopping it. The public stop command drains any work
admitted between the idle check and the stop request. Studio restarts the
Engine after the attempt if it stopped it for this operation. An installed conversion supplies the request profile,
precision and advisory limit. The history field is optional for older entries.

Studio scans the selected Hugging Face cache locally and passes that same path
as `HF_HUB_CACHE` to the CLI. Under [S14](../validation/S14-model-info.md),
the scan limits entry count and depth, counts files by device and inode
and includes shared blobs once in the total. It reads no model metadata
files. Only supported models have repository actions.
The Engine’s offline plan determines whether a pinned bundle can install from
the cache. User consent can move one repository folder to the Trash. Studio
checks the folder identity and in-cache size again before the move and leaves
common blobs in place. Model changes block Studio’s cache removal while an
operation is active. The cache is also used by other applications, whose
activity is outside Studio’s operation tracking.

The isolated review profile supplies its own preferences, store and cache.
Its Trash operation moves files within that profile.
