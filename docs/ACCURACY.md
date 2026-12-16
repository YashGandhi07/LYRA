# Accuracy evaluation

Every figure here was measured or worked out as described. Nothing is projected. "Not measured" means not measured.
Last updated 16 Dec 2026. Where the evidence comes from:

- **Hand-worked**: expected value computed by hand and checked with a separate Python calculation, not LYRA's code.
- **Held-out**: cases written before the component was run on them, used once, and never used to change it.
- **AI-written**: the cases were written by the same AI that wrote the code. That is a real limitation: the cases
  may share the code's blind spots. Owner-written cases are needed (see "Next" below).

## Summary

| Component | Method | Result | Conditions |
|---|---|---|---|
| Nutrition arithmetic (grams, portions, US cup with density, ounces, label round trip, sodium g→mg) | Hand-worked reference cases R1–R7 | 7/7 exact (tolerance 1e-6) | Mac, `swift test` |
| Energy uncertainty ranges | Hand-worked R6 | 3/3 | Mac |
| Duplicate-meal detection | Hand-worked R8 | 3/3 | Mac |
| Health question recogniser, held-out v1 (AI-written, 40 cases) | Held-out, first run | **31/40 (77.5 %)**; 2 non-health questions wrongly answered from the user's data | Mac |
| Same, after fixing the rules on v1 | Not independent (tuned on v1) | 40/40 | Mac |
| Health question recogniser, held-out v2 (AI-written, 40 cases) | Held-out, first run | **34/40 (85 %)**; **0** non-health questions captured; 6 health questions missed (they fall back to the normal path) | Mac |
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
1. Owner-written held-out set (about 40 health questions in your own words) to measure the recogniser on real phrasing.
2. On the iPhone: 20 real packaged-food labels (exact label values as reference), 20 meal photos (top-4 suggestion
   contains the main food?), speech recognition on recorded phrases in quiet and noisy rooms.
3. After approval: compare 10 FDC/CNF foods against the providers' website values.
