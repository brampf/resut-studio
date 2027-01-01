# Session provenance

## 2026-12-14 · S1 implementation

- Role: IMPLEMENTATION. Studio baseline `a4bbb14`, including `AGENTS.md`,
  `PLAN.md`, `README.md` and the Studio requirements.
- Engine inputs: public README, `schemas/v1/`, `schemas/fixtures/` and ADRs
  0001–0020 at `20fcaff55cffe4e88c12d342e073c0766830ecec`. Public CLI runtime
  responses from a release build of that revision. The test selected the verified
  BF16 store via its public environment override.
- Handoffs: no research handoff. Vendored public inputs and SHA-256 values are
  recorded in [the fixture source record](../../tests/fixtures/engine/v1/SOURCE.md).
  The public Engine README identifies pear assets outside the permitted inputs.
  The Studio test uses its own pear prompt.
- Exposure: no accidental research, third-party target source, Engine source,
  build internals, Benchmark material or Engine private store exposure observed.

## 2026-12-14 · S1 implementation continuation

- Role: IMPLEMENTATION. Studio checkpoint `138c454`, the user-approved E3
  decision, and the already vendored Engine public schemas and conformance
  fixtures. Input hashes remain in the [fixture source record](../../tests/fixtures/engine/v1/SOURCE.md).
- Tests used the local Swift mock CLI and generated test data. The real Engine,
  model store and GPU were outside this run. No research handoff or accidental
  exposure occurred.

## 2026-12-14 · S1 E3 verification

- Role: IMPLEMENTATION. Studio checkpoint `709402c` and the user-approved
  E3 continuation. Engine inputs were revision `66a060d9fea7a21790c86808e2080bae9d39f001`,
  its public schemas and fixtures, the README export instructions, the amended
  ADR 0002 and public release CLI output.
- The refreshed [fixture source record](../../tests/fixtures/engine/v1/SOURCE.md)
  records each public input hash. The existing BF16 store was selected through
  its public environment override for the isolated GPU check.
- No research handoff or accidental exposure occurred.

## 2026-12-14 · S2 implementation

- Role: IMPLEMENTATION. Studio baseline `8a2c0eb`, including `AGENTS.md`,
  the plan and S1 review, the Studio requirements, and the S1 validation record.
- Engine inputs: public README, schemas revision 1, conformance fixtures and
  ADRs 0001–0020 at `66a060d9fea7a21790c86808e2080bae9d39f001`. The
  [pinned fixture hashes](../../tests/fixtures/engine/v1/SOURCE.md) are unchanged.
  The GPU check used the public release CLI and selected the existing BF16 store
  through its public environment override.
- No research handoff or accidental exposure occurred.

## 2026-12-15 · S3 implementation

- Role IMPLEMENTATION. Studio baseline `d34bc05`, including `AGENTS.md`,
  the full plan, Studio requirements, and existing Studio core and tests.
- Engine inputs at `9cebce089294775b3133e3011ceb6a1714078f43` were the public
  README release, install and lifecycle sections, ADRs 0001–0021, the release
  manifest and key schemas, their conformance fixtures, and the complete
  `schemas/fixtures/release/` directory.
- No research handoff or accidental exposure to Engine source, build internals,
  stores or the research corpus occurred. Per-file input hashes are in the
  [Engine source record](../../tests/fixtures/engine/v1/SOURCE.md). The discovery
  response fixture was authored in Studio for offline replay.

## 2026-12-18 · S4 implementation

- Role IMPLEMENTATION. Studio baseline `b2fb6e9`, including `AGENTS.md`,
  the full plan, referenced requirements, README, ADRs, S1–S3 validation,
  source and tests.
- Engine inputs at `af6d603` were the public README, schemas and fixtures,
  ADRs and G10 support validation. The retained revision 1 files matched
  byte for byte. The [source record](../../tests/fixtures/engine/v1/SOURCE.md)
  lists their SHA-256 digests.
- The mock CLI exercised local build selection and daemon behavior. No research
  handoff, Engine source, build internals, private stores or real Engine
  execution was involved.

## 2026-12-18 · S6 implementation

- Role: IMPLEMENTATION. Studio baseline `96a9c0b`. Inputs were the Studio
  requirements, plan, ADRs, validation records, tracked source, tests and
  reachable Git history. Reviewed screenshots are Studio validation outputs.
