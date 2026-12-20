# Health and Nutrition Data

> **Draft for review.** Written to describe how LYRA actually works. It has not been reviewed by a lawyer and is not a statement of legal compliance.

_Last updated: 16 December 2026 · Maintainer: Yash Gandhi_

## What LYRA keeps
- **Meals you log**: foods, amounts, nutrition values and where each value came from (a package label, your own entry, or a named database). Stored in one file on this device, protected by iOS data protection, never synced to an account or to iCloud.
- **Your saved foods, favourites and goals.** Goals are optional, set by you, and off by default.

## Apple Health
Apple Health is off until you connect it in Health & Nutrition. LYRA then reads only: steps, walking distance, active and resting energy, exercise minutes, workouts, sleep, resting heart rate, weight and food logs. Reads happen when you open these screens; there is no background access. LYRA writes meals to Apple Health only if you turn on *Save meals to Apple Health*, and removes its own copy when you delete a meal. LYRA never reads clinical records.

## The camera
Used only while you scan a Nutrition Facts label or a barcode. Text and codes are read on this device; no photo is kept or sent.

## What LYRA never does with health data
- Send it to a server, an account, an AI service or a carrier.
- Speak it on a telephone call unless you separately allow health on calls.
- Put it in diagnostics or System Health (those contain only fixed, general messages).
- Give medical advice, diagnose or claim clinical accuracy. Values are only as accurate as their source; estimates are marked.

## Your choices
- **Correct**: tap any meal to edit it.
- **Export**: You → Your Data → Export nutrition.
- **Delete**: delete single meals, or You → Your Data → Delete nutrition history. Data written to Apple Health is managed in the Health app.
- **Stop**: You → Health & Nutrition → Apple Health → Stop using Apple Health, or revoke access in Settings → Health → Data Access.
