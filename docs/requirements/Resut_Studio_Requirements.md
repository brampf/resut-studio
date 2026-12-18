# Resut Studio
## Product requirements and engineering charter

| Field | Value |
|---|---|
| Document revision | 1.1 |
| Date | 2026-12-05 |
| Status | Product requirements baseline derived from consolidated baseline v1.2; amended 2026-12-18: users build the Engine from source, Studio does not install it |
| Product name | Resut Studio; claim: “Dreams made visible.” |
| Target platform | Native macOS on Apple Silicon; macOS 27 as initial development target |
| Reference system | Mac mini M5 Pro, 64 GB unified memory |
| License | MIT for original project code, subject to third-party license review |
| Language | English for all product artifacts and public interfaces and UI |

## Relationship to Resut Engine

The interface assumptions below refer to **Resut Engine Requirements**, revision 1.1, path `docs/requirements/Resut_Engine_Requirements.md` in `brampf/resut-engine`.

- Studio consumes the public CLI and machine-readable contracts per Engine API-001 through API-008 and REL-003. It declares supported ranges and uses the API-004 handshake before submitting work. UI-008 uses capabilities exposed at that interface and assumes Engine MOD-008 only for models that advertise them.
- The Engine is released as source only (Engine REL-004, user decision 2026-12-18). Users build it and select its `resut` executable in Studio. Studio does not download, install, update or remove an Engine.
- Studio launches the CLI as a subprocess. Its integration assumes documented CLI outcomes, with no Engine library linkage, direct IPC access, or shared writable database.

## 1. Purpose and product identity

Resut Studio is a small native macOS SwiftUI reference client and interactive user-testing demonstrator. All inference operations use the public Engine CLI. The app supplies basic generation controls and works with an Engine the user built from source.

Use **Resut** as the umbrella name and the product identifiers in section 13. “Dreams made visible.” reflects the dream-related naming inspiration and makes no claim about generated output or name exclusivity.

### 1.1 Normative vocabulary and provenance

MUST / MUST NOT are mandatory for the indicated scope; SHOULD is a preferred implementation principle, deviations require an ADR; MAY is optional. P0 = first complete release baseline; P1 = subsequent capability milestone; P2 = later, independently approved work. A gate is a prerequisite to the associated implementation or release, not evidence that feasibility has already been established.

Requirement IDs are stable. Each requirement below has an observable acceptance criterion. **C** = confirmed by the user or prior project decisions; **D** = derived specification detail proposed here; **G** = feasibility-dependent gate. Derived details are actionable defaults for technical design, not independently user-approved decisions. Changes to confirmed requirements require explicit approval; do not silently substitute another architecture or model.

### 1.2 Success criteria

- Use the public CLI to generate with both initial models, cancel and save output, with missing capabilities reported.
- Guide a user without an Engine to its official build instructions, then check the selected build's compatibility. Any in-app update of Studio itself is authenticated, with safe failure and recovery.
- The repository can be built, tested, versioned and published independently as an MIT-licensed source project with documented third-party obligations.

Freeze numeric release thresholds for workflows under test before evaluating candidate changes.

## 2. Scope and release boundaries

P0 covers native human testing of the two initial text-to-image models and secure app updates. Engine installation is out of scope. Editing, multi-reference conditioning and LoRA controls are P1 and depend on advertised model capability. The app does not orchestrate performance comparisons, train models, edit workflows or manage creative projects.

## 3. System boundaries and architecture

The independently built app uses the configured CLI executable for inference and consumes public results and artifacts. The app owns its preferences and its own updates. Its release bundle does not embed an Engine.