- Engine inputs were public README and license materials at `af6d603`, plus
  the public schemas, fixtures and license at the revisions in the
  [pinned source records](../../tests/fixtures/engine/v1/SOURCE.md)
  (including historical `20fcaff`, `66a060d` and `9cebce0`).
  Verified the recorded SHA-256 handoffs against those public files.
- Used Apple SDK declarations and GitHub's published runner and release
  documentation. The mock CLI and synthetic audit positives supplied local
  test data. No research handoff or exposure to the research corpus, Engine
  implementation, private store or Benchmark occurred.

## 2026-12-18 · S6 review follow-up

- Role: IMPLEMENTATION. Continued from `3f9f28c` using the Studio source, tests
  and the reviewer's accessibility observations and test results. Engine inputs
  were the previously recorded public contract fixtures. No new research
  handoff or exposure to restricted source or stores occurred.

- Continued from `b2a6ded` using the reviewer's UI results and test changes.
  The alignment follow-up used Studio source and the pinned public contracts.

## 2026-12-19 · S8 implementation

- Role: IMPLEMENTATION. Studio baseline `7418c60`. Inputs were the Studio
  instructions, plan, requirements, README, changelog, session records,
  architecture and validation notes, macOS source and tests, and Apple SDK
  declarations for AppKit file promises.
- Engine inputs were the public contract schemas and conformance fixtures
  pinned at `af6d603`. All 36 digests matched the
  [pinned source record](../../tests/fixtures/engine/v1/SOURCE.md).
- Checks used CPU and the mock CLI. No research handoff or exposure to the
  research corpus, Engine implementation, private store or Benchmark occurred.

## 2026-12-19 · S9 implementation

- Role: IMPLEMENTATION. Studio baseline `7d573f6`. Inputs were the Studio
  instructions, plan, requirements, ADRs, README, changelog, source, tests and
  validation notes.
- Engine inputs were the public model-management README, schemas, fixtures,
  E4 validation and public lifecycle, model management and file access guidance
  at release revision `fe3db74772836e0f73776faf0e5cca99323867b1`. The updated
  [pinned source record](../../tests/fixtures/engine/v1/SOURCE.md) lists the
  per-file SHA-256 digests.
- Inputs for execution were the mock CLI and synthetic cache and store folders.
  No research handoff or exposure to Engine implementation, private stores,
  real caches or the research corpus occurred.

## 2026-12-19 · S9 review follow-up

- Role: IMPLEMENTATION. Continued from `62aede7` using the Studio source,
  tests, and the reviewer’s findings. Consulted the pinned Engine release’s
  public model command, offline import, event and store documentation.
  The pinned schemas and fixtures are unchanged.
- Verification used the mock CLI and synthetic cache and store folders.
  The reviewer’s prior live checks are recorded in the milestone plan.

## 2026-12-19 · S9 offline installation follow-up

- Role: IMPLEMENTATION. Continued from `589aa57` using the Studio source,
  tests, and the reviewer’s findings.
- Engine inputs were the public model-management section of `schemas/README.md`
  and revision 1 schemas and fixtures at release revision
  `5915b77eea50cb54a708d982c66e03c2c9103353`. All 42 vendored files match the
  release tree and the [pinned source record](../../tests/fixtures/engine/v1/SOURCE.md).
- Verification used the mock CLI and synthetic cache and store folders.

## 2026-12-19 · S10 main window implementation

- Role: IMPLEMENTATION. Studio baseline `a3f2a61`. Inputs were the Studio
  instructions, requirements, milestone plan, selected `DESIGN.md`, runnable
  interface reference and its sample assets, app icon drawing, source and tests.
- Consulted the pinned Engine release’s public command and lifecycle documentation
  for starting, job records, queue information and export. The pinned machine
  contracts are unchanged.
- Verification used the local mock CLI, isolated review profiles and synthetic
  state. No research handoff or exposure to Engine implementation or private
  stores occurred.


## 2026-12-19 · S10 review follow-up and auxiliary windows

- Role: IMPLEMENTATION. Continued from `19f341a` with the reviewer’s findings,
  the selected design and its runnable reference, Studio source, public
  vendored contract and tests. The Engine contract and fixture pins are unchanged.
- Verification used the mock CLI, synthetic folders and an offscreen render of
  the eye. The reviewer’s reference-Mac evidence covers the part 1 candidate.


## 2026-12-19 · S10 final polish

- Role: IMPLEMENTATION. Continued from `39360ae` with the reviewer’s timing
  and store-size observations, Studio source, public Engine documentation
  and existing mock tests. The Engine contract and fixture pins are unchanged.
