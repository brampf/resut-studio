# Resut Studio
## Product requirements and engineering charter

| Field | Value |
|---|---|
| Document revision | 1.6 |
| Date | 2026-12-05 |
| Status | Product requirements baseline derived from consolidated baseline v1.2; amended 2026-12-18: Studio and the Engine are released as source only |
| Product name | Resut Studio; claim: “Dreams made visible.” |
| Target platform | Native macOS on Apple Silicon; macOS 27 as initial development target |
| Reference system | Mac mini M5 Pro, 64 GB unified memory |
| License | MIT for original project code, subject to third-party license review |
| Language | English for all product artifacts and public interfaces and UI |

## Relationship to Resut Engine

The interface assumptions below refer to **Resut Engine Requirements**, revision 1.1, path `docs/requirements/Resut_Engine_Requirements.md` in `brampf/resut-engine`.

- Studio consumes the public CLI and machine-readable contracts per Engine API-001 through API-008 and REL-003. It declares supported ranges and uses the API-004 handshake before submitting work. UI-008 uses capabilities exposed at that interface and assumes Engine MOD-008 only for models that advertise them.
- The Engine is released as source only (Engine REL-004, user decision 2026-12-18). Users build it and select its `resut` executable in Studio. Studio does not download, install, update or remove an Engine.
- Studio supports Engine `>=0.3.0, <0.8.0` with CLI and discovery revision 1. Engine 0.5.0 adds Qwen-Image-2.1 Turbo and retires reduced-precision creation and generation.
- Studio launches the CLI as a subprocess. Its integration assumes documented CLI outcomes, with no Engine library linkage, direct IPC access, or shared writable database.

## 1. Purpose and product identity

Resut Studio is a small native macOS SwiftUI reference client and interactive user-testing demonstrator. All inference operations use the public Engine CLI. The app supplies basic generation controls and works with an Engine the user built from source.

Use **Resut** as the umbrella name and the product identifiers in section 13. “Dreams made visible.” reflects the dream-related naming inspiration and makes no claim about generated output or name exclusivity.

### 1.1 Normative vocabulary and provenance

MUST / MUST NOT are mandatory for the indicated scope; SHOULD is a preferred implementation principle, deviations require an ADR; MAY is optional. P0 = first complete release baseline; P1 = subsequent capability milestone; P2 = later, independently approved work. A gate is a prerequisite to the associated implementation or release, not evidence that feasibility has already been established.

Requirement IDs are stable. Each requirement below has an observable acceptance criterion. **C** = confirmed by the user or prior project decisions; **D** = derived specification detail proposed here; **G** = feasibility-dependent gate. Derived details are actionable defaults for technical design, not independently user-approved decisions. Changes to confirmed requirements require explicit approval; do not silently substitute another architecture or model.

### 1.2 Success criteria

- Use the public CLI to generate with both initial models, cancel and save output, with missing capabilities reported.
- Guide a user without an Engine to its official build instructions, then check the selected build's compatibility.
- A developer can clone a tagged Studio release, build it with Xcode and generate an image with a source-built Engine by following only the README.
- The repository can be built, tested, versioned and published independently as an MIT-licensed source project with documented third-party obligations.

Freeze numeric release thresholds for workflows under test before evaluating candidate changes.

## 2. Scope and release boundaries

P0 covers native human testing of the two initial text-to-image models with a source-built Engine. Installing or updating Studio or the Engine from within the app is out of scope. Editing, multi-reference conditioning and LoRA controls are P1 and depend on advertised model capability. The app does not orchestrate performance comparisons, train models, edit workflows or manage creative projects.

## 3. System boundaries and architecture

The independently built app uses the configured CLI executable for inference and consumes public results and artifacts. The app owns its preferences. Its bundle does not embed an Engine.

