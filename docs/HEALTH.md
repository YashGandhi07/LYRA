# Health & Nutrition

Status (16 Dec 2026): logic built and tested in LYRAKit (28 tests); screens built and checked in the Simulator.
**Not yet verified on the iPhone.** The HealthKit capability is now in the signed build and the free Personal Team
signs it (16 Dec); reads and writes have not run on the iPhone yet (see the checklist).

## Rules
1. **Unknown is not zero.** A nutrient a source doesn't give is `nil`; totals that miss it are shown as "≥" (a lower bound).
2. **Every value has a source**: `database(name, id)`, `label`, `manual` or `estimate`. An amount the user guessed marks the food as an estimate.
3. **LYRA ships no nutrition values.** Numbers come from a package label, the user, or (once approved) a named database.
4. **Eaten and burned energy are never combined.** Total burned is shown only when both active and resting energy are known.
5. **Goals are the user's own**, optional, bounded (800–6000 kcal), with a note below 1200 kcal. LYRA never proposes one.
6. **No medical advice.**

## Code
| Part | File | Tested |
|---|---|---|
| Nutrients, units, servings, foods, meals, validation, goals, archive, history | `LYRAKit/Health/Nutrition.swift` | yes |
| Meal text ("two rotis, dal and rice") → foods + questions | `LYRAKit/Health/MealText.swift` | yes |
| Nutrition Facts reader (Canadian bilingual and US) | `LYRAKit/Health/LabelReader.swift` | yes |
| Apple Health de-duplication, sleep merging, call disclosure | `LYRAKit/Health/HealthData.swift` | yes |
| Storage (atomic JSON, file protection, unreadable file kept) | `LYRA/Nutrition/NutritionStore.swift` | built |
| HealthKit reads/writes | `LYRA/Nutrition/HealthKitService.swift` | built, not device-tested |
| Screens, logging, label and barcode scanning (VisionKit) | `LYRA/Nutrition/NutritionView.swift`, `LogMealView.swift` | Sim-checked (no camera in Sim) |

## Calculations
- Nutrients for an amount = value per 100 g × grams / 100. Volumes convert to grams only with a density from the source; named portions only with a weight.
- Plausibility: no negatives; per-100 g limits (energy ≤ 902 kcal, macros ≤ 100 g together, sugar ≤ carbohydrate); energy within ±25 % + 20 kcal of 4·protein + 4·carbohydrate + 9·fat when all are known (catches kJ typed as kcal).
- Days are local calendar days (`Calendar.startOfDay`), so DST days of 23 or 25 hours and travel are handled correctly.
- Averages are per **logged** day; empty days are not counted as zero.
- Sleep: asleep stages from 18:00 the evening before to 12:00, overlapping iPhone/Watch intervals merged (union).
- Steps and energy use HealthKit statistics queries, which already de-duplicate overlapping iPhone and Watch samples.
- Meals LYRA writes carry the sync identifier `lyra.meal.<uuid>.<nutrient>` and a version; an edit replaces them; when reading other apps' food logs, LYRA drops its own samples by source and identifier.

## Food logging methods
| Method | State |
|---|---|
| Text, and voice through keyboard dictation | Built: foods listed, amounts asked for, confirmation before saving |
| Nutrition label scan | Built (VisionKit text, on device), user checks every value |
| Barcode scan | Built: matches foods you saved with that barcode; unknown codes are linked once you enter the label |
| Saved foods, favourites, manual entry, editing, deletion | Built |
| Food database search (USDA FoodData Central, Canadian Nutrient File) | Requests and parsers tested offline; **network off until approved** ([NUTRITION_SOURCES.md](NUTRITION_SOURCES.md)) |
| Online barcode lookup (Open Food Facts) | Same: tested offline, off until approved |
| Photo meal identification | Built: Apple's on-device classifier suggests food names (allow-list of 150 food labels checked against Vision's taxonomy); amounts always asked. Not yet tried on real meal photos |

## Diagrams

```mermaid
flowchart LR
    U[You: text, voice, label, barcode]:::blue --> P[MealText / LabelReader<br/>deterministic, no model]:::teal
    P --> Q{Every food has<br/>values and an amount?}:::amber
    Q -- no --> A[Ask: how much, what's in it]:::amber --> U
    Q -- yes --> V[FoodValidator<br/>ranges, 4/4/9 check]:::amber
    V -- refused --> X[Error shown, nothing saved]:::red
    V -- ok --> C[Confirm totals]:::blue --> S[(nutrition.json<br/>atomic, file protection)]:::rose
    S --> H[NutritionHistory<br/>days, averages, goals]:::teal --> UI[Health & Nutrition, Home]:::blue
    C -. only if turned on .-> W[HealthKit write<br/>sync id + version]:::blue
    DB[USDA FDC / CNF lookup]:::planned -.-> Q
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef amber fill:#FEF3C7,stroke:#D97706,color:#451A03,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
    classDef planned fill:#F8FAFC,stroke:#64748B,color:#334155,stroke-dasharray:6 4
```

```mermaid
flowchart TB
    subgraph Device[This iPhone: health data never leaves it]
        HK[(Apple Health)]:::rose
        NS[(LYRA nutrition.json)]:::rose
        SVC[HealthKitService<br/>reads on screen open only]:::teal
        MERGE[HealthMerge / SleepSummary<br/>drop LYRA's own samples, merge overlaps]:::teal
        UI[Screens]:::blue
        CALL[Telephone calls]:::slate
        LOG[System Health log<br/>fixed messages only]:::slate
    end
    HK --> SVC --> MERGE --> UI
    NS --> UI
    UI -. opt-in write .-> HK
    MERGE -. blocked unless 'health on calls' .-> CALL
    NS -. never .-> LOG
    NET[Servers, accounts, AI services]:::red
    NS -. never .-> NET
    classDef blue fill:#DBEAFE,stroke:#2563EB,color:#0B254F,stroke-width:1.5px
    classDef teal fill:#CCFBF1,stroke:#0D9488,color:#042F2E,stroke-width:1.5px
    classDef rose fill:#FFE4E6,stroke:#E11D48,color:#4C0519,stroke-width:1.5px
    classDef slate fill:#E2E8F0,stroke:#475569,color:#0F172A,stroke-width:1.5px
    classDef red fill:#FEE2E2,stroke:#DC2626,color:#450A0A,stroke-width:1.5px
```

## Assistant, briefing, Insights, reminders
- Health questions ("how many calories have I eaten today", steps, sleep, workout, weekly trends, "log my lunch")
  are recognised by `HealthQuestion` and answered by `HealthAnswers` from local data, typed or spoken. The model is
  bypassed, so health data never enters its context and no number can be invented. "Log my lunch" opens the
  logging sheet; nothing is saved without confirmation.
- Telephone calls never get this answerer, so health is never spoken on a call. `HealthDisclosure` keeps the rule
  if a "health on calls" option is ever added.
- Daily Briefing: an opt-in line (yesterday's logged calories, last night's sleep).
- Insights: a Health & Nutrition card; it never affects the productivity score.
- Automations: Meal Logging, Hydration and Activity Summary reminders, off by default, with no numbers in the
  notification text (they show on the lock screen).