### Architecture requirements

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| ARC-001 | P0 | C | Studio MUST use SwiftUI for the native macOS app and delegate generation through the public CLI. *(rewritten for independence)* | Native arm64 build and generation through a compatible CLI, with no MLX or other tensor runtime linked into the app. |
| ARC-002 | P0 | C | Studio MUST have its own repository and release cycle and integrate through documented external interfaces. *(rewritten for independence)* | Build without sibling checkouts; the app passes tests against a CLI fixture. |
| ARC-003 | P0 | C | The app MUST use the common job interface and advertised capabilities for both initial architectures. *(rewritten for independence)* | Both model architectures execute through the same app job integration without model-specific branches. |
| ARC-006 | P0 | C | Studio MUST run natively on arm64 macOS without Python, Rosetta or cloud inference. *(rewritten for independence)* | Generate offline after provisioning on the reference system; inspect distributed binaries and process tree. |

## 4. Engineering charter: clean room, licensing and decision records

Apply the clean-room workflow to implementation and fixture work. Use documented public interfaces and sanitized fixtures to establish application behavior.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| GOV-001 | P0 | C | Separate research/specification and implementation roles. Implementation agents receive sanitized functional/mathematical specs and permitted reference artifacts, not target source code, translated code or copied implementation tests. | Document role, inputs, access boundaries, agent sessions, source revisions and handoff hashes. Review sample implementation history against allowed inputs. |
| GOV-002 | P0 | D | Research agents may inspect relevant source where lawful and authorized, but must not pass expressive code, line-by-line pseudocode translations, screenshots of source or copied comments to implementers. Prefer published specifications and executable black-box reference tests. | Clean-room input register and reviewed handoff; flag prior exposure and unresolved provenance; do not label a compromised process verified clean-room. |
| GOV-003 | P0 | C | Original Studio code MUST be MIT licensed. Third-party dependencies and any model assets retain their licenses. Do not bundle weights by default or distribute material with incompatible terms. *(rewritten for independence)* | The repository has LICENSE, notices and dependency/license inventory, with redistribution review for release binaries. |
| GOV-004 | P0 | D | Maintain versioned source register, ADRs, requirements traceability, build/test evidence and change log. Cite upstream document revision or commit and access date when used. | Every substantial algorithm/optimization ADR cites specification or experiment; unresolved decisions explicitly recorded. |
| GOV-005 | P0 | C | Studio MUST measure before optimizing and retain reproducible baseline and candidate evidence, measured effects and applicable reference and quality checks. *(rewritten for independence)* | Candidate change has baseline, candidate commit, identical suite revision, results and explicit acceptance decision. |
| GOV-006 | P0 | D | Studio MUST review app dependency and asset licensing separately from code provenance, including applicable notices, generated artifacts and patent or usage restrictions. *(rewritten for independence)* | Release checklist signed off; unresolved material rights issue blocks release. |

A clean-room process is an engineering safeguard, not a guarantee of legal immunity or proof of non-infringement. Prior model training exposure cannot be reliably certified. Legal review is required if provenance or redistribution rights remain uncertain. Maintain physical/context isolation of agent sessions and do not give implementation agents the research source corpus. Public interface documentation and approved library APIs are permitted implementation inputs; the exact boundaries are recorded before implementation.

## 10. UI product (native demonstrator)

