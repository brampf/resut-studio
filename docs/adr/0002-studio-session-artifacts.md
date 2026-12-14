# 0002 Verify exported session images

Status: Studio implementation verified against the mock CLI. Live export waits
for Engine E3. Requirements UI-005 and DAT-003.

Studio places each export in an empty private child of its session directory. The
`artifact_export` reply must match the artifact metadata in the terminal result.
Studio opens the returned relative path beneath the staging directory without
following symbolic links. It checks the regular file's byte count and SHA-256
before preview. Save verifies the bytes again and atomically writes the user's
selected destination outside the staging directory. Studio retains three staged exports during the session
and clears its staging at launch. Export and save depend on the public
`artifact export` command.