### Architecture requirements

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| ARC-001 | P0 | C | Studio MUST use SwiftUI for the native macOS app and delegate generation through the public CLI. *(rewritten for independence)* | Native arm64 build and generation through a compatible CLI, with no MLX or other tensor runtime linked into the app. |
| ARC-002 | P0 | C | Studio MUST have its own repository and release cycle and integrate through documented external interfaces. *(rewritten for independence)* | Build without sibling checkouts; the app passes tests against a CLI fixture. |
| ARC-003 | P0 | C | The app MUST use the common job interface and advertised capabilities for both initial architectures. *(rewritten for independence)* | Both model architectures execute through the same app job integration without model-specific branches. |
| ARC-006 | P0 | C | Studio MUST run natively on arm64 macOS without Python, Rosetta or cloud inference. *(rewritten for independence)* | Generate offline after provisioning on the reference system; inspect the built app and process tree. |

## 4. Engineering charter: clean room, licensing and decision records

Apply the clean-room workflow to implementation and fixture work. Use documented public interfaces and sanitized fixtures to establish application behavior.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| GOV-001 | P0 | C | Separate research/specification and implementation roles. Implementation agents receive sanitized functional/mathematical specs and permitted reference artifacts, not target source code, translated code or copied implementation tests. | Document role, inputs, access boundaries, agent sessions, source revisions and handoff hashes. Review sample implementation history against allowed inputs. |
| GOV-002 | P0 | D | Research agents may inspect relevant source where lawful and authorized, but must not pass expressive code, line-by-line pseudocode translations, screenshots of source or copied comments to implementers. Prefer published specifications and executable black-box reference tests. | Clean-room input register and reviewed handoff; flag prior exposure and unresolved provenance; do not label a compromised process verified clean-room. |
| GOV-003 | P0 | C | Original Studio code MUST be MIT licensed. Third-party dependencies and any model assets retain their licenses. Do not bundle weights by default or distribute material with incompatible terms. *(rewritten for independence)* | The repository has LICENSE, notices and dependency/license inventory, with a rights review of everything in the published source tree and its history. |
| GOV-004 | P0 | D | Maintain versioned source register, ADRs, requirements traceability, build/test evidence and change log. Cite upstream document revision or commit and access date when used. | Every substantial algorithm/optimization ADR cites specification or experiment; unresolved decisions explicitly recorded. |
| GOV-005 | P0 | C | Studio MUST measure before optimizing and retain reproducible baseline and candidate evidence, measured effects and applicable reference and quality checks. *(rewritten for independence)* | Candidate change has baseline, candidate commit, identical suite revision, results and explicit acceptance decision. |
| GOV-006 | P0 | D | Studio MUST review app dependency and asset licensing separately from code provenance, including applicable notices, generated artifacts and patent or usage restrictions. *(rewritten for independence)* | Release checklist signed off; unresolved material rights issue blocks release. |

A clean-room process is an engineering safeguard, not a guarantee of legal immunity or proof of non-infringement. Prior model training exposure cannot be reliably certified. Legal review is required if provenance or redistribution rights remain uncertain. Maintain physical/context isolation of agent sessions and do not give implementation agents the research source corpus. Public interface documentation and approved library APIs are permitted implementation inputs; the exact boundaries are recorded before implementation.

## 10. UI product (native demonstrator)