A small, native macOS SwiftUI application for human testing of the same capabilities exposed to external clients. It has no internal tensor runtime, no benchmark orchestration, no dedicated benchmark lab and no creative project-management platform. It need not launch automatically with the daemon. CLI remains the detailed-control interface.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| UI-001 | P0 | C | Independently built SwiftUI macOS app; use configured Engine CLI executable through argument arrays and machine-readable responses, not direct library/IPC access. | UI integration tests with mock CLI; replacing CLI path with compatible release works without recompiling UI. |
| UI-002 | P0 | D | Discover engine version/capabilities and status, configure CLI path, start/stop daemon on explicit user action, handle missing/incompatible installation. Without an Engine, point to the official source-build instructions. *(amended 2026-12-18)* | Fresh launch without Engine gives instructions; supported installation connects; incompatible version reported. |
| UI-003 | P0 | C | Minimal generation view: prompt, model, resolution, seed, supported parameters/profile, generate/cancel, image preview and save/export. Advanced parameters visible only when supported; full control stays CLI. | Generate both P0 models, preview output, cancel job, save PNG. Unsupported parameters unavailable. |
| UI-004 | P0 | D | Show queued/running/terminal status, stage/step progress, elapsed time and available basic runtime metrics; maintain responsiveness and show useful errors. | Fake long job updates without blocking UI; Minimal engine still works with absent telemetry marked unavailable. |
| UI-005 | P0 | D | Show effective settings and basic output provenance; retain last successful output for session; no project/gallery database required. | User can copy reproducible request JSON or CLI invocation; save output does not mutate source artifact. |
| UI-006 | P0 | C | No Benchmark dependency or engine comparison UI. No account/cloud requirement, editing suite, model workflow builder or training UI. | Release dependency audit and feature review. |
| UI-007 | P0 | D | Native accessibility, keyboard navigation, useful labels, standard macOS controls and clear focus; English UI. | Keyboard-only basic workflow and VoiceOver label smoke test. |
| UI-008 | P1 | C | Demonstrate supported image editing, multi-reference and LoRA capabilities through unchanged CLI-first integration pattern. | Capability-based UI controls pass request fixtures for supported model only. |
| UI-009 | P0 | C | Any in-app update covers Studio only, from its own official GitHub Releases, under explicit user control and without a separate package manager. Studio MUST NOT download, install or update the Engine. *(user decision 2026-12-18)* | A Studio update preserves the selected Engine path and the Engine files. No network request fetches Engine software. |
| UI-010 | P0 | D | Show the selected Engine's version, build variant and compatibility. For Studio updates, show installed and offered versions, release notes, status and actionable errors, with explicit approval. Keep offline generation available when update services are unreachable. *(amended 2026-12-18)* | UI can decline or postpone an update; network/verification errors leave the installed app usable; an active job is not interrupted. |

## 11. Evidence, persistence and data contracts

Studio owns app preferences and its own update state. It consumes only public CLI outputs and artifacts for generation and provenance. UI-005 governs the session output and user exports.

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| DAT-003 | P0 | D | Studio MUST write its local data atomically, handle data/schema revisions, bound staging/storage and implement retention and recovery without automatically deleting user exports. *(rewritten for independence)* | Crash recovery, old/unknown schema and disk-full tests; referenced artifacts retained and preferences preserved. |

## 12. Nonfunctional requirements

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| NFR-001 | P0 | C | Studio MUST validate on the M5 reference system, with macOS 27 as initial development target. Establish minimum supported macOS and verified older Apple Silicon support by testing. *(rewritten for independence)* | Test on physical reference system and publish verified and unverified hardware/OS matrix. |
| NFR-003 | P0 | C | Studio MUST use repeated controlled measurements for performance improvements, with no unacceptable quality or memory regression. *(rewritten for independence)* | Before/after results with the same workflow suite and documented gate decision. |
| NFR-004 | P0 | D | Studio MUST avoid silently truncated success, uncontrolled retry, corrupt local data or unbounded operations/storage. *(rewritten for independence)* | Test resource refusal, disk full, missing files, cancellation and process crash across CLI integration, save and installation paths. |
| NFR-005 | P0 | D | Studio MUST default to local inference operation, use safe file and process access, avoid implicit model downloads and arbitrary model-file execution, and send no cloud telemetry. Studio update discovery and user-approved installation follow section 13.1. *(rewritten for independence)* | Security tests and offline network/process inspection confirm usable local generation. |
| NFR-006 | P0 | C | Studio MUST ship a native arm64 release without Python. *(rewritten for independence)* | Inspect release architecture and dependency inventory; test clean installation. |
| NFR-007 | P0 | D | Studio MUST keep modular interfaces, bounded and audited unsafe/FFI use if present, pinned dependency lockfiles, deterministic test fixtures and accurate reporting. *(rewritten for independence)* | Code review, formatter/linter/tests, FFI safety notes where applicable and reproducible build instructions. |
| NFR-008 | P0 | C | MIT-release-ready GitHub repositories with English documentation, versioning and changelogs. Apple Developer ID signing and notarization are deferred for the initial release; authenticated update metadata and packages are mandatory for enabled update installation (see section 13.1). | Release checklist and artifact verification; document Gatekeeper limitations; no instruction to disable system-wide security. |
| NFR-010 | P0 | D | Studio MUST base every public capability claim on testing. *(rewritten for independence)* | CI/release manifest lists tested models, features, precision, limitations and verified hardware for compatible CLI releases. |

