# 0004 Migrate preferences and publish verified session images

Status: implemented in S2. Requirements UI-005 and DAT-003.

Studio stores its configuration as one revisioned UserDefaults value. On
reading revision 1 it rewrites the value as revision 2 and drops empty
overrides, which already meant Engine defaults. Unknown revisions and
malformed stored values are preserved.

An export starts in a separate private staging directory. Studio verifies the
reply and file, then renames that directory into the published set. Publication
keeps up to three verified images. It removes failed stages and clears owned
session staging on the next launch. Saved copies use an atomic write to the
user-selected location outside staging. Cocoa and POSIX out-of-space errors
have a dedicated message. The Engine export contract reports destination I/O
as one class, so that message asks the user to check free space and access.