A small, native macOS SwiftUI application for human testing of the same capabilities exposed to external clients. It has no internal tensor runtime, no benchmark orchestration, no dedicated benchmark lab and no creative project-management platform. It need not launch automatically with the daemon. CLI remains the detailed-control interface.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| UI-001 | P0 | C | Independently built SwiftUI macOS app; use configured Engine CLI executable through argument arrays and machine-readable responses, not direct library/IPC access. | UI integration tests with mock CLI; replacing CLI path with compatible release works without recompiling UI. |
| UI-002 | P0 | D | Discover engine version/capabilities and status, configure CLI path, start and stop the Engine on explicit user action, handle missing/incompatible installation. Creating an image is an explicit action that starts a stopped Engine. Stopping stays separate. Without an Engine, point to the official source-build instructions. *(amended 2026-12-18 and, by the user, 2026-12-19)* | Fresh launch without Engine gives instructions; supported installation connects; incompatible version reported. |
| UI-003 | P0 | C | Minimal generation view: prompt, model, resolution, seed, supported parameters/profile, generate/cancel, image preview and save/export. Advanced parameters visible only when supported; full control stays CLI. | Generate both P0 models, preview output, cancel job, save PNG. Unsupported parameters unavailable. |
| UI-004 | P0 | D | Show queued/running/terminal status, stage/step progress, elapsed time and available basic runtime metrics; maintain responsiveness and show useful errors. | Fake long job updates without blocking UI; Minimal engine still works with absent telemetry marked unavailable. |
| UI-005 | P0 | D | Show effective settings and basic output provenance; retain last successful output for session; no project/gallery database required. | User can copy reproducible request JSON or CLI invocation; save output does not mutate source artifact. |
| UI-006 | P0 | C | No Benchmark dependency or engine comparison UI. No account/cloud requirement, editing suite, model workflow builder or training UI. | Release dependency audit and feature review. |
| UI-007 | P0 | D | Native accessibility, keyboard navigation, useful labels, standard macOS controls and clear focus; English UI. | Keyboard-only basic workflow and VoiceOver label smoke test. |
| UI-008 | P1 | C | Demonstrate supported image editing, multi-reference and LoRA capabilities through unchanged CLI-first integration pattern. | Capability-based UI controls pass request fixtures for supported model only. |
| UI-009 | P0 | C | Studio MUST NOT download, install or update itself or the Engine. *(user decision 2026-12-18)* | Network inspection shows no update check or software download. |
| UI-010 | P0 | D | Show Studio's version and the selected Engine's version, build variant and compatibility, with actionable errors. Generation works offline. *(amended 2026-12-18)* | Incompatible and missing Engines are reported with the next step; generation works without a network. |
| UI-011 | P0 | C | Keep a local history of recent prompts with their settings. Selecting an entry restores the prompt and settings without generating and shows its image. Studio stores a small preview per entry and reads the full image from the Engine’s job. The image in progress is the first entry, with its steps, and can be selected again at any time. Progress and Cancel do not appear beside other images. The user can delete one entry or all, including the previews. *(user, amended 2026-12-19 and 2027-01-01)* | History and previews survive a restart, stay on this Mac and are gone after deletion. An entry whose image the Engine no longer has stays usable and says so. History from earlier versions still loads. |
| UI-012 | P0 | C | Offer common aspect ratios and sizes that the selected model accepts, next to custom width and height. Keep the size when the model changes, unless the new model cannot make it. Mark sizes that exceed the Engine's memory estimate. *(user, 2026-12-19, amended 2027-01-01)* | Every offered size is valid for the model's reported limits. A size that all models support survives every model change. |
| UI-013 | P0 | C | The generated image can be dragged to Finder or another app as a PNG. *(user, 2026-12-19)* | The dropped file is byte-identical to the verified artifact. |
| UI-014 | P0 | C | One panel, opened from an always visible toolbar button, shows the Engine state with its switch and lists only supported models. Selecting a model shows its details. It shows BF16 readiness, file locations, originals and partial downloads. List Qwen-Image-2.1 Turbo before base in Models and model lookup when the Engine lists both. Show each Qwen revision’s own research terms and user-run setup command. For validated models it summarizes relative speed, strengths and limits, the token limit per description when known and image use with a license link. The prompt shows the Engine’s token count and limit when available. Create stays enabled for ignored text and is disabled for a current refusal. Show each model's size. Show the largest fitting BF16 preset when the Engine gives an estimate, and warn if not every offered size fits, also before a download. A model with only 8-bit or 4-bit files uses the normal download or publisher setup. List each private version with its size and a removal action. Label 8-bit and 4-bit versions and explain that Studio no longer uses them. Shared Hugging Face cache sizes are separate from Resut disk use. Studio previews a local Engine download plan before explicit acquisition and shows progress, cancellation and resumption. Targeted store removals require confirmation. If the daemon must stop, Studio asks for consent, checks that the daemon is idle and restarts it if Studio stopped it. A first-use session without a ready model leads to the panel. *(user, 2026-12-19, amended 2026-12-20)* (amended 2026-12-29 and, by the user, 2027-01-01) | On Engine 0.5.0, compare live and stopped model information and both pinned Qwen commands. A reduced-only model offers download or publisher setup and private removal. Plan, cancel and resume a BF16 download. Verify targeted removal preserves the cache and required stops wait for consent. |
| UI-015 | P0 | C | The picker lists ready models by name. Recommend the 8-step Qwen-Image-2.1 Turbo ahead of the 40-step base when both are ready. Discover both by Engine inventory, preserve a ready model selection and recall base history with its exact base revision. Generation explicitly sends BF16 with its advertised profile and uses the BF16 size limits and the Engine's memory estimate. Either verified shared cache BF16 or private BF16 can serve a model. A saved reduced precision gives way to BF16 of the same model if ready, then to the first ready model or the empty picker. Older history remains readable and details show its recorded precision. Recalling a reduced-precision entry restores its settings for BF16 and warns that the image can differ. New history, reproduction and provenance preserve the submitted BF16 settings. Studio saves the exact repository@revision selected in Model or activated by history recall. Automatically reloading a history image preserves the current prompt and model. At launch it restores the saved selection if ready when the first ready inventory arrives and before prompt editing starts. Otherwise it uses the usual fallback. A fallback never replaces the saved choice or switches back to it automatically while the fallback remains ready. *(user, 2026-12-19, amended 2026-12-20)* (amended 2026-12-29) | Check both, either or neither Qwen snapshot on Engine 0.5.0, base history recall and the base-only Qwen catalog on Engine 0.4.0. List 8-bit first in older Engine capabilities and verify the BF16 request and budget warning. Check fallback with a saved 8-bit choice and with only 8-bit installed. Recall an older entry and verify its original precision, restored settings and change notice. Verify startup with ready, missing, incomplete, unknown and absent saved choices, including an initially empty inventory. Verify that a later refresh keeps a ready fallback and that prompt editing and explicit choices end startup restoration. Check that automatically reloading a history image preserves the active and saved models. |
| UI-016 | P0 | C | Storage settings show the total size of the shared Hugging Face cache and can select the same cache used by the Engine CLI. Models offers file actions only for supported models. After separate confirmation, Studio can move a validated repository for a supported model to the Trash, preserving common blobs. *(user, 2026-12-19, amended 2026-12-20)* | Synthetic caches cover shared blobs and unsafe links. Removal targets only the confirmed direct repository folder. |