## 13. Repository and release organization

Repository `brampf/resut-studio`. Public application `Resut Studio.app` and bundle ID `de.brampf.resut.studio`. The final icon and legal name review remain open; the proposed visual identity is a simple geometric eye motif inspired by the project’s dream-related Egyptian naming theme.

The bundle identifier prefix is `de.brampf.resut`. GitHub owner is `brampf` and this repository stays private until the user decides otherwise. Do not register names or publish releases without authorization. Initial product version is `0.1.0`, tagged `v0.1.0`. The document revision is independent of the product version. Internal implementation names may remain descriptive; distributed artifacts use the product names and trust anchors in this section.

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
| REL-004 | P0 | C | Studio MUST publish a standalone native arm64 app through its official GitHub Releases with SHA-256, authenticated release metadata, build provenance and license notices. *(rewritten for independence)* | Install on a clean supported Mac; verify archive digest and publisher authentication, no bundled model weights or Engine binaries; document Developer ID signing/notarization limitations. |
| REL-005 | P0 | D | Studio MUST run independent unit, contract, integration, formatting/linting, supported configuration and packaging checks. Use physical Apple Silicon for real model/GPU claims and actual updater qualification. *(rewritten for independence)* | CI distinguishes physical and hosted tests; reference-system results gate release. |
| REL-006 | P0 | D | Studio README MUST cover installation, quickstart, tested model and CLI compatibility, reproducible CLI examples, offline use, update trust boundaries and limitations. *(rewritten for independence)* | Independent reviewer follows the documented clean install workflow. |

### 13.1 Authenticated Studio updates

Build and test independently on tagged versions, assemble the app release, generate hashes and provenance, sign feed and payload, verify staged assets via the public verification path, then publish. Immutable releases (REF-36) and supplementary attestations (REF-37) preserve release provenance. A discovery URL may point only to a feed hosted by Studio's official repository. Binary URLs must resolve only to its official GitHub Release, including documented delivery redirects. No third-party mirror, Homebrew, crates.io publication, `cargo install`, package registry, or source build is an update fallback for the app. This section covers Studio only; the Engine is built from source by the user.

SHA-256 detects byte mismatch and cannot by itself authenticate the publisher. Use maintained updater and cryptography libraries with authenticated metadata anchored to pinned publisher trust. A trusted initial app installation is the trust bootstrap; subsequent verification cannot establish the authenticity of an already compromised installation. P0 defers Developer ID signing and notarization, which are distinct from update authentication. G10 must establish that the update flow works under the intended signing and actual macOS distribution policy. If this fails, block the affected feature and seek an explicit scope/signing decision. Never strip quarantine, bypass Gatekeeper or fall back to hashes alone.

Proposed release assets:

```text
Resut Studio GitHub Release vA.B.C
  resut-studio-A.B.C-macos-arm64.zip
  SHA256SUMS
  appcast.xml (or equivalent authenticated update metadata)
  associated signatures / build provenance / notices
```

