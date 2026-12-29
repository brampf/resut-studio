# 0009 Use verified cached models directly

[ADR 0011](0011-full-models-only.md) supersedes this ADR’s guidance on
creating and selecting smaller versions and recalling their history.

The owner’s 2026-12-20 decision for S13 supersedes the acquisition,
readiness and ownership rules of [ADR 0008](0008-model-management.md)
and the S12 local import flow. UI-014–016, NFR-005 and REL-013 apply.
The [public Engine contract](../../tests/fixtures/engine/v1/SOURCE.md)
is revision 1 at `bb9fe9f`. Studio and Engine version numbers stay unchanged.

## One inventory for Models and generation

When stopped, use `model list --events jsonl` for cancellable verification
and progress. When running, use `capabilities --json` for verification and
live limits. The daemon keeps its starter’s cache location. An event stream
always uses the invoking environment, so using it to drive a live picker
could promise a model the daemon cannot serve. Restart the Engine after a
cache configuration change.

Launch, activation and Refresh Models share one in-flight check. Studio
keeps the previous selection until a complete reply arrives. The first
check can be cancelled and retried. Quick checks reuse Engine receipts.
There is no forced rehash, periodic snapshot scan or background plan per
model. A visible Models window also refreshes cache accounting when
availability changes. A full refresh asks for pinned inspection details
on error rows. Only the Engine decides whether a pin is usable.

The precision states `available`, `loading`, `resident` and `unloading` all
mean **Ready**. Only an actual inventory check can show verification.
During creation, keep the current picker data and retain the latest
inventory reply, including the creation preflight. Use the live preflight
for the exact request. Publish the retained reply after success, failure
or cancellation and check again for subsequent changes.
An absent model shows **Not downloaded**.
An error without a usable version warrants repair or an access check.
Cache size, staging bytes, a matching folder and a zero-transfer plan
cannot establish readiness. A packed version can be the only ready version.
Use its own profile, precision and memory advisory. Keep the prior selection
when possible. If it disappears, announce another ready version of the
same pin, the first available model or the need to choose a model.
A pending Create still checks the exact requested pin and precision.
History keeps its existing keys and restoration rules.

Older 0.3.0 replies may lack all ownership signals. Keep decoding existing
generation capabilities. Show a rebuild and restart message and disable
model acquisition and private removal until ownership can be established.
With no usable model, **Update the Engine** leads to Settings.

## Repair decisions

The Engine reports `integrity_failed` for both missing and conflicting
files. For a pinned inspection failure, check the named `context.field`
entry in the selected snapshot using directory-relative metadata. Reject
unsafe components and parent links. A missing entry offers **Download
Missing Files…** for online models, with the amount deferred to the plan.
An occupied entry, including a link, prevents replacement. Explain the
conflict and offer the existing confirmed repository Trash action before
reacquisition. If the pin cannot be located safely or inspection reports
an access failure, show the diagnostic and **Refresh**. Never parse the
message, read weights, infer readiness from local files or replace them.
Link plans respect the same repair guidance.

## Changes and consent

FLUX.2 and Z-Image offer a full-quality download with the pinned snapshot
size from [Engine E5 validation](https://github.com/brampf/resut-engine/blob/bb9fe9f/docs/validation/E5-cache.md).
A link also requests full quality. Confirm the current plan’s actual
transfer, license and space before acquisition. A zero-transfer operation
uses `--offline`, for example to finish a staged download. Only the user
can obtain FLUX 3 under the publisher’s terms. Studio offers no folder
selection, token entry, import or BF16 conversion. Link to the model
page for acceptance. **Copy Command** copies an `hf download` command
with a validated full revision and `--exclude "variants/*"`. The user
runs it independently. [Validation](../validation/S13-cached-models.md)
records the command and file-list checks.

8-bit and 4-bit versions are optional private files. Their size comes
from the chosen plan. Explain lower memory use and possible quality loss.
Show license and transfer details only when downloading for these versions.
Keep the download revision in the terms link’s help. ADR 0008’s
cancellation, resume, idle check, stop consent and restart rules continue to apply. A shared download can finish
with the daemon running. Private publication may require a restart.

Count private `store_bytes` plus `partial_bytes` once. Originals and
private versions are already included in the store total. Display the
selected shared snapshot’s logical `cache_bytes` separately. [S14](../validation/S14-model-info.md)
limits Models to the Engine catalog. Keep the all-apps cache total in Storage
settings, using the bounded scan with file identity deduplication.
Never sum logical snapshot sizes as private use.

Only a separately confirmed, validated Move to Trash can remove a shared
repository. Private removal uses the Engine CLI. Existing private BF16
takes precedence and suppresses shared verification, so its removal
confirmation makes no promise about an unseen snapshot. Recheck and report
the surviving source or loss of availability. Retain the shared-file
warning, identity checks and isolated review Trash from ADR 0008.