## 11. Evidence, persistence and data contracts

Studio owns app preferences. It consumes only public CLI outputs and artifacts for generation and provenance. UI-005 governs the session output and user exports.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| DAT-003 | P0 | D | Studio MUST write its local data atomically, handle data/schema revisions, bound staging/storage and implement retention and recovery without automatically deleting user exports. *(rewritten for independence)* | Crash recovery, old/unknown schema and disk-full tests; referenced artifacts retained and preferences preserved. |

## 12. Nonfunctional requirements

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| NFR-001 | P0 | C | Studio MUST validate on the M5 reference system, with macOS 27 as initial development target. Establish minimum supported macOS and verified older Apple Silicon support by testing. *(rewritten for independence)* | Test on physical reference system and publish verified and unverified hardware/OS matrix. |
| NFR-003 | P0 | C | Studio MUST use repeated controlled measurements for performance improvements, with no unacceptable quality or memory regression. *(rewritten for independence)* | Before/after results with the same workflow suite and documented gate decision. |
| NFR-004 | P0 | D | Studio MUST avoid silently truncated success, uncontrolled retry, corrupt local data or unbounded operations/storage. *(rewritten for independence)* | Test resource refusal, disk full, missing files, cancellation and process crash across CLI integration and save paths. |
| NFR-005 | P0 | D | Studio MUST default to local inference, use safe file and process access, and send no cloud telemetry or update checks. Model downloads and changes to model files in the store or cache require explicit user actions. Local verification may record private Engine receipts. Studio limits the cache scan to file system metadata and does not execute model files. *(user, 2026-12-19, amended 2026-12-20)* | Offline generation and download planning work without a transfer. Synthetic cache tests cover bounded scans and removal safety. |
| NFR-006 | P0 | C | Studio MUST build and run as a native arm64 app without Python. *(amended 2026-12-18)* | Inspect the architecture and dependency inventory of a clean source build and run it. |
| NFR-007 | P0 | D | Studio MUST keep modular interfaces, bounded and audited unsafe/FFI use if present, pinned dependency lockfiles, deterministic test fixtures and accurate reporting. *(rewritten for independence)* | Code review, formatter/linter/tests, FFI safety notes where applicable and reproducible build instructions. |
| NFR-008 | P0 | C | Release-ready MIT GitHub repository with English documentation, versioning and changelog. Releases are source-only, so Apple Developer ID signing, notarization and update signing do not apply. *(amended 2026-12-18)* | Release checklist; no instruction to disable system-wide security. |
| NFR-010 | P0 | D | Studio MUST base every public capability claim on testing. *(rewritten for independence)* | The published support matrix lists tested models, features, precision, limitations and verified hardware for compatible CLI releases. |

