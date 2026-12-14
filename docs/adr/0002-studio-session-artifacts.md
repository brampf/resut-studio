# 0002 Verify exported session images

Status: Studio-side implementation at the S1 checkpoint. Live export is blocked
by E3. Requirements UI-005 and DAT-003.

Studio places each export in an empty private child of its session directory. The
export response must match the artifact metadata in the terminal generation result.
Studio checks the staged regular file's byte count and SHA-256 before preview.
Save verifies the staged bytes again and atomically writes the destination selected
in the macOS save panel. Studio retains three staged exports during the session
and clears its staging at launch. Export and save depend on the public
`artifact export` command.
