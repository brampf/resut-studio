# 0008 Model management

Requirements UI-014 to UI-016, NFR-005 and REL-013.

Studio uses the Engine’s public CLI for store inventory, offline plans,
installation and removal. The check presents the pinned revision and estimated
space requirements. A user action starts the transfer for the planned revision.
For an installation that needs no transfer, Studio checks again and uses the
Engine’s local-only snapshot import and conversion commands. If local files
change, Studio asks for a new check. The release CLI exposes resumed staging
through its download command. An already authorized download can resume
through that command, and a local-only installation needs a cache snapshot
or installed originals.
Studio sends SIGINT to the model CLI and keeps reading its events until the CLI
exits. It refreshes installed state from the store. A later attempt can use the
Engine’s staged data. The operation belongs to the app and stays available
when the window closes.

When publication or removal reports `daemon_running`, Studio presents one
choice for the stop, change and restart. Immediately before stopping, Studio
checks the selected daemon’s status and leaves a busy daemon serving its jobs.
The public stop command drains any work admitted between that check and the
stop request. Studio restarts the Engine after the attempt if it stopped it
for this operation. An installed conversion supplies the request profile,
precision and advisory limit. The history field is optional for older entries.

Studio scans the selected Hugging Face cache locally and passes that same path
as `HF_HUB_CACHE` to the CLI. The scan limits entry count, depth and metadata
reads. It counts files by device and inode, includes shared blobs once in the
total and reads recognized metadata through physical paths within the cache.
The Engine’s offline plan determines whether a pinned bundle can install from
the cache. User consent can move one repository folder to the Trash. Studio
checks the folder identity and in-cache size again before the move and leaves
common blobs in place. Model changes block Studio’s cache removal while an
operation is active. The cache is also used by other applications, whose
activity is outside Studio’s operation tracking.

The isolated review profile supplies its own preferences, store and cache.
Its Trash operation moves files within that profile.