## 13. Repository and release organization

Repository `brampf/resut-studio`. Public application `Resut Studio.app` and bundle ID `de.brampf.resut.studio`. The name and icon are decided *(user, 2026-12-18)*. The icon is a closed eyelid in layered paper with lashes, drop and spiral after the Eye of Horus, following the project’s dream-related Egyptian naming theme. No formal trademark clearance was made.

The bundle identifier prefix is `de.brampf.resut`. GitHub owner is `brampf`. This repository is public since 1 January 2027 (user decision). Do not register names or publish releases without authorization. Initial product version is `0.1.0`, tagged `v0.1.0`. The document revision is independent of the product version. Internal implementation names may remain descriptive; the app and its interfaces use the product names in this section.

```text
resut-studio/
  macOS/  Tests/  fixtures/  docs/  .github/workflows/
  README.md  CHANGELOG.md  LICENSE  THIRD_PARTY_NOTICES.md  CONTRIBUTING.md  SECURITY.md
```

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| REL-001 | P0 | C | Studio MUST release independently under SemVer and tags `vMAJOR.MINOR.PATCH`. *(rewritten for independence)* | Verify its tags and changelog and exercise a compatible Engine update without a synchronized app release. |
| REL-002 | P0 | D | Adopt pre-1.0 explicit compatibility policy: breaking public changes bump minor and document migration; compatible fixes bump patch; after 1.0 apply SemVer normal public API rules. | Changelog and compatibility table accompany every contract change. |
| REL-003 | P0 | D | Studio MUST use public CLI contracts and declare supported ranges without source submodules. *(amended 2026-12-18)* | Test documented compatible CLI fixtures, and reject incompatible versions. |
| REL-004 | P0 | C | Studio releases MUST be source-only: an annotated SemVer tag and a GitHub Release with release notes in the official repository. Studio MUST NOT publish app binaries, Engine binaries or model weights. *(user decision 2026-12-18; replaces the app download)* | The release page carries notes and the source archives GitHub generates from the tag, with no uploaded binaries. The tagged source builds as documented. |
| REL-005 | P0 | D | Studio MUST run independent unit, contract, integration, formatting/linting and supported configuration checks. Use physical Apple Silicon for real model/GPU claims. *(amended 2026-12-18)* | CI distinguishes physical and hosted tests; reference-system results gate release. |
| REL-006 | P0 | D | Studio README MUST cover prerequisites, building from source, connecting a source-built Engine, quickstart, tested model and CLI compatibility, reproducible CLI examples, offline use, updating and removing a build, security boundaries and limitations. *(amended 2026-12-18)* | Independent reviewer follows the documented clean source build. |

