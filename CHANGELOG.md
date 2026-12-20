# Changelog

Versions follow semantic versioning. Until 1.0.0, minor versions can change behaviour.
There is no tagged release yet: the first release will be made after the app has been verified on a physical iPhone.

## [Unreleased]: 0.1.0 (prototype, Mac-verified)

### Device launch reliability (16 Dec 2026)
- System Health shows when a free-account build stops opening; a reminder fires 24 h before (only if
  notifications are already allowed). The install script prints the expiry. A–Z walkthrough gains a Health and
  accuracy chapter. 365 tests.

### Health questions, round 3 (16 Dec 2026)
- A 193-case final held-out set (typos, speech fillers, ambiguous and unsafe requests) committed before any change
  and run once at the end: 190/193 (98.4 %), 0 non-health questions answered from personal data.
- Recogniser: spelling tolerance limited to a fixed vocabulary with protected words, fillers ignored, "yesterday"
  answered from yesterday's data, how-to/definition/booking/injection phrasing never answered from data.
- Reference cases for productivity (score, task tally, midnight overlap) and weather refresh rules;
  ACCURACY.md extended to every area. 363 tests.

### Accuracy standard (16 Dec 2026)
- docs/ACCURACY.md: hand-worked nutrition reference cases (all pass), held-out health-question evaluation
  (v1 first run 31/40 with 2 wrong captures; after fixes, fresh v2 first run 34/40 with 0 wrong captures), and an
  explicit list of what is not measured yet.
- Energy ranges for estimates, raw/cooked/dry/as-sold food state, a cooking-fat question for dishes usually cooked
  in it, and a warning before saving the same meal twice within 30 minutes. General food questions ("calories in an
  apple") and advice questions are no longer answered from the user's own data. 356 tests.

### Health in the assistant, briefing, Insights and automations (16 Dec 2026)
- Health questions (calories, nutrients, steps, sleep, workouts, weekly trends) answered from local data, typed or
  spoken, without the model; "log my lunch" opens logging with the foods filled in.
- Opt-in health line in the Daily Briefing; Health & Nutrition card in Insights; Meal Logging, Hydration and
  Activity Summary reminders (off by default, no numbers on the lock screen).
- Meal photo suggestions with Apple's on-device classifier (150 food labels checked against Vision's taxonomy).
- USDA FoodData Central, Canadian Nutrient File and Open Food Facts: licences checked (docs/NUTRITION_SOURCES.md),
  requests and parsers built and tested offline, every request refused until approved. 346 tests.

### Health & Nutrition (16 Dec 2026)
- LYRAKit: nutrients with unknown kept distinct from zero, mass/volume/portion conversions, food and meal validation
  (including a 4/4/9 energy check that catches kJ typed as kcal), optional user goals, a versioned 400-day archive,
  per-day history in local calendar days (DST-safe), averages per logged day.
- Meal text reader ("two rotis, dal and rice" → foods and the amounts to ask for) and a Nutrition Facts reader for
  Canadian bilingual and US labels; neither uses the model.
- Apple Health rules: LYRA's own samples dropped when reading other apps' logs, iPhone/Watch sleep overlap merged,
  health never spoken on calls without a separate permission.
- App: Health & Nutrition screen (You and Home), meal logging with label and barcode scanning (VisionKit, on device),
  Apple Health reads and opt-in meal writes, nutrition export and deletion, a Health and Nutrition data policy draft.
- 28 new tests, 331 in total. Simulator-checked; not yet on the iPhone.

### Release safety and Nicole preparation (13 Dec 2026)
- CI builds Release and fails if any debug-only launch argument or screenshot hook is in the binary (0 of 11 found).
- Nicole groundwork without the model: text chunking to the model's limits, the Apple-voice fallback policy for
  conversations, briefings and phone calls, and a 24 → 16 kHz resampler. 303 tests.

### Membership redesign from the approved references (13 Dec 2026)
- Card redrawn as a two-tone cardholder: black leather with stitching and a seam over a woven tan jacquard with
  LYRA's own star-and-L motif, embossed metal wordmark.
- Membership screen modelled on the reference app: card stack with page dots, raised panel, Lock / Details / Calls /
  Code actions, a real 7-day focus summary, a daily call-limit sheet, a hold-to-reveal membership-number sheet, and
  a persistent locked state (instant lock, Face ID unlock).
- Fixed: the "Locked" label was mirrored on the back of the card.

### Account, membership and Wallet (13 Dec 2026)
- Founder Edition membership card: original LYRA artwork (leather grain, star-and-L jacquard monogram, stitching,
  champagne and bronze metal), 3D tilt with lighting, flip, haptics, entrance animation; static at rest; Reduce Motion
  and Low Power Mode respected; VoiceOver description and Flip action.
- Membership record: random identifier with check symbol, real creation date, one per device, atomic protected file,
  damaged or newer files kept aside.
