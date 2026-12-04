# Sentinel evaluation data (synthetic)

All messages are invented. Names, companies and addresses are fictional (`.example` domains); platform names such
as LinkedIn, Indeed and Handshake appear only as realistic context. No real messages were used.

| Split | File | Purpose | Rule |
|---|---|---|---|
| Development | `../../../../Sources/LYRAKit/Sentinel/Resources/dev.jsonl` | Rules and the embedding exemplar bank are built from it | Look at it freely |
| Validation | `validation.jsonl` | Choose thresholds and compare designs | Look at scores, change design, re-check |
| Held-out test | `test.jsonl` | Final, one-time evaluation | **Frozen before any classifier work.** Not used for tuning |

`test.jsonl` was written first and committed before the classifier was changed.
SHA-256: `61d06ea487d6797666b3acd92e83daed43f2f2785a1b265c288787e7c84908e3`.
`SentinelEvaluationTests` verifies this hash, so any edit to the test set fails CI.

Caveat: all three splits were written by the same author (with AI assistance), so they share a style. The held-out
score shows generalisation to new wording by that author, not to real inboxes. A set written by someone else is the
next step.

The old 8-message held-out set (H1–H8) was looked at during the previous round, so it can't be used as held-out data
again. It has been folded into the development split.