### 13.1 Source-only releases

The user decided on 2026-12-18 that Studio, like the Engine, is released as source code for others to build. This replaces the earlier design of an app download, managed Engine installation and authenticated self-updates.

A release is a tag on a reviewed commit whose required checks passed, plus a GitHub Release with notes. Users clone the repository or download GitHub's source archive for the tag and build it with Xcode. They update by checking out a newer tag and rebuilding. Enable immutable releases where supported (REF-36). There is no updater, update feed or publisher signing key. Local builds use Xcode's local signing, and no Apple Developer account is required. Shipping an app download later would be a new user decision that needs its own signing and update design.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| REL-008 | P0 | C/D | Studio MUST build and test in GitHub Actions independently. A release tag MUST point to a commit on `main` whose required checks passed, and a published tag MUST NOT be moved or reused. *(amended 2026-12-18)* | The release record names the commit and its CI run. Repository rules protect release tags where available. |
| REL-009 | P0 | D | Withdrawn 2026-12-18 (user decision): the Engine is source-only and Studio does not install it. The ID stays reserved. | None. There is no Engine release manifest or package. |
| REL-010 | P0 | D/G | Withdrawn 2026-12-18 (user decision): Studio and the Engine are released as source only. The ID stays reserved. | None. Studio has no self-updater. |
| REL-011 | P0 | D | Studio MUST restrict workflow permissions, protect `main` and release tags where available, review publication, pin third-party Actions and keep credentials out of source and history. *(amended 2026-12-18)* | Review shows least-privilege workflows, pinned Actions and no credentials or private data in the published tree and history. |
| REL-012 | P0 | D | Studio MUST check the selected Engine's version and interface revisions before submitting work. *(amended 2026-12-18)* | An Engine outside the declared range is reported as incompatible and receives no jobs. |
| REL-013 | P0 | D | Studio MUST use the Engine CLI path the user selects and preserve Engine executables and job evidence. Explicit model operations may change the Engine store or publish verified downloads to the shared cache through the public CLI and move cache repositories to the Trash as described in UI-014 and UI-016. Stopping a daemon requires explicit consent. *(user, 2026-12-19, amended 2026-12-20)* | Switching CLI builds preserves the builds, assets and outputs. Approved model changes affect only the targeted store assets or cache repository. |
| REL-014 | P0 | D | Withdrawn 2026-12-18 (user decision): the Engine is source-only and Studio does not install it. The ID stays reserved. | None. Starting and stopping the Engine stays under UI-002. |
| REL-015 | P0 | D | Replacing Studio with a rebuilt version MUST preserve preferences and the selected Engine path, and MUST NOT change the Engine. *(amended 2026-12-18)* | Rebuild and reopen Studio; settings and the Engine path remain and the Engine binary is unchanged. |
| REL-016 | P0 | D | Studio MUST document building a tagged release, updating to a newer tag and removing the app with its data, and link to the Engine's build instructions. *(amended 2026-12-18)* | Independent reviewer builds Studio, connects a source-built Engine and removes both by following only the READMEs. |
| REL-017 | P0 | C/D | Studio MUST use section 13 identities in app display name, help, docs and fixtures and maintain independent SemVer. *(amended 2026-12-18)* | A clean build shows Resut Studio with matching identities, without invented owner namespaces. |

## 14. Validation methodology and acceptance gates

CLI and release fixtures support development before physical workflow qualification. Exercise actual supported macOS installations for accessibility acceptance.

### 14.2 Feasibility spikes (ordered)

These gates ordered the work on the first version. Their numbers (G0 to G10) still appear as references. Current open items are in the [plan](../../PLAN.md).