- Account hub: profile, LYRA lock (Face ID, off by default), Face ID-protected export (secrets filtered) and deletion.
- Apple Wallet: poster generic + generic pass contents, artwork, manifest, signing script for the Mac (certificate never
  in the app or repo), Apple's Add to Apple Wallet button with signature and serial checks.
- Privacy & Legal centre (nine drafts) and Help & Support centre (eleven articles), also linked from onboarding.
- Privacy manifest added; Face ID usage description added.
- 298 tests in 51 suites; Wallet signing script test in CI.

### Reliability (13 Dec 2026)
- **System Health** in Settings: model, voice, telephone line, Mac pairing, permissions, weather, scheduled alerts,
  activity history, saved settings, and the last 20 recoverable problems (fixed sentences, no personal information).
  Read when the screen opens; nothing runs in the background.
- Damaged saved settings are no longer silently replaced: the bytes are kept under a backup key, defaults are used,
  and System Health says so. Damaged activity history is kept in a timestamped file so a second failure can't
  overwrite the first.
- Telephone line: pauses cleanly before the Mac sleeps and reconnects on wake or when the network returns; Wi-Fi loss
  or change closes the connection so it reconnects on the new path; events from an old connection are ignored;
  a call with no carrier audio for 30 seconds is ended instead of left stuck; turning the line off and on again now
  restarts the proactive triggers (they stayed off before).
- The telephone line's on/off choice survives restarts and crashes; at launch LYRA reconnects only if you left it
  on. Policy stops (wrong password, no forward secrecy) save "off", so a restart never retries a broken setup.
- A damaged passphrase record fails closed: calls don't use personal information until it is set again.
- CI: the production-cost PBKDF2 test runs in the second process, away from timing tests (root cause of the 457403b
  failure). 288 tests in 49 suites.
### Changed (v3 design and general-purpose assistant)
- Graphite and midnight-navy design with lavender, teal and silver accents; dark by default, light available.
- New identity: an iridescent glass orb is the app icon, launch colour, in-app mark and animated voice orb
  (`scripts/make-artwork.swift` renders the icon, orb, planet and landscapes).
- Five tabs: Home, Assistant, Automations, Insights, You. Career (Sentinel) is now one module, opened from Home.
- Home: planet sky, greeting, Calendar, Reminders, Messages and Updates tiles, Career, Daily Briefing, Today's Plan.
- Assistant: orb, smart suggestions, live schedule and task cards under replies, follow-up suggestions.
- Daily Briefing: landscape header, schedule, priorities, reminders; weather and commute show "Not connected".
- Automations: Smart Reminders, Follow-ups, Plan Tomorrow and custom routines; Travel Updates marked as planned.
### Added
- Telephone line (built, not connected to a carrier): SIP over TLS from the Mac, SRTP audio (RFC 3711, SDES),
  digest login, calls both ways, caller ID treated as a claim, spoken passphrase (PBKDF2), lockout across calls,
  voicemail without messages, callbacks, spoken opt-out, approved-number-only dialing with emergency codes blocked.
  Mac Settings for the carrier account (Keychain), passphrase, line on/off, diagnostics and "Call my phone now".
  Proactive triggers (appointments, urgent reminders, a daily call) and iPhone → Mac relay of job news, all off by
  default. Forward secrecy required for carrier TLS by default. Tested against a simulated carrier.
- Calls: call LYRA from the iPhone through CallKit to LYRA on your Mac, encrypted (TLS pre-shared key from a
  one-time pairing code) over the home network; two-way conversation, interrupt, mute, call back from Recents.
  LYRA calling you is designed and tested as policy, blocked on PushKit. See [docs/COMMUNICATION.md](docs/COMMUNICATION.md).
- Real actions: web searches open in Safari after confirmation; reminders can be added and completed (EventKit).
- Optional weather from Open-Meteo (off by default, approximate position, cached, attributed), with weather-driven
  clouds in the Briefing.
- Insights with real tracking: focus and study sessions are saved as measured time, entries can be recorded by
  hand, Reminders and Calendar are read with permission. Charts, comparisons, goal and empty states.
  Formulas in [docs/PRODUCTIVITY.md](docs/PRODUCTIVITY.md).
### Fixed
- "Remind me to…" no longer reaches the model (which recited the sample schedule without its label); model replies
  listing schedule times are replaced. Found in a telephone-quality call test.
- The name is asked once during onboarding and stored with the completed flag; a lost flag is recovered from other
  preferences instead of showing the welcome screen again.

### Changed (v2 design)
- New visual design: cream, pink, lavender and plum surfaces, a Home sky that follows the time of day (sunrise,
  daylight, sunset, night), frosted cards, the flowing LYRA wave mark and a plum voice orb. Light and dark modes.
- Four tabs as in the design: Home, Chat, Automations, Insights (Sentinel). Briefing and Settings open from Home;
  Siri's briefing intent routes there.