- The retained UI attachments use the existing design pear image and mock
  Engine state. This session compiled the UI journeys.

## 2026-12-19 · S10 first model check follow-up

- Role: IMPLEMENTATION. Continued from merged Studio `5436ac2` with the
  reviewer’s real-Engine observations, Studio source and the pinned public
  contract fixtures. Checks here used only the mock CLI and synthetic state.

## 2026-12-19 · S11 QHD

- Role: IMPLEMENTATION. Studio baseline `59bf3c0`. Inputs were the Studio
  instructions, requirements, plan, selected design, source, tests and
  validation notes.
- Engine inputs were restricted to the public `schemas/` tree, including
  the Image dimensions section, and `docs/validation/P4-qhd.md` at
  `bf39ec373f31bbb347d3b5013a7eee3e92004f2d`. The
  [pinned source record](../../tests/fixtures/engine/v1/SOURCE.md) contains
  the revision and hashes of the 42 files copied from that tree.
- Verification used the mock CLI and synthetic state. No research handoff
  or exposure to Engine implementation, research or private stores occurred.

## 2026-12-20 · S12 new image models

- Role IMPLEMENTATION. Studio baseline `9154e56`. Inputs included the S12
  assignment, project instructions, requirements, plan, selected design and
  demo markup, ADR 0008, Studio source, tests, pinned fixtures, previous
  validation and release notes, and public SwiftUI and AppKit declarations
  in the macOS 27.3 SDK for native menu presentation.
- Engine inputs were limited to the following public documents and the
  [public contract snapshot](../../tests/fixtures/engine/v1/SOURCE.md)
  on `m/n4-flux3-inference`. SHA-256 identifies the working files while
  the branch was changing.

```text
cc8e5596dd7c41489589b009268351a043facac86d72c6507822bc27db3564b2  README.md
0783af2638268701a80228dd41a3d4b23bb244cdd29fc2093478cdb6e26db96f  schemas/README.md
9e11df7cbde2c1a90c757a0a4cb8f1f1223a5b2d1ae7452f86db82b46a45a25c  docs/adr/0026-flux3-local-store.md
9ef4014ecb49be3e49d5d619890f0e40898fcecb16e0596343825e463e5de5fb  docs/adr/0028-flux3-fp32.md
c50d520e8afd3c2104af1b5962638cfa58eaccf9bb5d7528e46e9b302eb5f863  docs/validation/N4-flux3-inference.md
```

- Checks used Studio’s mock CLI and synthetic state. No research handoff,
  exposure to third-party target source or Engine implementation, access to
  real model files, Engine execution or GPU work occurred.

## 2026-12-20 · S12 review follow-up

- Role IMPLEMENTATION, continuing on Studio `1a1014d`. Inputs were the
  independent review findings, Studio instructions, design and plan, source,
  tests, pinned fixtures and validation records including S10, S11 and S12.
  Model comparisons used the public Engine README and N4 validation record
  on `m/n4-flux3-inference` with these SHA-256 digests.

```text
f7af619f1407045f60af978aefa91bbeea81e08c19bdba9afacdb276761b22bb  README.md
c50d520e8afd3c2104af1b5962638cfa58eaccf9bb5d7528e46e9b302eb5f863  docs/validation/N4-flux3-inference.md
```

- The startup checks used isolated mock profiles. No new research handoff,
  third-party source or Engine implementation exposure, real Engine run
  or GPU use occurred. The contract snapshot stayed unchanged.

## 2026-12-20 · Studio 0.3.0 release preparation

- Role IMPLEMENTATION on `release/0.3.0` over `5f79e5d`. Inputs included the
  coordinator's S12 acceptance, compatibility instructions and cold timings,
  Studio project rules, requirements, plan, design, ADRs 0001 and 0004,
  source, tests, CI workflow, release and validation records and notices.
- Public Engine inputs at `8d5232b7616940a5730eb7c57298f5d38375af0b`
  were the [v1 schemas and conformance fixtures](../../tests/fixtures/engine/v1/SOURCE.md)
  and README (SHA-256 `66594fff1643121c6b3fd9d36199f128f3c71c2102970514c5808bd34d42a5a7`).
  All 42 contract files matched the committed bytes.
- [Checks](../validation/S12-new-models.md) used the mock CLI and local
  builds. No research handoff, third-party target source or Engine
  implementation exposure, UI automation, real Engine run or GPU use occurred.