| Gate | Question / experiment | Required evidence and exit condition |
|---|---|---|
| G4 | CLI integration contracts | Freeze fixtures for supported and incompatible subprocess contracts, examples, path/permission and resource rules, app process/job states, and compatibility ranges against the published contracts in Relationship to Resut Engine. *(amended 2026-12-18)* |
| G9 | Studio distribution, compatibility and physical hardware | Reproducible source build, native app, actual reference Mac tests with compatible CLI and absent/incompatible CLI fixtures, licenses/notices and supported hardware/OS matrix. |
| G10 | Source release readiness | A clean account builds a tagged commit and generates an image with a source-built Engine by following only the README. CI passes on the release commit. The published tree and history contain no credentials, private data or unlicensed material. The user approves publication. *(amended 2026-12-18)* |

### 14.3 End-to-end acceptance scenarios

| ID | Scenario | Required result |
|---|---|---|
| AT-15 | UI demonstrator | Uses only public CLI; generate/cancel/save, shows effective settings; no benchmark functions; handles missing/older Engine. |
| AT-16 | Independent release | App builds and releases from its own repository; compatible independent update works and unsupported CLI interface fails cleanly. |
| AT-18 | Provenance and redistribution | Audit clean-room handoff and third-party notices; no unauthorized weights or source are included. |
| AT-21 | First use with a source-built Engine | A clean Studio without an Engine shows where to get and build it. After the user selects the built CLI, Studio reports its version and generates an image. *(amended 2026-12-18)* |
| AT-22 | Independent updates | Rebuild Studio alone, and switch to a newer source-built Engine alone; existing models, settings and outputs are preserved. *(amended 2026-12-18)* |
| AT-23 | Supply-chain rejection | Withdrawn 2026-12-18: Studio downloads no software. The ID stays reserved. |
| AT-24 | Interrupted update | Withdrawn 2026-12-18: Studio downloads no software. The ID stays reserved. |
| AT-25 | Release review | The release commit passed CI and the reference-system checks, workflows are least-privilege and pinned, and the tree and history review is recorded. G10 failure blocks publication. *(amended 2026-12-18)* |
| AT-26 | Resut Studio identity | Checkout and built app use section 13 identities; documented CLI examples run against the intended Engine binary, and the app works with a Minimal build without MCP. |

## 15. Working rules

The first version is built. The [plan](../../PLAN.md) lists open items, and [AGENTS.md](../../AGENTS.md) has the daily rules.

For every task: state requirements and inputs; produce focused implementation; run relevant tests; retain actual command/output evidence; update ADR, source register and changelog as appropriate; mark complete only when acceptance checks pass. Do not make broad unrelated refactors. Do not silently relax thresholds, substitute models, change provider configuration, fabricate measurements or claim tests executed on hardware that was unavailable. If blocked by missing hardware, data, access or unsupported functionality, record the precise reproduction command, expected result, observed result and remaining requirement IDs. Keep blocked items separate from completed ones.

For app workflow changes, exercise public CLI compatibility fixtures and retain reproducible app evidence.

Source exposure and role separation rules apply to follow-up coding agents too.

## 16. Open decisions and risks

These are deliberately deferred technical design choices, not unresolved product scope that requires starting over. Record an ADR and evidence before committing to each implementation.

| ID | Decision / risk | Default or resolution |
|---|---|---|
| OD-01 | Identity and remaining release decisions | Resut and `brampf` are confirmed; `brampf/resut-studio` is public since 2027-01-01. Bundle identifier prefix `de.brampf.resut` and Studio app bundle ID `de.brampf.resut.studio` are confirmed. Final icon and legal name review remain open. |
| OD-02 | Supported macOS minimum and Apple Silicon coverage | G9/G10 physical validation; pin compatible dependencies and distinguish app compatibility from CLI availability. macOS 27 is the derived initial development target. |
| OD-06 | CLI response compatibility, artifact paths and app timeout behavior | G4 fixtures; mapping to app state and error handling uses documented public CLI contracts. |
| OD-11 | Clean-room legal adequacy, patents, dependency and asset redistribution | Review during provenance setup and G9; do not certify legal immunity. |
| OD-13 | Public release form | Decided 2026-12-18: source-only GitHub releases, no app download, so no Developer ID signing or notarization. |
| OD-14 | Updater, signing keys and update feed | Closed 2026-12-18: not needed for source-only releases. |
| OD-15 | Engine location | Closed 2026-12-18: the user selects the CLI of a source build; Studio manages no Engine directory. |

