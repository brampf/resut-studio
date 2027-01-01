# 0003 Recover acknowledged jobs and reproduce requests

Requirements UI-002, UI-004, UI-005 and UI-007.

Studio submits each generation once. The queued event supplies the durable job
ID. Each stream must deliver increasing sequence numbers. When a watcher
breaks, Studio tries `job wait` once for that ID, skips replayed events and uses
`job status` for the durable outcome if waiting fails. During a restart it
polls the acknowledged ID within the original watch deadline. An interrupted
job stays interrupted. A missing acknowledgement tells the user to check the
Engine's jobs. Retry requires an explicit action and a structured error with
`retryable: true`.

Studio checks Engine status and refreshes the model list when activity changes and Studio is free.
It does not track other apps’ jobs to completion. The waiting count appears only while Studio’s own job is in line.
Create starts a stopped Engine. Stopping is explicit.

Elapsed time starts before Studio prepares the Engine. The separate job duration uses the Engine’s
timestamps for joining the queue and returning a result.

The last successful preview carries the Engine's effective settings, result
build and PNG digest. Both copy actions use the exact submitted revision 1
request. The terminal invocation also includes the configured CLI path and its
allowlisted overrides. It quotes literal values and creates and removes a
private request file. Only the user's shell runs the copied text. Studio
continues to call the CLI with argument arrays. Reproduction assumes the same
Engine build, model conversion and serving configuration.