- New app icon (the wave on plum), drawn by `scripts/make-app-icon.swift`; launch and accent colours updated.
- The answered-alarm screen uses the night style. It keeps "LYRA alarm" wording rather than the design's "Incoming
  LYRA Call", because `CallPresentation` forbids phone-call language.
### Added (v2 design)
- Automations tab: morning briefing, job alerts, interview practice, study and focus reminders, and the wake-up alarm.
  Reminders are local notifications; job alerts respect their toggle (`Routines`, tested).
- Speaking style setting (conversational, relaxed, clear): replies are spoken sentence by sentence with short pauses.
### Docs
- README rewritten; architecture, testing strategy and an iPhone install guide in `docs/`; real Simulator screenshots.
  `ARCHITECTURE.md`, `TEACHING.md` and `PROTOTYPE_NOTES.md` (now `DEVELOPMENT_LOG.md`) moved into `docs/`.
### Fixed (found on a physical iPhone and in CI)
- The app crashed when iOS answered the speech-permission prompt: the callback arrives on a background queue but
  inherited the main actor. It now runs in a nonisolated helper.
- A request cancelled before its model call had started left the one-at-a-time gate busy for good, so every later
  request was refused as busy. The timeout race now always starts the operation (already cancelled, without calling
  the model) so the gate is released; a related lost-cancellation race in the same code is closed too. A new test
  reproduced the bug in 400 of 400 runs before the fix.
### Added
- `scripts/install-iphone.sh`: signed build with a free Personal Team, signature check, install and launch.
### Changed (approved design)
- Every screen restyled to the owner's approved design: slate background, raised cards, periwinkle-violet accent,
  the four-point sparkle and letter-spaced wordmark, a glass voice orb with a light ribbon, pill filters, a grouped
  Settings list with a page per section, and a new sparkle app icon.
- Chat answers “Do I have any new job updates?” from Sentinel's in-memory list (no model call, read-only).
- Sentinel rows open a detail page that explains how the label was chosen; opened items lose their “New” badge.

### Added (app experience)
- Five-tab SwiftUI app (Home, Chat, Sentinel, Briefing, Settings), onboarding, a full-screen voice conversation
  with an orb that follows the real microphone level, an app icon, launch screen and accent colour.
- “Hey Siri, connect me to LYRA” (`StartLYRAConversationIntent`), briefing and updates intents; the Control Center
  control now opens the voice screen.
- End-of-speech detection (`SilenceEndpointer`) and hands-free follow-ups; voice picker with previews; speaking speed.
- Ringing for urgent career news (opt-in, rules-only, quiet hours, 30-minute gap: `JobAlertRinger`).
- Sentinel sentence vectors shipped with the app and validated against the device's embedding revision.

### Added
- **Core:** on-device request understanding with Foundation Models guided generation; deterministic plan builder;
  Swift port of the original Shortcuts validator (25/25 fixtures).
- **Guardian:** deterministic screen (injection in 6 languages, language gate, multiple instructions, forbidden
  actions, ambiguity), positive intent authorization, grounding, mandatory confirmation, clarification, and an
  authorization-only execution layer (simulated).
- **Runtime:** thermal and Low Power Mode policy, mid-call thermal cancellation, one-at-a-time gate, timeouts,
  20 calls/minute budget, temporary memory.
- **Dialogue:** conversation with follow-ups, reply guard, female voice selection, speech output, push-to-talk
  speech recognition, turn-taking with barge-in.
- **Personal intelligence:** briefings, prioritization, free-time planning, multi-step plans, briefing schedules.
- **Sentinel:** job-message rules plus guided on-device label, urgency, duplicate filter, alert policy, Shortcuts
  automation intent.
- **LYRA Call:** alarm-based briefing flow with AlarmKit adapter, answer/follow-up/hang-up, honest wording.
- **Apple integration:** App Intents and App Shortcuts, Control Center control extension.
- CI on GitHub Actions; repository privacy audit.

### Sentinel v2/v3
- 11 categories (adds reschedule, technical assessment, referral, job-board alert, suspicious) and an internship/co-op flag.
- Scam check first; rules + Naive Bayes word model + NLEmbedding neighbours vote; only rule labels can ring.
- Development / validation / two hash-locked held-out splits; leakage guards; per-class metrics and confusion matrices.
- Held-out: 53/60 (v2), 44/52 (v3, new set); 0 false urgent alerts. Previously 2/8.
- Sentinel CPU work runs off Swift's cooperative pool; patterns are precompiled.

### Fixed
- Voice: a barge-in pressed before speech had started let the whole reply play and delayed the new turn.
- Sentinel: the shared models were built on the caller's cooperative thread (default-argument evaluation).
- CI: test failures were reported as success (missing pipefail); timing tests now wait for events.

### Known issues
- Not yet tested on a physical iPhone.
- Sentinel is evaluated on synthetic data written by one author.