| ID | P | Origin | Requirement | Acceptance |
|---|---|---|---|---|
| REL-008 | P0 | C/D | Studio MUST independently build and test in GitHub Actions and assemble all updater inputs. Publish metadata only after successful build, tests, package verification and signing. Enable immutable releases where available and never overwrite versioned assets. *(rewritten for independence)* | Staged fixture verifies the asset set, digests and signatures; failed build/test/signing cannot publish a usable update; repeated version publication is rejected. |
| REL-009 | P0 | D | Withdrawn 2026-12-18 (user decision): the Engine is source-only and Studio does not install it. The ID stays reserved. | None. There is no Engine release manifest or package. |
| REL-010 | P0 | D/G | Use a maintained macOS self-updater such as Sparkle 2 for UI updates, with HTTPS and required cryptographic authentication of both update feed and payload, pinned trust material and platform-valid installation. Validate against exact Sparkle/macOS versions; do not implement an insecure fallback if initial unsigned distribution cannot support safe self-update. | End-to-end update on supported physical Mac, from old UI to new UI, validates authenticity and preserves settings; altered feed/archive rejected; no Gatekeeper or system security bypass. |
| REL-011 | P0 | D | Studio MUST isolate private signing credentials from source and public build outputs, restrict workflow permissions and signing access, protect release tags/branches, review publication and pin third-party Actions. Prefer app-specific keys separate from Engine keys. Document backup, rotation and compromise recovery; record commit, toolchain, build flags, features, hashes and workflow provenance. *(rewritten for independence)* | Review and CI show no secrets in logs/artifacts, restricted privileges and tested key rotation/recovery. Attestations may supplement required client verification and MUST NOT replace it. |
| REL-012 | P0 | D | Studio MUST verify its own updates against its official repository, stable SemVer, architecture and minimum OS, reject unexpected downgrades and stale/replayed metadata when detectable, and require explicit prerelease opt-in. It MUST check the selected Engine's version and interface revisions before submitting work. *(amended 2026-12-18)* | Incompatible, downgraded or replayed app updates are refused. An Engine outside the declared range is reported as incompatible. |
| REL-013 | P0 | D | Studio MUST use the Engine CLI path the user selects and never modify, move or delete Engine files, the model store or job evidence, or stop a daemon without an explicit user action. *(amended 2026-12-18)* | Switching between two source-built Engines by path leaves both builds, model assets and outputs intact. |
| REL-014 | P0 | D | Withdrawn 2026-12-18 (user decision): the Engine is source-only and Studio does not install it. The ID stays reserved. | None. Starting and stopping the Engine stays under UI-002. |
| REL-015 | P0 | D | Studio MUST use updater-provided safe app replacement/relaunch and preserve preferences and the selected Engine path. App updates never change the Engine. Installation approval, errors and recovery are explicit. Do not silently update during controlled measurements. *(amended 2026-12-18)* | Verify the same Engine binary before and after an app update; an interrupted update recovers. |
| REL-016 | P0 | D | Studio MUST document manual app verification, installation, upgrade, recovery and uninstall using official GitHub Releases, and link to the Engine's build instructions. No package manager or GitHub CLI is mandatory for Studio. *(amended 2026-12-18)* | Independent reviewer performs a clean app installation and connects a source-built Engine by following the README. |
| REL-017 | P0 | C/D | Studio MUST use section 13 identities in app display name, manifest, help, docs, metadata and fixtures and maintain independent SemVer. Pin Studio's authorized repository and trust anchor before publishing an updater. *(rewritten for independence)* | Clean install shows Resut Studio, with matching manifest, release archive and fixtures. Release discovery uses actual repository identity, without invented owner namespaces. |

## 14. Validation methodology and acceptance gates

CLI and release fixtures support development before physical workflow qualification. Exercise actual supported macOS installations for updater and accessibility acceptance.

### 14.2 Feasibility spikes (ordered)

