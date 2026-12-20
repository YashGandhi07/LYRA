# Feature audit

Every user-facing feature, what it really does, and how it was checked. Statuses:

- **Verified (iPhone):** run on the physical iPhone 18 Pro.
- **Tested:** covered by automated tests, or by logged live runs on a Mac.
- **Built:** compiles for iOS and macOS and works in the Simulator; not yet confirmed on the iPhone.
- **Needs permission:** works only after the user grants access; until then LYRA shows labelled sample data or says
  what's missing.
- **Planned:** not built. Shown in the app, if at all, with a *Planned* label and no working control.
- **Not possible:** iOS doesn't allow it, or it is refused on purpose.

Last updated 2026-12-13. The v1 design was installed and opened on the iPhone on 2026-12-04. The current v3 build
is installed, but it can't run until the developer certificate is trusted again on the phone, because free signing
expires after 7 days.

## Assistant and conversation

| Feature | What it really does | Status |
|---|---|---|
| Typed and spoken conversation | `DialogueSession` with the on-device model; 8-turn, 10-minute memory; replies cleaned by `ReplyGuard` | Tested (Mac, live model) |
| General-purpose instructions | Everyday questions, planning, study, projects, travel ideas, career; today's date in the prompt | Tested (prompt); live quality not yet judged |
| Schedule questions | Routed to a typed `checkSchedule` with no model call, then read from EventKit | Tested |
| Response cards | Schedule or task card under the reply, from the same data as Home | Built |
| Follow-up suggestions | Chips after the last reply | Built |
| Career updates question | Answered locally from Sentinel's session list | Tested |

## Actions

| Action | What it really does | Status |
|---|---|---|
| Check my schedule | Reads today's events | Tested; needs permission for real data |
| Search the web | Builds a DuckDuckGo link from the checked term. The app shows *Open in Safari*; Siri opens it after confirmation | Tested (link); built (opening) |
| Open Safari | Same, with the search start page | Tested (link); built (opening) |
| Add a reminder | *New Reminder* sheet → `ReminderDraft` checks → EventKit, default list | Built; needs permission |
| Mark a reminder done | Tap the circle → EventKit; *Undo* restores it | Built; needs permission |
| Start my day plan | Two checked steps (schedule, weather search link) after approving the plan | Tested (plan runner) |
| Text, call, pay, delete, open other apps | Refused before the model is asked | Tested (refused) |

## Daily Briefing

| Feature | What it really does | Status |
|---|---|---|
| Greeting, date, schedule, priorities, reminders | Built deterministically from EventKit or the labelled sample day | Tested |
| Spoken briefing | Best installed Apple voice, stops on leaving the screen | Built |
| Weather, hourly forecast, sunrise, sunset, wind | Open-Meteo, opt-in, approximate location, cached, attribution shown | Built; off by default, not yet run against the live service |
| Clouds over the landscape | Drawn from the real forecast's cloud level; none when weather is off | Built |
| Important update | The most important Sentinel item this session, or an empty state | Built |
| Commute | Not connected; needs a maps service | Planned |

## Insights

| Feature | What it really does | Status |
|---|---|---|
| Today, 7D, 30D, 90D | `ProductivityReport` over the period, compared with the previous period of the same length | Tested |
| Score | Average of task completion and focus-target progress; empty when there is no data | Tested |
| Focus, study, deep work | From measured sessions and recorded entries | Tested |
| Meetings | Calendar time, labelled *Scheduled, not confirmed*; never part of the score | Tested |
| Charts | Bars by hour, day or week; donut breakdown; task ring | Built |
| History | `activity.json`, kept across restarts and updates | Tested (archive); built (file) |
| Delete history | You → Your Data → Delete activity history, after confirmation | Built |
| Screen Time, app usage, Messages, calls | iOS gives apps no access | Not possible |

## Automations

| Feature | What it really does | Status |
|---|---|---|
| Morning briefing, smart reminders, follow-ups, study routine, plan tomorrow | Daily local notification at the shown time; the switch is on only if it's scheduled | Built; needs notification permission |
| Focus and study sessions | Timed; saved to Insights as measured, also when they end while LYRA is closed | Built (session); tested (records) |
| Custom routines | Up to 10 named daily notifications | Tested (validation); built |
| Job alerts | Sentinel classifies messages shared by a Shortcuts personal automation; alerts respect quiet hours and a cap | Built; labelled *Uses Shortcuts* |
| Wake-up alarm | AlarmKit alarm that opens the LYRA Call screen | Built; needs alarm permission |
| Travel updates | — | Planned; shown without a switch |

## Apple integration

| Feature | What it really does | Status |
|---|---|---|
| "Hey Siri, connect me to LYRA" | `StartLYRAConversationIntent` opens the voice screen | Built |
| Ask LYRA, Check My Schedule, Search, Open Safari | App Intents through the full pipeline; system confirmation for changes | Built |
| Action Button, Spotlight | Any App Shortcut above | Built |
| Control Center | *Talk to LYRA* control (LYRAControls extension) | Built |
| Notifications | Local notifications with LYRA's icon; no personal details on the lock screen | Built |
| Focus filters | — | Planned |

## Voice

| Feature | What it really does | Status |
|---|---|---|
| Speech recognition | `SpeechAnalyzer` on the device, only while a turn runs | Built |
| End-of-speech detection | `SilenceEndpointer` | Tested |
| Barge-in, hands-free follow-ups | Turn-taking state machine in an actor | Tested (state machine) |
| Voices, previews, speed, style | Installed Apple voices | Built |
| Kokoro af_nicole | Evaluation only; nothing downloaded | Planned; needs approval ([VOICE.md](VOICE.md)) |

## Personalisation

| Feature | What it really does | Status |
|---|---|---|
| Name asked once | Onboarding saves the name and completion at once; a lost flag is recovered from other saved settings | Tested; iPhone relaunch check pending |
| Change name | You → Personalisation | Built |
| Appearance | Dark by default; light and system available | Built |

## Calls

| Feature | What it really does | Status |
|---|---|---|
| Call LYRA from the iPhone | CallKit outgoing call to LYRA on the paired Mac; TLS 1.2 ECDHE-PSK over the home network | Verified Simulator ↔ Mac; iPhone not yet |
| Conversation in a call | The Mac runs speech recognition, `VoiceConversation`, `DialogueSession`, Guardian and speech; audio streamed both ways | Verified with recorded questions: reply 1.4 s (no model) and 2.0 s (model) after the caller stops |
| Interrupt, mute, hang up | Barge-in by voice or button; CallKit mute (sends silence); either side ends the call | Hang-up verified; interrupt and mute need the iPhone |
| Call back from Recents | `INStartCallIntent` starts a new LYRA call | Built; needs the iPhone |
| Unpaired devices | Refused during the TLS handshake; 5 failures a minute pause the endpoint | Verified |
| LYRA asks you to call | Policy-checked notification with Call LYRA and Stop LYRA calls; LYRA opens by saying why | Built; policy tested; greeting verified; needs the iPhone |
| LYRA rings your iPhone | Needs PushKit | Blocked: paid Apple Developer Program |
| Phone number for LYRA | SIP carrier research and costs in [COMMUNICATION.md](COMMUNICATION.md) | Not built; needs approval |
| FaceTime identity | No supported API to answer or speak into FaceTime | Not possible |
