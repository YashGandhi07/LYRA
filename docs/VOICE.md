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

### Downloaded and first measured (16 Dec 2026, approved)

The pinned revision `4ef656f55554ceb242ed11febbdbbffd60dd5938` (licence field: apache-2.0) was downloaded to
`~/Library/Application Support/LYRA-Models/` on the Mac, outside the repository: 23 files, 91.7 MB, the other 53
voices skipped. Every file matched its published size, and every large file its SHA-256.

A test program on the Mac (M5, Core ML, all compute units) ran dictionary pronunciation → token IDs → `kokoro_5s`:

| Measurement | Result |
|---|---|
| Model load | 5.9 s |
| First synthesis after load (Core ML preparing the model) | 8.6 s |
| Later syntheses | 0.17 s for any piece (fixed-size model), real-time factor 0.035–0.095 |
| Lengths: 13 / 26 / 35 phonemes | 1.8 / 2.9 / 3.5 s of audio |
| 76 phonemes in one call | **cut off at the 5 s cap**: the 128-phoneme limit alone is not enough |
| Dictionary coverage of a briefing sentence | 14/14 words; unknown words would need the G2P models (not yet wired) |

Consequences, now in code (`KokoroLimits`, 2 tests): at most 40 phonemes per call, and any full-length result is
treated as possibly truncated, split at a word boundary and rendered again. The slow first call means the voice
must be loaded and warmed before it is needed, never on the first word of a reply. Not yet measured: the iPhone
(speed, memory, energy, heat), and whether Nicole sounds right to you.

### Nicole in the app (16 Dec 2026)

Owner's direction: keep Nicole preferred, no unreliable G2P, verified dictionaries and custom names, Apple's voice for
a whole reply when any word isn't covered, never a mix. Built:

- `Pronouncer` (LYRAKit): text → spoken words (`SpokenText`: numbers, times, ordinals, %, °, kcal) → phonemes from
  custom names, us_gold, us_silver, regular endings on a dictionary word, or letters for acronyms. Any uncovered word
  → `.apple` for the whole reply. 3 tests with hand-written cases.
- Ending rules measured against dictionary entries they never saw (each word removed before deriving it): rules
  tuned on words a–l only; the m–z half was run once: **19,998 / 23,781 (84.1 %) same sounds, 80.8 % exact with
  stress** (dev half 83.6 %). Remaining differences are mostly reduced vowels (ə / ᵻ / ᵊ). Used only for words the
  90,000-entry dictionaries lack; "-edly" words are not guessed.
