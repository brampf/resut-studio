# Who worked on what

This page sums up how Studio was written. The
[full log](https://github.com/brampf/resut-studio/blob/6b05d4cc497a4242d3d7e9780c382518b9684e1a/docs/provenance/sessions.md) up to 1 January 2027 has one entry per session.

| Role | Who | Work |
|---|---|---|
| Implementer | Codex sessions | Wrote Studio, its tests and most documentation |
| Reviewer | Claude sessions | Planned the work, reviewed each milestone and ran checks with the real Engine |
| Decision owner | The project owner | Chose the design and approved merges and releases |

**What they used.** Studio needed no research role, because it contains no image-generation code.
Its inputs were Apple's SDK and the Engine's public commands, schemas and documentation. The
[fixture record](../../tests/fixtures/engine/v1/SOURCE.md) names their versions and checksums.

**What they did not use.** The entries record no access to the Engine's source or private
files, to the research files or to other image apps' source.

**Limits.** The separation relied on instructions and records. What the AI models saw in
training is unknown.

## New entries

Add one line per milestone with the date, role, commit, inputs and any exposure to restricted material.
Name each source read outside the repository with its revision and access date. Give full hashes only for items handed over.

- 2027-01-01 · Reviewer. Shortened this log and the plan. No product code, no exposure.
- 2027-01-01 · Reviewer. Rewrote design, decisions and agent instructions to the current state. No product code, no exposure.
- 2027-01-01 · Implementer · Base `0f859ef` plus staged edits. Checked supplied findings against Studio code, tests and docs. No outside sources or exposure.
- 2027-01-01 · Implementer on `8feb80f`, then reviewer. Token counter, technical details, build details, toolbar and model check, after the owner tried the app. Inputs: Studio code and public Engine formats. Checked with the real Engine. No exposure.
- 2027-01-01 · Implementer on `2d54620`, then reviewer. Image in progress in the history, stable size, live token count, memory warnings and copy buttons, after the owner tried the app. Inputs: Studio code and public Engine formats. Checked with the real Engine. No exposure.
