# S6 qualification

Studio is a source-only release. The candidate and reviewer are named in
[PLAN.md](../../PLAN.md#s6--qualification-and-source-release-g9-g10).

## Checks run

| Tier | Result |
| --- | --- |
| Contract | All 36 retained schemas and fixtures match the pinned Engine files and [recorded digests](../../tests/fixtures/engine/v1/SOURCE.md). The contract tests check the labelled fixture outcomes. |
| Core and mock CLI | 33 passed, one real-Engine opt-in skipped, zero failures in direct XCTest. The preferences test reopens the stored configuration in a fresh instance. The symlinked staging test failed with `unsafe_path` when run with the previous export implementation and passed with the physical path passed to the CLI. |
| Build | arm64 Debug and Release built with Xcode 27.3 (27C47) on macOS 27.3 (26C62). The clean clone and extracted source archive built with the fallback below. Release declares a macOS 27.0 minimum. The app and core link only to each other and Apple system libraries. |
| UI build | The separate **Resut Studio UI Tests** scheme passed `build-for-testing`. The app uses the review bundle identifier and terminates if the isolated profile is absent or initialization fails. The suite waits for the profile marker before interacting and uses the mock Engine in the test bundle. |
| Hosted | [The workflow](../../.github/workflows/build.yml) uses `xcode-27`, which GitHub documents as macOS 27 on arm64 with Xcode 27. It can build and run the core suite at the declared deployment target. Hosted runs do not start for this account, so there is no hosted result. [GitHub runner inventory](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) · [availability announcement](https://blog.github.com/changelog/2026-10-15-xcode-27-runner-image-generally-available/). |

The [README test command](../../README.md#build-and-test) failed at the sandboxed
Swift macro loader. The in-process macro flags in [S4’s commands](S4-source-engine.md#commands)
allowed compilation. The normal runner then reached the sandbox denial for
`com.apple.testmanagerd.control`. Run the resulting bundle with
`xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'`
for the sandbox fallback. The build jobs used the same fallback macro flags
with the documented Debug, Release or UI build command. For UI compilation,
use `build-for-testing` in place of `test` in the UI command below.

## Reviewer runs

The ordinary Xcode core suite on `41ca6b9` ran 34 tests with one opt-in skip
and zero failures outside the sandbox. The reviewer ran the UI suite on
2026-12-18 with the mock Engine.

| Run | Result | Finding |
| --- | --- | --- |
| 1 · `41ca6b9` | 0 passed, 4 failed | Settings opened, but the path-field query did not match the label exposed through `AXTitleUIElement`. |
| 2 · `6a29dca` | 1 passed, 3 failed | Studio correctly refused to execute the mock copied by the sandboxed runner. The build now assembles the mock Engine inside the test bundle. |
| 3 | 3 passed, 1 failed | macOS exposes Preview, Metrics and Provenance as tabs to XCUITest. |
| 4 | 3 passed, 1 failed | The keyboard test assumed the prompt already had focus when Settings closed. It now reaches the prompt with Tab. |
| 5 | 1 passed, keyboard test only | The corrected keyboard journey passed. |

On `6a29dca` the reviewer confirmed that every control had one correct accessible
name, focus outlines were confined to the editable fields, and Settings paths
stayed in their rows. The follow-up aligns the single-line fields in both forms.
A complete UI run and a visual check of the alignment on the final candidate
remain with the reviewer.

On the alignment candidate, all 36 contract digests matched, and direct XCTest
ran 34 core tests with one opt-in skip and zero failures. Debug, Release and a
clean UI `build-for-testing` passed. Both bundled mock executables passed
signature verification. This session did not execute the UI suite.

## Build repeatability

Built `ec2bfbb` twice, from two fresh clones in different directories with
fresh DerivedData, using the README Debug build command and the sandbox
macro flags above. An extracted `git archive` of the same revision also built
without Git metadata or sibling checkouts.

Both Debug bundles had the same paths and symlink targets. Of 27 regular
files, 23 matched byte for byte, including the Info.plists, bundled schemas
and preview dylib. Three Mach-O files had the same UUIDs and signature
offsets. The app’s Debug dylib and embedded core framework differed in
object-file paths in the Debug symbol records and in signature bytes.
The app launcher differed only inside its code signature. The outer
`CodeResources` seal also differed. Both bundles passed
`codesign --verify --deep --strict`. The bundles are reproducible as builds
from source and are not byte-identical across directories.

## Support matrix

| Hardware and OS | Verified | Open |
| --- | --- | --- |
| Mac mini M5 Pro, 64 GB, macOS 27.3 | S6 build and CPU/mock checks above. S4 previously qualified two Standard source Engine builds for 256×256 FLUX.2 Klein 4B with BF16. [S4 review](S4-source-engine.md#review-result). | Candidate real Engine, UI, VoiceOver and second-account qualification. |
| Mac mini M5 Pro, 64 GB, macOS 27.2.1 | S2 previously generated both FLUX.2 Klein 4B and Z-Image-Turbo with BF16, supported CLI revision 1. [S2 GPU evidence](S2-generation-client.md#gpu-core). | S6 candidate runtime. |
| macOS 27.0, other macOS 27 builds and earlier Apple Silicon chips | Deployment target is 27.0. | Physical support unverified. Hosted macOS 27 is documented by GitHub and has no run result. |
| Other configurations | The mock exercises Minimal without telemetry and optimized U4 capabilities. | Real Minimal without MCP, U4, U8 and other Engine variants remain unverified for Studio. Intel and macOS earlier than 27 are outside the build target. |

## Reviewer checks

**Core and UI.** On the candidate in a logged-in macOS session, run the
[README test command](../../README.md#build-and-test) with GPU opt-in unset.
Quit any open review copy first. Run the UI suite once, rerunning only to check
a fix. The suite creates its own
blank preferences, session, mock Engine state and PNG destination.

```sh
xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio UI Tests' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/UITestDerivedData \
  test
```

**Accessibility.** Use the [isolated mock profile](S4-source-engine.md#debug-screenshot-states).
Record the following with the actual appearance and settings used.

- **VoiceOver.** In first run, read the status, instructions, README link and
  chooser in order. With the mock connected, traverse Engine actions, model,
  prompt, dimensions, seed, Generate/Cancel, job status, tabs and Save PNG.
  Check Settings field labels and errors, and the busy Stop dialog’s title,
  explanation and controls. Verify focus returns after dismissing the dialog.
- **Keyboard.** Tab and Shift-Tab through the main window and Settings. Check
  focus on each editable field, a stable left-aligned multiline prompt, and a
  long Settings path that stays in its row with the end reachable. At minimum
  width, check the shared left edge of the single-line fields and full labels.
  Check Command-Return,
  Command-period, Command-S, and Escape from chooser and Stop confirmation.
  In Settings, submit an invalid budget and correct it. The old error clears
  as soon as the field is edited.
- **Appearance and text.** Check prompt, focus, errors, disabled actions and
  estimated/unavailable metrics in light and dark. Resize to minimum width and
  inspect readability with larger text and increased contrast on a session
  already configured for them. With reduced motion already enabled, inspect
  progress feedback and tab changes. Studio uses native progress indicators
  and has no custom transitions. Record unavailable configurations as open.

**Second account and real Engine.** In a separate account on the reference Mac,
use a clean checkout and build from the README. Verify the app and About
identity. Follow the [S4 isolated two-build procedure](S4-source-engine.md#opt-in-review-with-two-real-source-builds)
under the shared `$RESUT_GPU_LOCK` with verified local models. From first run,
select the first build, generate and save. Switch to a compatible newer build
and compare the saved PNG, model list, and earlier jobs as documented there.
Run the README CLI version example against the selected executable and paste
the copied generation invocation after inspecting it. Repeat a 256×256
generation with a compatible Minimal build and check job progress and the
missing telemetry message. Exercise generation in an already offline session
and record the process and network observations. Remove the review app and
its data using the README and any disposable Engine roots using the Engine README.

For the opt-in core GPU suite, supply the existing lock, verified BF16 store
and the absolute path to the compatible CLI. Run from the Studio root:

```sh
(
  set -e
  : "${RESUT_GPU_LOCK:?Set to the existing shared GPU lock file}"
  test -f "$RESUT_GPU_LOCK"
  printf 'Absolute path to the compatible resut CLI: '
  IFS= read -r engine_cli
  printf 'Absolute path to the verified BF16 store: '
  IFS= read -r engine_store
  mkdir -p build
  review_root="$(mktemp -d "$(pwd -P)/build/s6-gpu.XXXXXX")"
  lockf -k "$RESUT_GPU_LOCK" env \
    TEST_RUNNER_RESUT_STUDIO_REAL_ENGINE=1 TEST_RUNNER_RESUT_STUDIO_TEST_ROOT="$review_root" \
    TEST_RUNNER_RESUT_STUDIO_TEST_CLI="$engine_cli" TEST_RUNNER_RESUT_STUDIO_TEST_STORE="$engine_store" \
    xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
      -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
      -only-testing:ResutStudioCoreTests/RealEngineTests test
)
```

**Replacing Studio (REL-015, AT-22).** Use the copy, review bundle identifier
and isolated home in the [S4 procedure](S4-source-engine.md#opt-in-review-with-two-real-source-builds).
Apply the selected Engine path and overrides, save a PNG outside the cache,
and record `shasum -a 256` for the CLI and saved PNG. Quit the copy, move it
aside, and run the README Debug build command with a fresh
`-derivedDataPath build/RebuiltDerivedData`. Use the same S4 `ditto`, `plutil`
and `codesign` commands on the new product to place it at the same review app
path. Reopen it with the original isolated home and identifier. Check the
selected Engine path and each override in Settings and compare the two file
digests. Delete the review domain only as described in S4.

## Source and history audit

Enumerated each tree from `git log --all --format=%T` and every reachable
object from `git rev-list --objects --all`. Cross-checked the set of unique
blobs using `git cat-file --batch-check`, then read every blob and checked
the current tree independently. The scope includes all local branches and
remote-tracking refs, checked against the refs advertised by the private remote.
It covers reachable history. No history was rewritten.

Before scanning, synthetic positives verified recognition of a token, a
private-key header, an absolute home path, an email, a hostname and a rights
notice. A synthetic JPEG verified display of a path in its pixels and
extraction of an email from metadata. Apple Vision OCR returned an error in
the sandbox. All 25 historical JPEGs were read visually at full size and
checked with ImageIO metadata extraction and binary string searches.

- No credentials in use were identified. The two private key hits are the
  intentionally public Ed25519 test keys documented in the retired S3 release
  fixtures. The historical archives are synthetic. The valid gzip copies
  contain one text file. The deliberately damaged copy fails decompression
  and matches the pinned upstream tamper fixture byte for byte.
- One public request fixture uses an example home path for literal argument
  handling. Commit metadata contains configured authorship and attribution.
  No personal paths or account data were identified in screenshot pixels.
  All 25 screenshots carried an embedded display ICC profile. The reviewer parsed
  its `mmod` tag and found the display's make, model and a non-zero serial field,
  which is a device identifier. The screenshots in the current tree were converted
  to sRGB and stripped of profile and Exif metadata. The earlier versions remain in
  the reachable history and must be resolved before publication (decision owner).
- The release tree contains no weight files, standalone Engine binaries,
  external source submodules or package lockfiles. Checked the current asset
  and dependency list against the source tree, build project and linked
  frameworks. Checked 81 historical and current vendored blobs against 153
  public Engine file/revision pairs and the source records. Historical
  validation screenshots depict Studio and original test outputs generated
  from the recorded prompts. See the [dependency inventory](../../THIRD_PARTY_NOTICES.md).

## Release checklist

| ID | Evidence or open action |
| --- | --- |
| REL-001 | S4 exercised independent Engine updates. Release tag and changelog version entry open with user. |
| REL-002 | [Compatibility policy](../../README.md#get-and-choose-the-engine) and [changelog](../../CHANGELOG.md). |
| REL-003 | [Pinned public contracts](../../tests/fixtures/engine/v1/SOURCE.md) and core checks above. |
| REL-004 | Source-only. After approval, user creates the annotated `v0.1.0` tag and GitHub Release with notes and generated source archives. |
| REL-005 | [Checks run](#checks-run). Hosted run and candidate reference checks open with user and reviewer, respectively. |
| REL-006 | [README](../../README.md) followed in a clean clone and source archive as far as the sandbox allows. Independent run open with reviewer. |
| REL-007, REL-009, REL-010, REL-014 | Retired. |
| REL-008 | [Hosted workflow](../../.github/workflows/build.yml). Passing run and immutable tag on reviewed `main` open with user. |
| REL-011 | [Workflow permissions and SHA pin](../../.github/workflows/build.yml), [audit](#source-and-history-audit). Earlier screenshot versions in history and repository settings open with user. |
| REL-012 | Core checks cover incompatible versions and revisions and selection rechecking before generating. |
| REL-013 | [Two-build S4 evidence](S4-source-engine.md#review-result). Candidate stop confirmation and two-build check open with reviewer. |
| REL-015 | Core preference round trip passed. [Replacement check](#reviewer-checks) open with reviewer. |
| REL-016 | [Build](../../README.md#build-and-test) and [update/removal](../../README.md#update-or-remove-studio) documented. Second-account build and removal open with reviewer. |
| REL-017 | Build metadata shows arm64 `Resut Studio.app`, `de.brampf.resut.studio`, version `0.1.0`. About check open with reviewer. |
| AT-15 | Mock and contract checks passed. UI run and accessibility open with reviewer. |
| AT-16 | Independent [clean build](#build-repeatability), S4 update and compatibility tests. Candidate reference check and published release open with reviewer and user. |
| AT-18 | [Provenance](../provenance/sessions.md), [notices](../../THIRD_PARTY_NOTICES.md) and [audit](#source-and-history-audit). Earlier screenshot versions in history open with user, independent sign-off with reviewer. |
| AT-21 | S4 source-build result and [second-account check](#reviewer-checks) open on candidate with reviewer. |
| AT-22 | S4 Engine switch passed. Candidate switch and Studio replacement open with reviewer. |
| AT-25 | Workflow and history review recorded here. Hosted and reference passes and publication review open with user and reviewer. |
| AT-26 | Build identity and mock Minimal check passed. README CLI example, About and real Minimal without MCP open with reviewer. |

U3 remains with the user for final icon and name review. U4 covers
publication, changing visibility, the tag, release and repository settings.
At publication, protect `main` with PR review and the verified CI check,
restrict updates/deletions and unauthorized creation of `v*` tags, enable
immutable releases where available, and enable secret scanning and push
protection where available. Keep default Actions permissions read-only.
[GitHub immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases).