## 2026-12-20 · S13 cached models

- Role IMPLEMENTATION on `m/s13-cache-models` over `7d181d3`. Inputs were
  the owner’s cache decision and execution limits, Studio project rules,
  plan, design, requirements, ADR 0008, product and test sources, Xcode
  project, README, changelog, notices, provenance and validation records
  for S4, S6, S10 and S12, including the draft release notes.
- Engine inputs were public schemas and documentation at
  `bb9fe9fb4c619c94a1dcae49567a079cc765fba7`. The [contract inventory](../../tests/fixtures/engine/v1/SOURCE.md)
  records all 42 file hashes. Public documentation searches for download
  sizes included validation and specification excerpts. Snapshot sizes
  came from E5 validation. SHA-256 for the main documentation inputs follows.

```text
fee8efe690ebdfac3e8346d9ab9aa5a94381c4cf276fe604548005a27a1eb901  schemas/README.md
861b2df5be9ecde3ec61ba940ae83f1d5a1344a179f57b625b8d071027480a59  docs/adr/0031-hugging-face-cache.md
7b8a85ade82cfc2313dd5260e6ceeda5ce60301659ebfb312cf10c8dc0525f7a  docs/validation/E5-cache.md
```

- No new research handoff, research corpus, third-party target source or
  Engine implementation exposure. [Checks](../validation/S13-cached-models.md)
  used synthetic local profiles, the mock CLI and native builds. No live
  Engine, GPU, UI automation or running Studio instance was used.

## 2026-12-20 · S13 independent review fixes

- Role IMPLEMENTATION. Inputs were the owner’s A–G review handoff for the
  uncommitted S13 tree, Studio sources, tests, fixtures, working design and
  decision records. Rechecked the public Engine schema guide, E5 validation
  and ADR 0031 at the same pin. Additional public records at `bb9fe9f` were
  the FLUX 3 asset list, ADR 0026 and the N1 license inventory section.
  SHA-256 values for the three documents follow.

```text
4124d300a91743b583af692548caaf3b15b6a2d8ed2d45d88516afab9d381930  docs/specs/flux3-image-klein-assets.json
eec009e1a2d7db16d566110f38c2c6dd651f96d1d6443c184e3313b3c175936f  docs/adr/0026-flux3-local-store.md
7a3f29633eb5599d3f4c18d38a3fbd8662ff82430ea4b15f48672d55babcf750  docs/provenance/license-inventory.md
```

- Checked official Hugging Face CLI documentation and compared the excluded
  pattern with the published file list. [Validation](../validation/S13-cached-models.md)
  identifies both references, tests and limits. No implementation source
  from the Engine or third-party targets, research corpus or new research
  handoff was used. No exposure reported.

## 2026-12-20 · S14 model information

- Role IMPLEMENTATION. The owner supplied the three approved changes for
  the unpublished 0.3.0 and the review constraints. Studio inputs included
  `059b369`, project instructions, plan, requirements, design, ADRs 0008
  and 0009, README, changelog, session and validation records, the offline
  design sample, Studio and Core code, mock CLI, tests, fixtures, review
  launcher and build configuration.
- Engine inputs were public documentation and schemas at
  `687134b5f843690a9a2ffa22ad32298ed6e93e73`. Searches included published
  validation, ADR and specification excerpts on prompt handling. SHA-256
  values for the principal records and specifications follow.

```text
a6c0287502eb36a893ca1455923603bad1f45c0ebbedf103b252e7dca58a1d5c  docs/validation/P4-qhd.md
3dbd1dee52c05e433068861ad2d1d163238b315de22281902d0fa41350476bf1  docs/validation/N5-flux3-sizes.md
af0248f1575aec0e24c2e8d7a9a71f1596c72fb1607968df6f62e16196fd374b  docs/validation/N4-flux3-inference.md
70f0b2a46c970ad5c087267482bf0764a5a254e7546ac7c5d7cece8e81e306f2  docs/validation/0.3.0-release-notes.md
5383be116b36abb8a146e9fe390d399342e6aaf02d8ffbd5165345366f486f64  docs/validation/E5-cache.md
7b9e4eb377bf933b48006a2ba7c408654c8ecab79b565380609d1d8587b0cd95  docs/adr/0029-flux3-prompt-length.md
7a3f29633eb5599d3f4c18d38a3fbd8662ff82430ea4b15f48672d55babcf750  docs/provenance/license-inventory.md
fee8efe690ebdfac3e8346d9ab9aa5a94381c4cf276fe604548005a27a1eb901  schemas/README.md
c86edfdcc3b5b0d24dfffec331ead0c3f7f598299bf18052587d9731f0858c2d  docs/specs/flux2-klein-4b.md
2430f8aea7bff7dd99965cc3fa92a7b7c6d19543c3f86ec8097682002413ba06  docs/specs/z-image-turbo.md
```

