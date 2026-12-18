# 0005 Engine release verification and trust

> **Superseded 2026-12-18.** The Engine is released as source only, so Studio has no
> Engine package to verify. S4 removes the code described here.

S3 implements the verification portion of REL-003, REL-009, REL-012 and
AT-23 against the Engine public README and ADRs 0002 and 0021 at `9cebce0`.
The release inputs and byte hashes are in the [Engine source record](../../tests/fixtures/engine/v1/SOURCE.md).

## Publisher and discovery

The only publisher identity is the Engine product `resut-engine` in
`brampf/resut-engine`. Studio's release discovery reads that repository's
GitHub Releases API and constructs HTTPS asset URLs from the official
repository, a parsed `v<SemVer>` tag and exact basenames. API redirects are
refused. GitHub's listing, tag and asset names are discovery hints. Studio
uses explicit prerelease opt-in for both listing and verification. Candidates
are ordered by SemVer, and S4 must select the highest compatible
authenticated offer. Bind the signed tag to the GitHub candidate and use the
signed archive name on that same release.

Studio verifies the detached 64-byte Ed25519 signature with CryptoKit over
the original manifest bytes, including whitespace. It tries the local pins
before reading any manifest fields, then requires the authenticated key ID
to name the verifying pin. Both revision 1 documents are bounded at 64 KiB
and validated as UTF-8 with unique member names and closed schema shapes.
The verifier checks the signed product, repository, tag, version, host,
interface revisions and archive build identities. The default Studio
policy admits compatible 0.1.x builds with CLI, IPC and discovery revision 1.
The exclusive ceiling is expressed as `0.2.0-0` so enabling prereleases
still excludes all 0.2.0 builds, consistent with the CLI compatibility check.

The trusted set is compiled into Studio. It starts empty and fails closed
with “No trusted Engine release pin configured.” G10 must provision a
reviewed product-dedicated pin through an authenticated Studio distribution
or independently authenticated recovery channel. An offered release supplies
neither pins nor rotation or recovery authority. Release mode denies both
published fixture public keys even under new labels or IDs. Only the test
harness supplies fixture pins through an internal Debug entry point. The
Release build excludes that entry point.

## Clock and checkpoint

Freshness uses the local system UTC clock and the half-open issue and
expiry window. It assumes the system clock is reliable. The validity
interval has a maximum lifetime of 30 days and must fit inside the pin's
window. The sequence must meet the pin's floor. An eligible offer must
advance both the version and sequence over the saved high-water mark.
A still-fresh offer can be replayed to a client with no checkpoint.
Expiry and the pin floor bound this exposure. Feed availability and
production key recovery require separate G10 qualification.

S3 reads the version and sequence as a single value provided by its caller.
S4 owns the protected `release-policy.json` in the managed Engine root. It
must reread and recheck the checkpoint under the installer transaction
lock and atomically advance it only after successful activation and health
verification. Keep that value across rollback, uninstall and pin rotation.
A compromised checkpoint requires explicitly authorized, independently
authenticated recovery. Discovery has no authority to alter it.

## S4 handoff

The archive verifier checks the signed basename, regular file type, exact
length and streaming SHA-256. These checks require the installer to control
the staging directory and preserve custody of the verified bytes through
extraction. S4 must implement bounded private downloads with documented
GitHub delivery redirects, quarantine preservation, safe bounded extraction,
payload and executable identity checks, receipts, and activation under the
managed transaction lock. Use Engine ADR 0002's version directories and
`current/bin/resut` launcher, an isolated managed endpoint, and the public
drain, lock and health commands. Preserve existing external installations
and support authorized rollback. Production use depends on a signed Engine
release and G10 trust provisioning.