| Gate | Question / experiment | Required evidence and exit condition |
|---|---|---|
| G4 | CLI integration contracts | Freeze fixtures for supported and incompatible subprocess contracts, examples, path/permission and resource rules, app process/job states, and compatibility ranges against the published contracts in Relationship to Resut Engine. *(amended 2026-12-18)* |
| G9 | Studio distribution, compatibility and physical hardware | Reproducible installation/build, verified native app, actual reference Mac tests with compatible CLI and absent/incompatible CLI fixtures, licenses/notices and supported hardware/OS matrix. |
| G10 | Secure app updates | Validate the official signed app feed and artifacts, trust bootstrap, version and freshness policy, protected Studio signing, and self-update on physical macOS under the intended signing policy. Verify interrupted and tampered fixtures. No insecure update fallback; a failed gate blocks the self-update feature. *(amended 2026-12-18)* |

### 14.3 End-to-end acceptance scenarios

| ID | Scenario | Required result |
|---|---|---|
| AT-15 | UI demonstrator | Uses only public CLI; generate/cancel/save, shows effective settings; no benchmark functions; handles missing/older Engine. |
| AT-16 | Independent release | App builds and releases from its own repository; compatible independent update works and unsupported CLI interface fails cleanly. |
| AT-18 | Provenance and redistribution | Audit clean-room handoff and third-party notices; no unauthorized weights or source are included. |
| AT-21 | First use with a source-built Engine | A clean Studio without an Engine shows where to get and build it. After the user selects the built CLI, Studio reports its version and generates an image. *(amended 2026-12-18)* |
| AT-22 | Independent updates | Update Studio alone, and switch to a newer source-built Engine alone; existing models, settings and outputs are preserved. *(amended 2026-12-18)* |
| AT-23 | Supply-chain rejection | For Studio updates, a tampered archive/feed, wrong signing key, wrong repository, unexpected downgrade and missing signatures fail closed before new executables run. *(amended 2026-12-18)* |
| AT-24 | Interrupted update | An interrupted download, full disk or crash during a Studio update leaves a working app and intact data. Active jobs defer the update. *(amended 2026-12-18)* |
| AT-25 | Release pipeline and trust review | Successful signed app staging, provenance verification, protected keys, immutable assets where available, documented recovery and the app update tested on physical macOS; failure in G10 blocks secure-update release. |
| AT-26 | Resut Studio identity | Checkout and packaged app use section 13 identities; documented CLI examples run against the intended Engine binary, and the app works with a Minimal build without MCP. |

## 15. Implementation order and agent handoff

The phases describe dependency order. Break technical design into small, independently verifiable tasks referencing requirement IDs.

| Phase | Deliverable | Gate / dependency |
|---|---|---|
| 0 | Local app repository, engineering charter and provenance process | GOV-001 through GOV-006 |
| 3 | Public CLI integration fixtures and app contracts | G4 |
| 8 | SwiftUI reference client, independent GitHub releases, secure app updates, and end-to-end verification | G9, G10; app and release fixture work may begin after G4 |
| 9 | Capability-based editing, multi-reference and LoRA controls | Approved P0 baseline, UI-008 |

For every task: state requirements and inputs; produce focused implementation; run relevant tests; retain actual command/output evidence; update ADR, source register and changelog as appropriate; mark complete only when acceptance checks pass. Do not make broad unrelated refactors. Do not silently relax thresholds, substitute models, change provider configuration, fabricate measurements or claim tests executed on hardware that was unavailable. If blocked by missing hardware, data, access or unsupported functionality, record the precise reproduction command, expected result, observed result and remaining requirement IDs. Keep blocked items separate from completed ones.

For app workflow changes, exercise public CLI compatibility fixtures and retain reproducible app and installer evidence. Qualify actual updater behavior on supported macOS before enabling it.

Source exposure and role separation rules apply to follow-up coding agents too.

### Suggested bootstrap prompt (for local design/development agent)

> Use this document as the requirements baseline. Establish the local Studio repository and clean-room process. Review contradictions and the documented Engine interface assumptions, then prepare CLI and release fixtures, native workflow checks and secure updater experiments. Keep release blocked until its required gates pass. Use section 13 identities and maintain stable IDs, source records, changelog and traceable acceptance checks. Proceed in small, verifiable tasks without publishing.