- Checked public publisher cards and license terms for the pinned releases
  and the Apache 2.0 text. [S14 validation](../validation/S14-model-info.md)
  records the links, comparisons, checks and limits. The existing Engine
  [fixture inventory](../../tests/fixtures/engine/v1/SOURCE.md) is unchanged.
  No new research handoff, research corpus, third-party target source or
  Engine implementation source was used. No exposure reported.
- Checks used isolated mock data and native builds. No GPU, live Engine,
  personal cache or preferences, running Studio app or UI automation was
  accessed. The working tree awaits owner and independent review.

## 2026-12-28 · S15 Qwen-Image-2.1

- Role IMPLEMENTATION. Studio base `4d9c321`. Inputs included the owner’s
  S15 request and four reference times, AGENTS, PLAN, DESIGN, README,
  changelog, notices, requirement and ADR excerpts, S13 and S14 records,
  S4 and S6 verification guidance, session records, the offline design
  index, Studio, Core, mock CLI, native tests, build configuration,
  existing Studio fixtures and review tools.
- Engine inputs restricted to the public surface at
  `b25f8f7c5ecd881268fe17a08f637b71d510e60f`. Read the public schemas,
  README and schema guide excerpts, 0.4.0 draft release notes and CLI
  outputs from version, stopped inventory, inspection and offline plans.
  [Contract inventory](../../tests/fixtures/engine/v1/SOURCE.md) records
  all schema and fixture hashes. Additional SHA-256 values follow.

```text
b7efb35ee25290b433eec16b403b4bbc78ee18838dd8655946b300f8ef703104  README.md
5e8cee8e29e7535e60d76e6da28de608098310ad1b4316576745849b4ef47033  schemas/README.md
c6bee61d6b4d86491bb2178292851f4d45af84867c5924083d0f6f38824a57e0  docs/validation/0.4.0-release-notes.md
ed3c5cb783afe825c3a78e0069474a99e7ed0ab57c343028ce998d42f023656a  resut (reported binary digest)
51e636024c9649910ac4b2b7a6922e3ec1b6b90326a023d59cb68f79478e1198  stopped model list JSONL
66aa9565b03286c3312a4d534fecb4cc67ba75d3d3d8f5a4f43d7c0988c366fa  incomplete snapshot inspection JSON
```

- Claude supplied a public CLI event stream for a 1024 × 1024 Qwen job
  cancelled after one step at `b25f8f7` (original SHA-256
  `3943b8bb3d9bb7a87294da2e5a65b3e4c771b191e48df52c74e3ad05ca44d48c`).
  Only the [sanitized replay](../../tests/fixtures/engine/v1/fixtures/qwen-cancel.jsonl)
  enters the fixture inventory. Rechecked the public schemas and guides
  at that pin against the replay and Studio mock output.
- Follow-up inputs from Claude included the CLI 2.8.0 dry-run finding,
  the pending plain download command, card and progress feedback and
  the 1920 × 1088 observation (359 s). The inspection hash above covers
  the original capture. The fixture inventory records the amended mock
  diagnostic pending a fresh capture at the next Engine pin.
- No research handoff, research corpus, third-party target source or
  Engine implementation source was used. No exposure reported. See
  [S15 validation](../validation/S15-qwen-image.md) for the mock and
  isolated checks, remaining limits and review scenes.

## 2026-12-29 · S15 successful generation streams

- Role IMPLEMENTATION, continuing on Studio `1fe6bd8`. Claude supplied
  two Qwen timings (1440 × 2560 at 721 s and 2560 × 1440 at 723 s) and
  four successful public CLI streams at Engine `b25f8f7`. Compared them
  with Studio’s fixtures, mock, stage handling and tests. The original
  streams remain untracked. SHA-256 values for the supplied streams follow.

