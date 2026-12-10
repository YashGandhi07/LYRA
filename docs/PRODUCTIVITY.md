# Productivity insights

How the Insights tab gets its numbers. The code is `LYRAKit/Sources/LYRAKit/Productivity/` (pure, tested) and
`LYRA/ActivityStore.swift` (the file on disk). Tests: `ProductivityTests` in
`LYRAKit/Tests/LYRAKitTests/ProfileAndProductivityTests.swift`.

## What LYRA can see

| Source | Evidence | Examples | Counts towards the score |
|---|---|---|---|
| Sessions LYRA timed | **Measured** | Focus Mode and study sessions started in Automations | Yes |
| Reminders (with permission) | **Measured** | A reminder's completion date | Yes |
| Your own entries | **Recorded** | "I studied for 45 minutes this morning" (the + button) | Yes |
| Calendar (with permission) | **Scheduled** | Meetings that have already ended | **No** |

A meeting on the calendar doesn't prove it happened, so meetings appear in the breakdown as *scheduled* and never
affect the score.

LYRA has **no access** to Screen Time, other apps' usage, Messages, phone calls or email, so none of those appear.
Sample data is never used in Insights: without Calendar or Reminders access, the matching card says how to connect
instead of showing numbers.

## Periods

| Range | Covers | Chart buckets | Compared with |
|---|---|---|---|
| Today | midnight to now | 3-hour blocks | yesterday |
| 7D | today and the 6 days before | days | the 7 days before |
| 30D | today and the 29 days before | days | the 30 days before |
| 90D | today and the 89 days before | weeks | the 90 days before |

A session that crosses the start of a period only counts for the part inside it.

## Formulas

- **Task completion** = completed ÷ planned.
  A reminder is *planned* for a period if it was due in it or completed in it; *completed* if its completion date is
  in the period. No planned tasks → no value (not 0%).
- **Work time** = focus + study + deep-work minutes (measured or recorded).
- **Focus achievement** = work time ÷ (daily goal × days in the period), capped at 100%.
  The daily goal defaults to 120 minutes and can be set from 15 to 720 minutes in Insights.
  Before anything has ever been tracked, there is no value (not 0%).
- **Productivity score** = 50% task completion + 50% focus achievement.
  If only one of the two has a value, the score is that one. If neither does, no score is shown.
- **Comparison** = this period's score − the previous period's score, same length, immediately before.

The weights are equal on purpose: the two parts measure different things (getting tasks done, protecting time to
work), and there's no evidence to favour one. They're written down here so they can be questioned and changed.

## Storage

- One JSON file: `Application Support/LYRA/activity.json`, versioned (`version: 1`), written atomically, protected
  until the first unlock after a restart. It survives app restarts and updates and is never synced.
- Records are validated before saving: the end must be after the start, at most 12 hours long, not in the future,
  and not older than 400 days. Calendar meetings are never stored (they're read from Calendar when needed).
- The history keeps the last 400 days and at most 20,000 records. A file from a newer app version is refused rather
  than misread; an unreadable file is set aside (not overwritten) and a new history is started.
- Delete everything from **You → Your Data → Delete activity history**.

## What it doesn't do

- It doesn't infer productivity from anything it can't see, and it doesn't estimate missing data.
- It doesn't run in the background. A session that finishes while LYRA is closed is saved the next time LYRA opens.