## 17. Source register (continuation of project discussion)

Sources below retain the previous discussion's REF identifiers where possible. Primary documentation/model cards were checked in earlier baseline revisions for the core implementation choices; inherited exploratory references are clearly marked and need pinning/revalidation before use in a clean-room specification. Links are research inputs for the research role only, not automatic permission for the implementation role to inspect target source. For each used source record immutable revision, access date, licensing and what information was extracted. No third-party code or model weights are embedded in this document.

| ID | Source | Use / status |
|---|---|---|
| REF-24 | https://semver.org/ | Verified SemVer 2.0.0. |
| REF-25 | https://keepachangelog.com/en/1.1.0/ | Inherited changelog convention. |
| REF-34 | https://sparkle-project.org/documentation/ | Verified 2026-12-05; HTTPS, EdDSA update archive signing, Apple code signing/notarization guidance and signed feed support; exact supported configuration subject to G10. Not used since 2026-12-18. |
| REF-35 | https://sparkle-project.org/documentation/publishing/ | Verified 2026-12-05; signed appcast generation and publishing metadata. Not used since 2026-12-18. |
| REF-36 | https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases | Verified 2026-12-05; immutable assets/tags and release attestations. |
| REF-37 | https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations | Verified 2026-12-05; workflow artifact provenance, supplementary to update authentication. Not used since 2026-12-18. |
| REF-38 | https://sparkle-project.org/documentation/customization/ | Verified 2026-12-05; signed feed configuration and signing-key recovery considerations. Not used since 2026-12-18. |

## 18. Baseline limitations and author decisions

This baseline records requirements. Design, implementation, clean-room certification, licensing audit, physical verification and published performance claims remain future work. No namespace or trademark clearance, or passed gate is established by this document. Do not invent signing identities, keys or final visual identity.

Derived defaults include macOS 27, PNG export for P0 and compatibility checks. Studio has no full creative workspace.

### Revision history

| Revision | Date | Change |
|---|---|---|
| 1.0 | 2026-12-05 | 1.0 — split from consolidated baseline v1.2 (2026-12-05); Engine made independent; evidence-bundle schema ownership moved to Engine |
| 1.1 | 2026-12-19 | Added UI-011 to UI-013 (user) |
| 1.2 | 2026-12-19 | Added UI-014 to UI-016 and amended NFR-005 and REL-013 for the Models window (user) |
| 1.3 | 2026-12-19 | Amended UI-002 and UI-011 for the selected redesign (user) |
| 1.4 | 2026-12-29 | Amended UI-014 and UI-015 for BF16-only generation and removal of private leftovers (user) |
| 1.5 | 2026-12-29 | Amended UI-014 and UI-015 to recommend Qwen Turbo and preserve base selection and history (user) |
| 1.6 | 2026-12-29 | Amended UI-015 to remember the last chosen model revision (user) |
| 1.7 | 2027-01-01 | Amended UI-014: one Engine and models panel replaces the Models window (user) |
| 1.8 | 2027-01-01 | Editorial. Removed the finished order of work, the start prompt for the empty repository and the names of unrelated projects. The supported range now names Engine 0.7, as implemented. No requirement changed. |
| 1.9 | 2027-01-01 | Amended UI-014: the interface shows no times from the reference Mac (user) |
| 1.10 | 2027-01-01 | Amended UI-014: token counter in the prompt field, writing tip removed (user) |
| 1.11 | 2027-01-01 | Amended UI-011, UI-012, UI-014 and UI-015: image in progress in the history, size kept across models, model sizes and memory warnings (user) |
