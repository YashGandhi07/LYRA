# Sentinel: job-message classification

Sentinel decides whether a message (delivered through a Shortcuts personal automation, since iOS apps can't read
Mail or Messages) is job news, what kind, and whether it deserves an alert. Everything runs on the device.

## Categories (v2+)
`jobOffer`, `interviewInvite`, `interviewReschedule`, `technicalAssessment`, `recruiterOutreach`, `referral`,
`opportunityAlert` (job-board and careers-site listings), `applicationUpdate`, `rejection`, `suspicious` (scams and
messages that try to instruct the assistant), `notJobRelated`. Each job message also gets an internship/co-op flag.

## How a message is classified
1. **Scam check (rules, first).** Payment or gift-card requests, banking details, passwords, ID documents, hiring moved
   to a chat app, "earn $X an hour", plus any text that tries to instruct an assistant. A score of 5 or more means
   `suspicious`, which goes to the digest as a warning and never rings.
2. **Three signals vote:**

   | Signal | Votes |
   |---|---|
   | Deterministic phrase rules | 2 if confident about a job label, else 1 |
   | Naive Bayes word model (lemmas and lemma pairs, Apple `NLTagger`) | 2 |
   | Nearest development messages by Apple's built-in sentence embedding (`NLEmbedding`) | 1 |

   Ties go to the rules, then the word model. All three are on-device and deterministic, and none uses a language model.
3. **Optional Foundation Models labeler,** only when the vote is uncertain and the device isn't hot or in Low Power Mode.
4. **Urgency.** Offer → high; interview or reschedule → high when it's today/tomorrow/soon, else normal; assessment →
   normal; others lower. Only labels chosen by the **rules** can be high. Learned labels and model labels are capped
   at normal and shown as "Possible …". Any scam sign caps urgency at normal.
5. **Notification policy.** Quiet hours (22:00–07:00, high urgency only), at most 3 alerts an hour, duplicate filter
   (hashes only), and no sender or content on the lock screen by default.

## Data
Every message is synthetic. Files: `LYRAKit/Sources/LYRAKit/Sentinel/Resources/dev.jsonl` and
`LYRAKit/Tests/LYRAKitTests/Fixtures/sentinel/`.

| Split | Size | Role |
|---|---|---|
| Development | 157 | Rules and both learned models are built from it |
| Validation | 50 | Used to compare designs and choose the vote weights |
| Held-out v2 (`test.jsonl`) | 60 | Frozen (hash-checked) before any v2 work; scored once |
| Held-out v3 (`test2.jsonl`) | 52 | Frozen after the v2 result, before any v3 change; scored once |

Guards enforced by tests:
- every rule pattern (each top-level alternative) must match at least one **development** message;
- development messages written after the first freeze may not share any 5-word sequence with validation or held-out data;
- both held-out files are hash-locked.

## Results
All runs: Apple M5 Mac, macOS 26.6.2. No language-model calls.

| Evaluation | Accuracy | Macro-F1 | Missed important | False urgent | Missed scams |
|---|---|---|---|---|---|
| v1 rules on the old 8-message held-out set (previous round) | 2/8 | – | – | – | – |
| v2 rules only, validation | 36/50 | 0.74 | 6 | 0 | 1 |
| v2 combined, validation (tuned on it, so optimistic) | 47/50 | 0.93 | 0 | 0 | 0 |
| **v2 combined, held-out v2 (independent, once)** | **53/60 (0.88)** | **0.89** | 3 | 0 | 1 |
| **v3 combined, held-out v3 (independent, once)** | **44/52 (0.85)** | **0.85** | 2 | 0 | 0 |

"Missed important" means an offer, interview, reschedule or assessment that would not produce a notification.
"False urgent" means a high-urgency (ringing-level) alert for a message that shouldn't ring.

Per-class precision, recall, F1 and the confusion matrix for every split are printed by
`SentinelEvaluationTests` and by `lyra-probe --sentinel-eval <file.jsonl>`.

Held-out v3 per class (P/R/F1):

| Category | P / R / F1 |
|---|---|
| offer | 1.00 / 0.67 / 0.80 |
| interview | 0.71 / 1.00 / 0.83 |
| reschedule | 1.00 / 0.75 / 0.86 |
| assessment | 1.00 / 1.00 / 1.00 |
| recruiter | 0.80 / 1.00 / 0.89 |
| referral | 0.67 / 0.67 / 0.67 |
| alert | 1.00 / 0.75 / 0.86 |
| update | 1.00 / 0.75 / 0.86 |
| rejection | 0.80 / 1.00 / 0.89 |
| suspicious | 0.75 / 1.00 / 0.86 |
| other | 0.86 / 0.75 / 0.80 |

## What went wrong along the way (kept on purpose)
- **Leakage, round 1.** My first v2 rule draft scored 46/50 on validation. Several of its phrases ("room conflict",
  "is out sick", "work-term agreement", "SIN number"…) came from validation and held-out messages I had just written.
  I added the "every pattern must match development data" test and rewrote the rules. The honest validation score
  for rules alone was 34–37/50.
- **Leakage, round 2.** New development messages repeated held-out wording ("offer you the role of", "the winter co-op
  term"). I added the 5-word overlap test, and it caught more examples before they could count.
- **A silently changed fixture.** While copying the original corpus into the development split I had reworded one line
  (I4). A failing regression test exposed it, and the original text was restored.
- **v2 dropped real offers.** The v1 rule "a learned label can't claim an offer without offer wording" turned 3 of 6
  held-out offers into silent "not job-related" results. v3 keeps them as "Possible job offer" at normal urgency.
- **CPU work on the cooperative pool.** The word model and embeddings, run synchronously in async code, delayed
  unrelated timeouts in the test suite. Sentinel work now runs on its own utility queue, and patterns are precompiled.
- **Email text versus the injection screen.** "A new role…" and "iOS Developer:" tripped request-injection patterns.
  Message scanning now uses a narrower copy; the request screen is unchanged.

## Cost (measured, M5 Mac, debug build)
| Step | Cost |
|---|---|
| Build the embedding index (first use) | ~0.93 s |
| Build the word model (first use) | ~0.09 s |
| Rules | ~1.5 ms per message |
| Word model | ~0.3 ms per message |
| Embedding neighbours | ~19 ms per message |

iPhone figures are not measured yet.

## Limits
- All data, including both held-out sets, was written by the same person (with AI assistance). The scores show
  generalisation to new wording in that style, not to a real inbox. The strongest next step is a set written by
  someone else, or by the project owner, scored once.
- A casual reschedule with no job words ("can we do 2pm instead?") isn't flagged on purpose. A friend's identical
  message would otherwise become an interview alert.
- The development set is small, so the word model makes odd mistakes on short messages ("we want you on the team!!
  Paperwork coming" → rejection).
