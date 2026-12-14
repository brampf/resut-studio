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
