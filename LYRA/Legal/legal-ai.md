# AI Disclosure

> **Draft for review.** Written to describe how LYRA actually works. It has not been reviewed by a lawyer and is not a statement of legal compliance.

_Last updated: 13 December 2026 · Maintainer: Yash Gandhi_

- LYRA is an AI assistant. When it speaks or writes, you are talking to software, not a person.
- On a phone call, LYRA says it is LYRA, your assistant, at the start of the call.
- The language model is Apple's on-device Foundation Model. Your requests are processed on your device.
- AI can be wrong. LYRA's schedule, reminder and productivity numbers come from your data, computed by code, not invented by the model; general answers can still be mistaken.
- LYRA never acts on its own. Anything that changes your data (adding or completing a reminder, opening a link) needs your yes, and security rules are checked by code before the model's suggestion is used.
- The model cannot place telephone calls. Calls start only from your own settings and triggers, checked by fixed rules.
- Your conversations are not used to train any model.
