# Third-party Services

> **Draft for review.** Written to describe how LYRA actually works. It has not been reviewed by a lawyer and is not a statement of legal compliance.

_Last updated: 13 December 2026 · Maintainer: Yash Gandhi_

| Service | Used for | What it receives | When |
|---|---|---|---|
| Apple (on-device Foundation Models, Speech, EventKit, PassKit) | AI, speech, calendar, reminders, Wallet | Processed on device by Apple's frameworks | When you use those features |
| Open-Meteo (open-meteo.com) | Weather | Latitude and longitude rounded to 0.1° (about 11 km), nothing else | Only if you turn on Weather |
| SIP telephone carrier (not chosen yet) | LYRA's phone number | Call audio and signalling for calls to and from your number; your account with them | Only if you set up the telephone line |

LYRA includes no advertising, analytics or crash-reporting SDKs. Calls between your iPhone and Mac on the same Wi-Fi go directly between your devices.