- `NicoleEngine` / `NicoleSpeaker` (app): Core ML on device, every piece rendered before playback (so a failure can
  still hand the whole reply to Apple's voice), full-length pieces split and re-rendered, speed measured at
  preparation and fed to `NeuralVoicePolicy` (calls need real-time factor ≤ 0.5). Used by conversations, the Daily
  Briefing, LYRA calls and the phone line (`NetworkSpeechOutput`, 24 → 16 kHz).
- Voice settings: Nicole switch, one-tap preview that reports which voice played and why, Names ("sounds like" in
  ordinary words, so every sound is from the dictionary). System Health shows her state.
- Model files: `scripts/install-nicole.sh` copies the verified download into `LYRA/Nicole.bundle` (git-ignored,
  weights checked against the published SHA-256). Builds without it, including CI, use Apple's voice.
- Playback now streams: the whole reply is planned first (so any unknown word still means Apple's voice for all of
  it), the first piece is rendered and played, and the rest render while she speaks. A failing piece is retried
  once; a second failure stops Nicole there (recorded), never a switch of voice mid-reply. Stop reports
  "interrupted" before the player is stopped. iPhone (16 Dec, Debug): **first audio 0.35 s** (was 0.97 s with
  render-all), an 11.60 s reply played in 11.61 s (no gaps between pieces), stop after 1 s returned "interrupted".
  Sustained 3-minute speech test (CPU, memory, thermal): not completed; Power Profiler trace came back malformed,
  then Instruments lost the device and the phone auto-locked. `-debugNicoleMinutes N` (Debug only) runs it.
- iPhone 18 Pro (16 Dec 2026, Debug build): with `computeUnits = .all` the GPU compiler **aborted the app**
  ("axes in perm tensor must be unique", a failed assertion), and the launch warm-up would have crashed every
  launch. Fixed before use: CPU + Neural Engine only. Then: preparation 6.1 s, real-time factor 0.129 (calls need
  ≤ 0.5), 11.6 s of speech rendered in 0.97 s, spoke with Nicole; 67 MB footprint with Nicole loaded (50 MB
  without), idle 0.01 s CPU in 20 s, thermal Nominal. Not yet measured: energy over a long conversation, heat during
  sustained use, a phone call with Nicole (needs a carrier).

#### Better G2P evaluated (16 Dec 2026, one approved download): did not pass, not used

- Candidate: g2p_en (Kyubyong/g2p, Apache 2.0, commit c6439c2), a GRU encoder–decoder trained on CMUdict.
  One file, `checkpoint20.npz`, 3,342,298 bytes, matched GitHub's blob hash; unpacked to plain float32 arrays.
- Re-implemented in Swift on the CPU (`G2PEnglish`, Accelerate; no Core ML, so no GPU path). The port matched an
  independent pure-Python transcription of the reference code on 15 words exactly. 3 unit tests with hand-worked
  GRU values, .npy parsing and notation mapping.
- Pass mark fixed **before** measuring: phoneme error rate ≤ 10 % on held-out dictionary words.
- Result on 1,000 evenly spaced us_gold words (a–l, development): 18.5 % after one general notation rule (American
  flap t). Sealed m–z half, run once: **17.7 % phoneme error rate, 44.6 % of words sounding the same, 36.8 % exact**.
  These words probably overlap its training data, so real-world unknown words would do worse.
- Decision: **fails, not used.** Nicole keeps dictionary + endings + names + whole-reply fallback. Examples of its
  errors: "nicole" → nˈɪkəl, "srinivasan" → sɹˌɪnivˈæsəpən. It is far better than the bundled Kokoro G2P (44 %), and
  0.17 ms per word, so it could later *suggest* a pronunciation for a custom name that you confirm by listening.

### G2P check (16 Dec 2026): not reliable enough to ship

The bundled G2P models (used for words not in the dictionaries) were run on the Mac with the same decoding as the
reference implementation the model card points to (soniqo/speech-swift, Apache 2.0): greedy, BOS/EOS 1/2, additive
causal mask. On 300 evenly spaced words from `us_gold.json`, which the G2P has probably seen in training (so this is
a best case): **1/300 exact, 44 % phoneme error rate**. Examples: "hello" → hˈOlᵊlO (dictionary: həlˈO), "lyra" →
lˈɑɹəɹə. Position offsets and mask variants were tried; none was usable (best 34.5 % on 60 words, still wrong).

So Nicole can't use G2P as it is. Options, for the owner: (a) dictionary + suffix rules + spelled-out acronyms, and
Apple's voice for any reply that still has an unknown word (no mixed voices within a reply), recommended; (b) use the
G2P anyway and accept odd pronunciations of names and rare words; (c) evaluate another G2P before integrating.

### Selected model and approval request

**Repository:** [aufklarer/Kokoro-82M-CoreML-INT8](https://huggingface.co/aufklarer/Kokoro-82M-CoreML-INT8) at
revision `4ef656f555` (updated 23 October 2026). It was chosen because it is the smallest end-to-end Core ML
export found, it includes `af_nicole`, and its grapheme-to-phoneme step is its own Core ML model plus dictionaries,
so **no espeak-ng (GPL) is needed**. Facts below come from the repository's file listing and model card, read on
13 December 2026 without downloading any model file.

| File | Size | Purpose |
|---|---|---|
| `kokoro_5s.mlmodelc` | 84.0 MB (weights 81.8 MB + model 2.3 MB) | Whole synthesis pipeline in one Core ML call: text encoder, durations, alignment, prosody, decoder |
| `G2PEncoder.mlmodelc`, `G2PDecoder.mlmodelc` | 1.5 MB | Pronunciation for words missing from the dictionaries |
| `us_gold.json`, `us_silver.json` | 6.1 MB | American English pronunciation dictionaries |
| `voices/af_nicole.json` | about 10 KB (54 voices total 0.5 MB) | Nicole's style vectors; only this voice would be bundled |
| `vocab_index.json`, `g2p_vocab.json`, `config.json`, `pipeline_config.json` | under 20 KB | Phoneme and character tables, settings |
| **Total download** | **92.0 MB** (the whole repository; LYRA would bundle about 92 MB minus the 53 unused voices) | |

| Question | Answer |
|---|---|
| Model licence | Apache 2.0 (base model hexgrad/Kokoro-82M; conversion, dictionaries and G2P models stated as Apache 2.0 on the card) |
| Voice licence and provenance | Apache 2.0, part of hexgrad/Kokoro-82M. A stock synthetic voice, not a clone of a named person. hexgrad documents the training data in general terms (permissive and public-domain audio plus synthetic data) but not per voice: **this remains an open point you should accept knowingly** |
| Phonemizer | Dictionary lookup, then the bundled Core ML G2P for unknown words. No espeak-ng, no GPL code. LYRA would implement the text pipeline in Swift itself (no third-party Swift package) |
| Dependencies | None beyond Apple's Core ML. No Python, no ONNX runtime |
| Requirements | iOS 18+ and macOS 15+ (card). LYRA already targets newer systems; the iPhone 18 Pro and the Mac qualify |
| Limits | At most 128 phonemes and 5 seconds of audio per call, 24 kHz output, so LYRA renders sentence by sentence and splits long sentences at commas |
| Memory | Weights are 84 MB. Peak memory during synthesis isn't published for this build; **to be measured** (budget: under 400 MB, else it isn't used) |
| Quality | The card reports a log-spectral distance of 0.42 against the full-precision export (close to inaudible) on one utterance, with the `af_heart` voice; Nicole itself is to be judged by listening |
| Telephone audio | 24 kHz output is resampled to 16 kHz for LYRA calls and to 8 kHz μ-law for the phone line, the same path Apple's voice already uses |
| Interruptions | Playback stops at once as today; a sentence already rendering is discarded |
| Fallback | Apple's voice stays the default until measurements are approved, and takes over in Low Power Mode, when the device is warm, or on any Nicole error |

**Integration plan (after approval):**
1. Download that exact revision to the Mac, outside the repository, and check file sizes against this table.
2. Write `NeuralVoice` in the app: text → sentences → dictionary/G2P phonemes → token IDs → Core ML → 24 kHz audio,
   behind the existing `SpeechOutput` protocol so conversations, briefings, LYRA calls and phone calls all use it.
3. Unit-test the text pipeline (tokenization, splitting, limits) in LYRAKit without the model. **Done (13 Dec 2026):**
   `SpeechChunker` (sentence → clause → word splitting to the 128-phoneme limit, never inside a word, nothing lost),
   `NeuralVoicePolicy` (Apple's voice when not installed, hot, in Low Power Mode, under 300 MB free, after two failures in
   10 minutes, or too slow: real-time factor above 1.0 for talk, above 0.5 or unmeasured for phone calls), and
   `Resample24to16` (Nicole's 24 kHz to LYRA's 16 kHz with a 7 kHz low-pass, aliasing at least 40 dB down). 5 tests.
4. Play samples on the Mac for your approval of the voice.
5. Measure on the iPhone in short sessions: time to first audio, real-time factor, peak memory, energy, thermal state.
6. Bundle only `af_nicole` and the required files (the model isn't committed to GitHub; it's fetched by a build
   script from the pinned revision, or added to the app by hand).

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
