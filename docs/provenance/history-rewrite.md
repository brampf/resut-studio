# History rewrite of 2026-12-08

Before public release, the whole history was rewritten to remove absolute local
paths from tracked files. The only content change in every rewritten commit is that
the workspace prefix was replaced by `../`. Commit hashes recorded in this
repository before that date refer to the old history; this table maps them.

| Old | New | Subject |
| --- | --- | --- |
| `03867b6` | `72a0170` | Defer UI and accessibility tests to one final pass in S6 |
| `0b55e74` | `2cd5ac6` | Remove absolute local paths and forbid them in tracked files |
| `1be2fe7` | `62d2dac` | Defer Studio until after Benchmark core and Engine optimization |
| `3fd74c9` | `620c54a` | Plan Studio milestones S1–S7 and resolve 2048 capability versus budget |
| `884dce3` | `304cb92` | Extend the public-release rule to personal and environment details |
| `a1801e0` | `a1801e0` | Set up repository: requirements baseline, agent workflow and plan |