```text
343ea2dc00c2829c9d8c5f42b2ca39703569a0562c8019bd802aac109db26764  FLUX.2 klein
2d94ab8cbda49869750cd33eb6444b8709d37a7a15290a309e995b685574975f  Z-Image Turbo
5ceccc14deb7a73fe2ba93315a6ba78c50dfc44cf153e2391c8e48a51fb51045  FLUX 3 Image Klein
568b4881824d05de825c1ecaca65ff2bea32a3cd3841c01cb6bc6308a2cc59bb  Qwen-Image-2.1
```

- The [fixture inventory](../../tests/fixtures/engine/v1/SOURCE.md) records
  the sanitized Z-Image replay and substitutions. No research corpus,
  third-party target source or Engine implementation was used.

## 2026-12-29 · Studio 0.4.0 candidate

- Role IMPLEMENTATION, continuing from `d001f31`. Claude supplied the
  2048 × 2048 observation (853 s), the prompt comparison and the release
  assignment. Rechecked Studio’s S15 records, current build settings,
  model UI, tests, notices and release documentation.
- Engine inputs at `6d1c2ea8d74cafda234cc6dbddec386e1e0f8a00` were the
  public schemas and guides, candidate notes and public CLI output. The
  previously built CLI still reported the earlier preview. Used the
  published Standard build procedure with a separate target and Metal
  output, then verified the candidate identity. The [fixture inventory](../../tests/fixtures/engine/v1/SOURCE.md)
  records the schemas, two recaptured responses and earlier replays.
  SHA-256 values for the public inputs and captures follow.

```text
0b09567edc4db63e4d112d2b47a3fae828307ff9467a59d221429c97bc29a424  README.md
5e8cee8e29e7535e60d76e6da28de608098310ad1b4316576745849b4ef47033  schemas/README.md
21e61922828c9e13d594bb0eca245e8a083470771f8d91615d4efb123d9aa4f9  docs/validation/0.4.0-release-notes.md
0ae2880bd03bf97c1f022059d4c52142360d6f971acec33e568b8edcff96746f  resut (reported binary digest)
ff78a129a73905fcdea3cdbb5ff1d76ed58841dff2a9f058402dc2fafd420f4f  version JSON
51e636024c9649910ac4b2b7a6922e3ec1b6b90326a023d59cb68f79478e1198  stopped model list JSONL
90108a04a9839df0c0871ebf8edbe6949563d9a8c0f21de2feff106d4850c7ee  missing snapshot inspection JSON
5d30f9b787ab0c4e4b3c30aea632201a3aecff63b035ce8976b7e4b6ed705546  incomplete snapshot inspection JSON
9a3191e5dccb31d9e3db75b9c18e8f09ecf81f44b92d62482f021f663cfbb8af  missing snapshot plan JSON
753b809308c651a8e19b2b7620e82e2eb537938a5683463d7484f5020c6d3b5a  incomplete snapshot plan JSONL
5e6cc5a7c09b006986e2bf989f8d01c5a540c1ef76f2c87394a238f3e5c2e833  incomplete model list JSONL
```

- No Engine implementation source, third-party target source or research
  corpus was inspected. No exposure reported.

## 2026-12-29 · S15 shared-cache follow-up

- Role IMPLEMENTATION, continuing from `952e8b0`. Used Claude’s test
  request, Studio’s cache runner, Core and tests, S13 and S15 records,
  retained diagnostics and the four public success streams recorded
  above. No new Engine inputs or research handoff. No exposure reported.