## 16. Open decisions and risks

These are deliberately deferred technical design choices, not unresolved product scope that requires starting over. Record an ADR and evidence before committing to each implementation.

| ID | Decision / risk | Default or resolution |
|---|---|---|
| OD-01 | Identity and remaining release decisions | Resut and `brampf` are confirmed; `brampf/resut-studio` stays private until the user decides otherwise. Bundle identifier prefix `de.brampf.resut` and Studio app bundle ID `de.brampf.resut.studio` are confirmed. Signing identity, final icon and legal name review remain open. |
| OD-02 | Supported macOS minimum and Apple Silicon coverage | G9/G10 physical validation; pin compatible dependencies and distinguish app compatibility from CLI availability. macOS 27 is the derived initial development target. |
| OD-06 | CLI response compatibility, artifact paths and app timeout behavior | G4 fixtures; mapping to app state and error handling uses documented public CLI contracts. |
| OD-11 | Clean-room legal adequacy, patents, dependency and asset redistribution | Review during provenance setup and G9; do not certify legal immunity. |
| OD-13 | Apple Developer ID signing, notarization and public release identity | Deferred subject to G10; authenticated updates mandatory. Block affected installation flow and seek a signing/scope decision if required under supported macOS policy. |
| OD-14 | Updater library, trusted key provisioning/rotation, metadata freshness and GitHub feed publication | G10; Sparkle 2 proposed for app updates. Establish secure operation before enabling updates. *(amended 2026-12-18)* |
| OD-15 | Engine location | Closed 2026-12-18: the user selects the CLI of a source build; Studio manages no Engine directory. |

## 17. Source register (continuation of project discussion)

Sources below retain the previous discussion's REF identifiers where possible. Primary documentation/model cards were checked in earlier baseline revisions for the core implementation choices; inherited exploratory references are clearly marked and need pinning/revalidation before use in a clean-room specification. Links are research inputs for the research role only, not automatic permission for the implementation role to inspect target source. For each used source record immutable revision, access date, licensing and what information was extracted. No third-party code or model weights are embedded in this document.

| ID | Source | Use / status |
|---|---|---|
| REF-24 | https://semver.org/ | Verified SemVer 2.0.0. |
| REF-25 | https://keepachangelog.com/en/1.1.0/ | Inherited changelog convention. |
| REF-34 | https://sparkle-project.org/documentation/ | Verified 2026-12-05; HTTPS, EdDSA update archive signing, Apple code signing/notarization guidance and signed feed support; exact supported configuration subject to G10. |
| REF-35 | https://sparkle-project.org/documentation/publishing/ | Verified 2026-12-05; signed appcast generation and publishing metadata. |
| REF-36 | https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases | Verified 2026-12-05; immutable assets/tags and release attestations. |
| REF-37 | https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations | Verified 2026-12-05; workflow artifact provenance, supplementary to update authentication. |
| REF-38 | https://sparkle-project.org/documentation/customization/ | Verified 2026-12-05; signed feed configuration and signing-key recovery considerations. |

## 18. Baseline limitations and author decisions

This baseline records requirements. Design, implementation, clean-room certification, licensing audit, physical verification and published performance claims remain future work. No namespace or trademark clearance, signing key, authenticated release or passed gate is established by this document. Do not invent signing identities, keys or final visual identity.

Derived defaults include macOS 27, PNG export for P0, Sparkle 2, explicit update approval and compatibility checks. Validate updater feasibility on actual macOS at G10. This baseline does not establish that unsigned app distribution can support authenticated safe installation. Studio has no full creative workspace.

### Revision history

| Revision | Date | Change |
|---|---|---|
| 1.0 | 2026-12-05 | 1.0 — split from consolidated baseline v1.2 (2026-12-05); Engine made independent; evidence-bundle schema ownership moved to Engine |
