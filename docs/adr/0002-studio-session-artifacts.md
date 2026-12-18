# 0002 Verify exported session images

Status: verified against the mock CLI and the Engine E3 release CLI.
Requirements UI-005 and DAT-003.

Studio places each export in an empty private child of its session directory. The
`artifact export` call receives the physical staging path from `realpath`.
Foundation may shorten a physical path to a symlink alias, which the Engine
rejects. The `artifact_export` reply must match the artifact metadata in the
terminal result.
Studio opens the returned relative path beneath the staging directory without
following symbolic links. It checks the regular file's byte count and SHA-256
before preview. Save verifies the bytes again and atomically writes the user's
selected destination outside the staging directory. Studio retains three staged
exports during the session and clears its staging at launch. Export and save depend on the public
`artifact export` command.