- Built for testing, ran the offline suite and replayed the recorded
  progress events. The [live command](../validation/S15-qwen-image.md#opt-in-shared-cache-check)
  remains for the reviewer. No daemon or GPU run.

## 2026-12-29 · S16 full models only

- Role IMPLEMENTATION, branch `m/S16-cached-models-only` from `b3462d9`.
  Used the owner’s approval, repository instructions, PLAN, DESIGN,
  ADR 0009, UI-014 through UI-016 and REL-013, Studio source, the mock
  CLI, pinned public Engine fixtures and recorded sandbox test procedures.
  The public contract inventory and hashes remain in
  [SOURCE.md](../../tests/fixtures/engine/v1/SOURCE.md).
- No new Engine inputs or research handoff. No Engine implementation,
  third-party target source or research corpus read. No exposure reported.
- Verification used isolated mock data. See [PLAN](../../PLAN.md#s16--full-models-only)
  for results and review scenes.

## 2026-12-29 · S16 review follow-up

- Continued in the IMPLEMENTATION role. Used Claude’s findings on `c9507c0`,
  the owner’s E7 and Benchmark decision as relayed by Claude, and the
  revision 1 leftover row supplied in the review. Added a synthetic mock
  scenario for stopped and running inventory and private removal.
- No new Engine implementation or third-party source, research corpus or
  research handoff. No exposure reported.

## 2026-12-29 · S17 Qwen-Image-2.1 Turbo

- Role IMPLEMENTATION, branch `m/S17-qwen-turbo` from `5f5f49a`. Used
  the owner’s approval and supplied handoff, Studio’s requirements,
  decision records, source and tests, and the public Engine inputs below.
- T1 names reviewed Engine candidate `0d7154a`. P7 names loader
  candidate `8a22322`. Compared all 21 public revision-1 schemas with
  Studio’s retained copies. All 44 digests in
  [SOURCE.md](../../tests/fixtures/engine/v1/SOURCE.md) matched.
- Used isolated mock data for tests and layout checks. No Engine
  executable, Engine implementation, third-party target source or
  research corpus was accessed. No exposure reported.

Public Engine input SHA-256 values:

```text
0b5473ae082e45dc5d14a7502640bb20cf442882df329f1adff9c62088f8404d  README.md
e2ac3623f39a29df52c96f9725ad7bb293fe451a196b32625e2882fa51a1e17e  schemas/README.md
ba53e08d227936f624dd71a0f220ce67578f6e183c5f786ee0396669d41350e1  docs/validation/T1-qwen-turbo.md
d9d815792ae673d75bfc5d97ea9d2017ea2420f2c64a93fc4a001bae933e3f83  docs/validation/P7-repeat-jobs.md
```

## 2026-12-29 · Zero load-phase memory

- Role IMPLEMENTATION, branch `fix/load-memory-zero`. Used the owner’s
  approval and description of staged loading, repository instructions,
  README, PLAN, DESIGN, requirements, Studio source and tests, and the
  S4 and S6 test procedures.
- No research handoff or new Engine inputs. No Engine implementation,
  third-party target source or research corpus read. No exposure reported.
- Xcode test actions hit macro-loader and test-service sandbox restrictions.
  The in-process test build passed with `-jobs 5`. Direct XCTest reproduced
  the regression before the fix, then passed 37 core and 63 mock tests with
  two real-Engine opt-ins skipped and zero failures.

## 2026-12-29 · Remember model selection

- Role IMPLEMENTATION, branch `fix/remember-model`. Used the owner's approval,
  repository instructions, README, PLAN, DESIGN, UI-015, Studio and Core source
  and tests, and the S4 and S6 test procedures.
- No research handoff or new Engine inputs. No Engine implementation,
  third-party target source or research corpus read. No exposure reported.
- The normal Xcode test action hit the Swift macro loader and then the test
  service sandbox restriction with the documented in-process flags. Direct
  XCTest reported 108 tests, 106 passed, two real-Engine opt-ins skipped and
  zero failures. Both schemes passed build-for-testing with `-jobs 5`.
  Verification used in-memory preferences and synthetic fixtures. UI tests
  were built only.

## 2026-12-29 · Studio 0.5.0 release candidate

- Role IMPLEMENTATION, branch `release/0.5.0` from `3fa6bee`. Used the
  owner’s Engine 0.5.0 handoff and release authorization, Studio’s history
  since `v0.4.0`, project instructions, README, changelog, plan, design,
  requirements, ADRs, notices, provenance, source, tests and the S4, S6
  and S15 validation records.
- Read only the Engine’s public README CLI material and public schemas
  from the release checkout. All 21 revision-1 schemas matched Studio’s
  retained copies. All 44 digests in
  [SOURCE.md](../../tests/fixtures/engine/v1/SOURCE.md) matched.
- No Engine executable, Engine implementation, third-party target source
  or research corpus was accessed. No exposure reported.
- Used isolated mock data for tests and the adapted layout probe. See the
  [release checks](../../PLAN.md#studio-050-release).

Public Engine input SHA-256 values:

```text
0b5473ae082e45dc5d14a7502640bb20cf442882df329f1adff9c62088f8404d  README.md
e2ac3623f39a29df52c96f9725ad7bb293fe451a196b32625e2882fa51a1e17e  schemas/README.md
```

## 2026-12-29 · Studio 0.5.0 release review follow-up

- Role IMPLEMENTATION, branch `release/0.5.0` from `4ffb337`. Used Claude’s
  two review findings, the repository instructions,
  README, PLAN, release notes, Studio model selection code, the mock CLI,
  the two affected tests and the S4, S6 and S15 verification procedures.
- No new Engine inputs or research handoff. No Engine executable, Engine
  implementation, third-party target source or research corpus accessed.
  No exposure reported.

## 2026-12-30 · Engine 0.6 compatibility

- Role IMPLEMENTATION, branch `m/engine-0.6` from `c418b75`. Used the
  owner’s compatibility handoff, Studio’s project instructions, README,
  changelog, plan, design, requirements, ADRs, provenance, source, tests
  and the Engine 0.5 support and verification records.
- Read the public Engine documents below from `main` at
  `4438be3b634529b1b35c98d6256def7fee765b72` and compared the retained
  public revision-1 schemas and labelled fixtures. See the
  [schema and fixture digests](../../tests/fixtures/engine/v1/SOURCE.md).
- No research handoff or Engine executable. No Engine implementation,
  third-party target source or research corpus accessed. No exposure
  reported. See the [verification record](../../PLAN.md#engine-06-compatibility).

Public Engine input SHA-256 values:

```text
64ae86bfb0565814c9becc3da3f6011013d1d3ce53fee9da8d5b86a36bdaf480  README.md
9d5325e6ed68ae2c2ab13eeda49c34a084f3066b0a99990f5a26f1f2d4913f12  CHANGELOG.md
3f0d21f338b000d61dc18934dd15d5b94ce06ec4fa32f379e54a4c582e1dd5f1  schemas/README.md
e4b9124d0d259938218fb899fdfe8b6ecd18bbd048da2dc6812a59d1bb9a3327  docs/validation/P8-z-image-terminal-step.md
```

## 2026-12-31 — Engine 0.7 compatibility

Implementer/tester. Inputs were the user's version and packaging contract,
AGENTS.md, README, CHANGELOG, PLAN, UI-002, prior session and validation
notes, Studio's Xcode project, core, mock CLI, tests, pinned fixtures and
cache-check script. No external handoff files or research corpus accessed.
Eight focused contract and mock CLI tests passed in direct XCTest runs.
The sandbox blocked the app's Swift macro build. No live Engine or UI run.

## 2027-01-01 — S19 Engine and models panel

Implementer/tester on `m/S19-engine-panel`. Inputs were the owner’s task
and Engine 0.7.0 measurements, AGENTS.md, README, PLAN, CHANGELOG, DESIGN,
UI-002 and UI-014–016, the selected demo in `design/manage/` and shared
styles and samples in `design/ui/` at `b0a2d15`, Studio sources, Xcode
project, tests, mock CLI, review script, ADR 0009 and prior validation and
session records. No research handoff, external target source or research
corpus accessed. No exposure reported.

Xcode compiled the app and tests with the S4 in-process macro flags.
The test service was unavailable. Direct XCTest ran the full CPU bundle
with 108 passes and two real-Engine skips. The UI scheme built for testing
only. No app, UI tests or live Engine ran. The coordinator owns screenshots
and interaction checks. The timing figures were supplied, not remeasured.

### S19 coordinator follow-up, 2027-01-01

Implementer/tester. Inputs were the coordinator’s 17 findings, project
instructions, README, PLAN, DESIGN, UI-002 and UI-014–016, selected demo
styles, S4 validation notes, prior session record, Studio and core sources,
mock CLI, tests, project settings and installed SDK declarations. No research
handoff, third-party target source or corpus access. No exposure reported.
Direct XCTest covered confirmed cancellation before shutdown and rejecting
a cancelled plan. UI verification remains with the coordinator.

### S19 footer correction, 2027-01-01

Implementer/tester. Inputs were the user request, project instructions,
README, DESIGN, PLAN, prior session record, Studio and core sources, tests
and Xcode schemes at 064b8c1. No research handoff or corpus exposure.

### S19 model page Escape, 2027-01-01

Implementer/tester. Inputs were the user request, project instructions,
README, DESIGN, PLAN, prior session record, Studio and core sources,
mock CLI, tests and scheme configuration at 9b705e8. No research handoff
or corpus exposure.

Follow-up implementation used the user’s running-app observations, DESIGN,
EnginePanel.swift and StudioJourneys.swift. No research handoff or corpus exposure.

### S19 interface test follow-up, 2027-01-01

Implementer/tester at f4cdff6. Inputs were the user’s recording observations,
project instructions, README, PLAN, DESIGN, prior session record, Studio and
core sources, mock CLI, download plan fixture, tests and Xcode configuration.
No research handoff or corpus exposure.
