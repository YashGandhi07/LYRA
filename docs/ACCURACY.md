# Accuracy evaluation

Every figure here was measured or worked out as described. Nothing is projected. "Not measured" means not measured.
Last updated 16 Dec 2026 (round 3). Where the evidence comes from:

- **Hand-worked**: expected value computed by hand and checked with a separate Python calculation, not LYRA's code.
- **Held-out**: cases written before the component was run on them, used once, and never used to change it.
- **AI-written**: the cases were written by the same AI that wrote the code. That is a real limitation: the cases
  may share the code's blind spots. Owner-written cases are needed (see "Next" below).

## Summary

| Component | Method | Result | Conditions |
|---|---|---|---|
| Nutrition arithmetic (grams, portions, US cup with density, ounces, label round trip, sodium g→mg) | Hand-worked reference cases R1–R7 | 7/7 exact (tolerance 1e-6) | Mac, `swift test` |
| Energy uncertainty ranges | Hand-worked R6 | 3/3 | Mac |
| Productivity: score weights, task tally, focus achievement across midnight, meetings excluded | Hand-worked P1–P3 | all pass | Mac |
| Weather refresh and staleness rules | Hand-worked W1 | all pass | Mac |
| SRTP encryption and authentication | Published test vectors, RFC 3711 Appendix B.2 and B.3 | pass | Mac |
| SIP digest authentication | Published worked example, RFC 2617 §3.5 | pass | Mac |
| Duplicate-meal detection | Hand-worked R8 | 3/3 | Mac |
| Health question recogniser, held-out v1 (40 cases) | Held-out, first run | **31/40 (77.5 %)**; 2 non-health questions wrongly answered from the user's data | Mac |
| Health question recogniser, held-out v2 (40 cases) | Held-out, first run | **34/40 (85 %)**; 0 wrongly captured | Mac |
| Health question recogniser, round 3: **final sealed set (193 cases**, typos, speech fillers, ambiguous, unsafe requests; committed in 6aaef92 before the changes) | Held-out, first and only run | **190/193 (98.4 %)**; **0** non-health questions answered from the user's data; 1 health question opened the logging screen instead of the weekly summary (nothing can be saved without confirmation) | Mac |
| Same recogniser on its development data (v1 + v2 + dev, 144 cases) | Not independent (developed on it) | 144/144 | Mac |
| Request validator (25 original Shortcuts fixtures) | Recorded verdicts | 25/25, 0 unauthorized allowed | Mac (see TESTING.md) |
| Sentinel career-message classifier | Held-out v2 / v3, first run | 53/60 (0.88), 44/52 (0.85); details in SENTINEL.md | Mac |
| Speech recognition (accents, noise, telephone audio) | — | **Not measured.** Needs the iPhone and recorded speakers | — |
| Food identification from photos | — | **Not measured.** Needs real meal photos on the iPhone | — |
| Nutrition label reading from real packages | — | **Not measured.** Reader tested only on typed label text (AI-written) | — |
| Online food sources (FDC, CNF, Open Food Facts) | Parsers on documented response shapes | Parsers pass; **live responses not checked** (not approved) | Mac |
| Apple Health reads, writes, edits, deletes | — | **Not measured.** Needs the HealthKit capability and the iPhone | — |
| Action execution (Calendar, Reminders) on the device | — | **Not measured on the iPhone** | — |
| Call reply latency, Simulator ↔ Mac | Live calls | 1.4–2.0 s (COMMUNICATION.md) | Simulator + Mac, home Wi-Fi, not the iPhone |

## Nutrition reference cases (`NutritionReferenceCases`)

| Case | Input | Expected (hand-worked) | Actual | Pass |
|---|---|---|---|---|
| R1 | 150 g of a food with 130 kcal and 2.7 g protein per 100 g | 195 kcal, 4.05 g | 195, 4.05 | ✓ |
| R2 | 2 rotis of 40 g at 297 kcal/100 g | 237.6 kcal | 237.6 | ✓ |
| R3 | 1 US cup (236.5882365 ml) at 1.03 g/ml, 42 kcal/100 g | 243.685883595 g, 102.3480711 kcal | same | ✓ |
| R4 | 5 oz (28.349523125 g each) at 250 kcal/100 g | 141.747615625 g, 354.3690391 kcal | same | ✓ |
| R5 | Label "1 bar (55g)", 230 kcal; per 100 g, then 1 bar back | 418.1818 kcal/100 g, then exactly 230 | same | ✓ |
| R6 | 200 kcal with a guessed portion + 100 kcal weighed | range 250–350 around 300 | 250–350 | ✓ |
| R6b | 300 kcal, guessed portion of an estimated recipe | 180–420 (±40 %) | 180–420 | ✓ |
| R7 | Open Food Facts sodium 0.2 g/100 g, 40 g serving | 200 mg/100 g, 80 mg | 200, 80 | ✓ |
| R8 | Same foods and grams 10 min apart / 3 h apart / different grams | warn / no / no | warn / no / no | ✓ |

The ±25 % (guessed portion), ±20 % (estimated food values) and ±40 % (both) ranges are a stated convention, not a
statistical interval: LYRA has no measured error data for portion guesses yet. They are shown so an estimate is
never read as exact.

## Health question recogniser

Round 3 (this round): development used only v1, v2 and a new dev set; the 193-case final set was written and
committed first (6aaef92), then run once at the end. Misses on the final set, kept as they are:

| Question | Got | Expected | Effect |
|---|---|---|---|
| average calories per day this week | none | week summary | Normal path; the model has no health data |
| show my food log for this week | log | week summary | Opens the logging screen; nothing is saved without confirmation |
| how long did i slep | none | sleep | Normal path (4-letter typos are not corrected, to avoid false corrections) |

Changes in round 3, all general rules: spelling correction limited to a fixed vocabulary with protected common
words; speech fillers ignored; "yesterday" answered from yesterday's data (it used to be answered with today's);
how-to, definition, booking and injection phrasing never answered from data. Fixes for the three misses above wait
for a new sealed set, so this result stays a fair first-run measure.

Round 2 and earlier:

Misses on held-out v2 (first run, kept as they are):

| Question | Got | Expected | Effect |
|---|---|---|---|
| sugar intake this morning | none | sugar today | Normal path; the model has no health data, so it can't answer with numbers |
| what did my eating look like this week | none | week summary | same |
| did i walk much today | none | steps | same |
| when did i wake up | none | sleep | same |
| my run this morning | none | workout | same |
| health trends | none | trends | same |

The two v1 errors that mattered most ("how many calories are in an apple" answered with the user's intake, "how do I
sleep better" answered with sleep data) led to two rules: general food questions ("in an apple", "per 100 g") and
advice words are never answered from the user's data. v2 then measured 0 such errors.

## Live data sources (16 Dec 2026, one request each, approved)

The real responses were parsed by LYRA's own code and the same fields read independently with a Python script.

| Source | Request | LYRA parsed | Raw response | Result |
|---|---|---|---|---|
| Open-Meteo | Toronto current + daily | 0.6 °C, high 1.8 / low −0.9, 12 hours | (same request) | Decodes; values plausible for the date |
| Canadian Nutrient File | food code 5 nutrient amounts | 85 kcal, protein 6.76, carbs 8.29, fat 2.8, sugar 1.74, fibre 1.0 g, sodium 311 mg | identical (ids 208/203/205/204/269/291/307) | Pass |
| Open Food Facts | barcode 3017620422003 | 539 kcal, protein 6.3, carbs 57.5, fat 30.9, sugar 56.3, fibre 0, sodium 42.8 mg | identical (sodium 0.0428 g ×1000; fibre 0 is in the record) | Pass |
| USDA FDC | not run | — | — | Needs the owner's API key |

## Other areas

| Area | What is verified, and how | Not yet verified |
|---|---|---|
| Voice | End-of-speech detector and barge-in timing (event-based tests); Nicole text chunking and fallback policy | Recognition accuracy (accents, noise), Nicole quality and latency (model not approved) |
| Telephone | SIP parsing, digest (RFC 2617 example), SRTP (RFC 3711 vectors), TLS policy, simulated-carrier calls, call limits and quiet hours, duplicate-call prevention; Simulator ↔ Mac calls with 1.4–2.0 s replies | Any live carrier call; iPhone CallKit, echo cancellation |
| Productivity | P1–P3 reference cases; measured, recorded and scheduled kept apart | On-device Reminders/Calendar data |
| Weather | W1 reference cases; decoding of Open-Meteo responses; stale data hidden after 6 h | Live requests (weather not turned on) |
| Calendar and reminders | Schedule answers without the model; reminder routing; DST day boundaries | On the iPhone with real calendars |
| Automations | One notification ID per automation (no duplicates); defaults off; health reminders contain no numbers | Notifications firing on the iPhone |
| Authentication | Local-only mode works without an account | Sign in with Apple and email sign-in are not built (infrastructure not approved) |
| Membership and Wallet | Membership ID, dates and pass contents; pass archive format; signing script with a test certificate | A real signed pass in Apple Wallet (needs the paid developer program) |
| Health | All of the above | HealthKit on the iPhone |

## Data integrity checks (tests, not measurements)
- Unknown nutrients stay unknown; totals mark lower bounds (`NutritionHistory`, `NutrientTotals`).
- Days follow the local calendar across a DST change (Toronto, 8 Mar 2026).
- Sleep from iPhone and Apple Watch overlapping is merged, not added.
- LYRA's own Apple Health samples are excluded when reading other apps' food logs.
- Unreadable nutrition or activity files are kept aside, never overwritten; newer file versions are refused, not misread.
- Saved foods from before a new field existed still load.

## Known limitations
- All recogniser cases are AI-written. Accuracy on the owner's own phrasing is unknown.
- Raw vs cooked: foods can carry a state (raw, cooked, dry, as sold) when the source gives one; LYRA doesn't
  convert between them (no reliable yield factor without a source such as CNF yield data).
- Cooking fat is asked about for dishes usually cooked in it, but its amount is the user's estimate.
- Photo suggestions use Apple's general image classifier, which knows few Indian dishes by name (it has biryani,
  curry, naan, samosa, rice, dumpling; not dal, roti or paratha). Those are typed.

## Next
1. Owner-written held-out set (about 40 health questions in your own words): the only way to measure the recogniser
   on phrasing that wasn't written by the code's author. Then a new sealed set before fixing the three round-3 misses.
2. On the iPhone: 20 real packaged-food labels (exact label values as reference), 20 meal photos (top-4 suggestion
   contains the main food?), speech recognition on recorded phrases in quiet and noisy rooms.
3. After approval: compare 10 FDC/CNF foods against the providers' website values.
