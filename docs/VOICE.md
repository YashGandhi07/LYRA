# Voice

How LYRA listens and speaks today, and the evaluation of a neural voice (Kokoro, voice `af_nicole`) that has **not**
been downloaded or integrated. Downloading third-party model files needs the maintainer's approval of the licence,
dependencies, download size and compatibility first.

## Today: Apple's speech stack

| Part | Implementation | Runs where |
|---|---|---|
| Speech recognition | `SpeechAnalyzer` / `SpeechTranscriber` (`OnDeviceListener`) | On device |
| End of speech | `SilenceEndpointer`: 1.2 s of quiet after speech | On device, plain code |
| Speech output | `AVSpeechSynthesizer` (`SystemSpeaker`), the best installed English voice | On device |
| Phrasing | Sentences split with Apple's tokenizer; a short pause after each (`SpeakingStyle`) | On device |

By default LYRA picks a female English voice (the requested default), choosing the highest installed quality:
Premium, then Enhanced, then standard. Settings → You lists the three best installed voices with previews, and all others are one tap away.
Premium and Enhanced voices are free, but iOS only downloads them from *Settings → Accessibility → Spoken Content →
Voices*; an app can't trigger that.

**Audio session and feedback.** LYRA never listens while it speaks. Barge-in (tapping while LYRA speaks) stops
speech first, then opens the microphone, so the synthesized voice isn't transcribed back as the user's words. The
microphone and audio engine are released at the end of every turn and when the voice screen closes.

## Neural voice candidate: Kokoro-82M, voice af_nicole

Kokoro is an open-weight text-to-speech model with 82 million parameters. `af_nicole` is one of its American English
female voices. It is the preferred candidate for the warm, relaxed and conversational sound the maintainer asked
for. The findings below come from public sources. **None of them has been measured on the iPhone**, because
nothing has been downloaded.

| Question | What the sources say | Status |
|---|---|---|
| Licence of the weights | Apache 2.0 (model card) | Permits use in an app with attribution |
| Training data | The card says permissive or non-copyrighted audio only (public domain, Apache/MIT-licensed, some CC BY sources such as SIWIS), plus contributed synthetic data whose own licensing isn't documented | **Open question**: per-voice provenance of af_nicole isn't documented separately |
| Phonemizer (text to phonemes) | The reference pipeline uses `misaki`, which falls back to `espeak-ng` | **Risk**: espeak-ng is GPL-3.0. Shipping it in an app would bring GPL obligations; an iOS build would need a phonemizer without espeak-ng, or Apple's own pronunciation tools |
| iPhone compatibility | Community Core ML conversions exist (Apache 2.0, inherited), some aimed at the Neural Engine | Unverified; each conversion needs checking |
| Offline use | Yes, once the files are on the device | By design |
| Size | About 330 MB at full precision; community int8 conversions are much smaller; each voice pack is about 0.5 MB | To be measured |
| Memory, latency, battery, heat | Not published for iPhone 18 Pro | To be measured with Instruments, in short sessions only |
| Voice cloning | Not needed: af_nicole is a stock voice, not a copy of a real person's voice | No cloning planned |
| Cost | Free; no account, no cloud processing | — |

### Consolidated approval request (nothing downloaded yet)

| Item | What would be approved | Licence | Size (published, unmeasured) |
|---|---|---|---|
| Kokoro-82M weights | One community Core ML conversion, chosen after its file list and licence are checked. **None has been selected yet** | Apache 2.0 (inherited from hexgrad/Kokoro-82M) | Published conversions range from about 80 MB (int8) through about 170 MB to about 724 MB (full precision); about 1 GB peak memory reported for the largest |
| Voice pack `af_nicole` | One voice embedding file | Apache 2.0 (same repository) | About 0.5 MB |
| Phonemizer | **Not espeak-ng** (GPL-3.0). Candidates: a dictionary-based English G2P with a permissive licence, or the `misaki` English dictionary without its espeak-ng fallback | Must be MIT/Apache/BSD; checked before approval | To be measured |
| Platform | Some conversions need iOS 17 or 18 and macOS 15; the iPhone 18 Pro and the Mac both qualify | — | — |

Open points the approval depends on:
- The community conversions found so far publish the full voice list only in some cases; `af_nicole` must be
  confirmed as present in the chosen one.
- Streaming: Kokoro generates a sentence at a time, not word by word. LYRA already speaks sentence by sentence, so
  first-word latency is the time to render the first sentence. This is to be measured, not assumed.
- Telephone use: output would be resampled to 16 kHz for calls and to 8 kHz μ-law for the planned phone line, as
  Apple's voice already is. Interrupting stops playback immediately, as today.
- Battery and heat: measured only in short sessions; the neural voice turns off in Low Power Mode or when warm.
- Fallback: Apple's best installed voice stays the default until the measurements are approved.

Nothing in the repository depends on Kokoro. No model file will be committed to GitHub.

### What approval would cover

The maintainer would need to approve one specific conversion: its repository, exact file list, total download size
and licence. The evaluation would then go like this:

1. Download that conversion to the Mac only, into a separate folder outside the repository.
2. Generate a few sample sentences on the Mac and play them for the maintainer, who decides whether the voice is right.
3. If it is: build a test version with the model bundled, outside the main branch. Measure on the iPhone in short
   sessions (first-word latency, memory peak, energy impact, thermal state) and report the measurements as taken.
4. Keep Apple's best installed voice as the default and the fallback. The neural voice would be off in Low Power
   Mode, when the device is warm, and whenever it fails.

### Alternatives if af_nicole isn't suitable

- **Another Kokoro voice** (for example `af_heart` or `af_bella`): same model, same licence questions.
- **Apple Premium voices** (such as Ava or Zoe): already supported, free, no third-party files. They are the
  safest option, and the quality is good once downloaded in iOS Settings.
- **Apple Personal Voice:** iOS only offers it for the user's own voice, with explicit permission, so it isn't a
  substitute for a stock female voice.

Sources: the Kokoro-82M model card on Hugging Face (hexgrad/Kokoro-82M) and the model cards of the community Core ML
conversions. Checked on 2026-12-13.
