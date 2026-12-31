# Competitors

Who else turns speech into text, what they have that Cadence does not, and who is
ahead. Researched on 2026-12-30.

This adds the product-by-product view to [BENCHMARKS.md](BENCHMARKS.md), which explains
the public benchmarks. [GOALS.md](../GOALS.md) defines success,
[PRINCIPLES.md](../PRINCIPLES.md) settles tradeoffs and [PLAN.md](../PLAN.md) holds the
decisions. Nothing here changes any of them.

## The short version

- **57 products** are listed. No app was installed or run.
- **The score to beat has moved.** PLAN.md and BENCHMARKS.md name Wispr Flow at 83.5%.
  On Voice Arena today the best figure on the private clips is Function at 87.64%, and
  Wispr Flow is at 82.54%.
- **Most of Cadence's gap looks like wrong words, not formatting.** In a trial run on a
  copy of the engine's rules, a perfect formatter would take exact matches from 4.6% to
  about 18.5%.
- **One cheap fix stands out:** the engine starts a new line at most sentence ends.
- **Speed and memory look competitive, but no comparison is like for like.**

## How to read this

- Facts about a product come from the page linked from its name, or from the source
  named in the cell. Some links are third-party articles.
- **"not published"** means the page we read did not say. It does not mean "no".
- **Vendor claim** means the maker of an app measured it or said it.
  **Third-party** means someone who does not sell the app in question measured it.
  A rival's test of other apps is marked as a vendor's test.
- Prices change often. Check before quoting one.
- Some entries are not head-to-head rivals on a Mac (Linux, Windows, phone or browser
  only). They are here because their features set expectations.
- Left out: Cursor and Perplexity (reported not to dictate into other apps), and
  TalkTastic (its page showed only a title).

## The products

### Paid or cloud-first apps

| # | Product | Platforms | Price | Where speech is processed | Engine or model | Notable |
|---:|---|---|---|---|---|---|
| 1 | [Wispr Flow](https://wisprflow.ai/features) | Mac, Windows, Linux, iOS, Android | Free with weekly cap; Pro $15/month, or $12 billed yearly | Cloud ([9to5Mac](https://9to5mac.com/mac-dictation-apps/)) | Canto-2 (Voice Arena) | Self-correction, context spelling, learns from corrections, snippets, per-app styles, whisper |
| 2 | [Aqua Voice](https://aquavoice.com) | Mac, Windows, iOS, Android | Free 2,000 words; paid prices not published on the page | Cloud (inferred) | Avalon 2 | Screen context, edit mode, voice commands, "send it" |
| 3 | [Willow Voice](https://willowvoice.com) | Mac, Windows, iOS, Android | not published | Offline option; default not published | not published | Self-learning dictionary, shortcuts, whisper mode |
| 4 | [Typeless](https://www.typeless.com/pricing) | Mac, Windows, Linux, iOS, Android | Free with cap; Pro $12/month yearly or $30 monthly | Cloud (appears so) | not published | Per-app tone, translation, ask-anything, whisper mode |
| 5 | [Monologue](https://www.monologue.to) | Mac, iOS, Apple Watch | $15/month or $144/year ([9to5Mac](https://9to5mac.com/mac-dictation-apps/)) | Cloud; local option without smart cleanup | not published | Cleanup, voice and meeting notes, MCP |
| 6 | [Granola Voice Typing](https://docs.granola.ai/help-center/voice-typing/intro) | Mac, Windows, iOS, Android | Included in every plan (beta) | not published | not published | Filler removal, lists, custom vocabulary, per-app styles, mutes other audio |
| 7 | [Fireflies Talk](https://fireflies.ai/talk) | Mac, Windows, iOS, Android | Dictation free and unlimited | not published | not published | Command mode on screen content, Slack mentions |
| 8 | [Earmark](https://www.tryearmark.com/) | Mac, Windows | $25/month ($20 billed yearly); 14-day trial | not published | not published | Writing styles, dictionary, snippets |
| 9 | [Function Keyboard](https://functionvoice.ai/) | iOS and a web API (no Mac app) | Keyboard free; Pro $9.99/month | API is cloud; app not published | function/dictate | Filler removal, rewriting, translation |
| 10 | [Kivi (Sarvam)](https://heykivi.ai/) | Mac, Windows | Free for now | Cloud (third-party listings) | not published | Self-corrections, lists, name memory, voice editing, Indian languages |
| 11 | [Speechify Voice Typing](https://speechify.com/voice-typing-dictation/) | Mac, Windows | Free for now | Both (offline fallback) | not published | Learns from corrections, window context, rewrite |
| 12 | [Soniox App](https://soniox.com/soniox-app) | Mac, Windows, iOS, Android | Free credits; paid prices not published on the page | Cloud (appears so) | not published | Live transcription, translation, meetings |
| 13 | [Voicy](https://usevoicy.com) | Mac, Windows, Linux, iOS, Android, Chrome | $8.49/month, $82/year or $260 once | Both | not published | Self-correction, modes, shortcuts, voice rewrite |
| 14 | [Voice In](https://dictanote.co/voicein/) | Chrome and Edge extension | Free 60 min/day; Plus $59.99/year | Needs internet | not published | Voice commands, AI rewrite |
| 15 | [Speechnotes](https://speechnotes.co) | Web, Chrome, Android | Free; Premium $1.90/month; files $0.10/min | Cloud or browser engine | Google and Microsoft | Punctuation commands, file transcription |
| 16 | [SpeechTexter](https://www.speechtexter.com) | Chrome; Android web | Free with ads | Cloud (likely) | Google speech recognition | Custom voice commands |
| 17 | [ChatGPT dictation](https://9to5mac.com/mac-dictation-apps/) | Mac and others | Plans with the system-wide shortcut: not published | Cloud | not published | Hold-to-dictate into other apps (recent) |
| 18 | [Claude dictation](https://9to5mac.com/mac-dictation-apps/) | Mac (system-wide in beta) | Works on free accounts, within limits | Cloud | not published | 2-minute cap per recording |
| 19 | [Gemini app for Mac](https://findskill.ai/blog/gemini-for-mac-app-guide-2026/) | Mac | Free tier; paid Gemini plans | not published | Gemini | Long-press Fn to dictate (third-party guide) |
| 20 | [Meta AI for Mac](https://www.iclarified.com/101831/meta-launches-meta-ai-mac-app-with-window-sharing-and-dictation) | Mac (Apple silicon) | Free with usage caps | not published | not published | System-wide dictation, window sharing |
| 21 | [Blurt (AssemblyAI)](https://github.com/AssemblyAI/blurt) | Mac; iOS beta | Free app (MIT); AssemblyAI usage billed | Cloud | AssemblyAI | Cleanup, self-correction; publishes its own bench run |

### Paid apps that can run on the device

| # | Product | Platforms | Price | Where speech is processed | Engine or model | Notable |
|---:|---|---|---|---|---|---|
| 22 | [Superwhisper](https://superwhisper.com) | Mac, Windows, Linux, iOS, Android | Free local models; Pro $8.49/month or $249.99 once ([9to5Mac](https://9to5mac.com/mac-dictation-apps/)) | Both | Whisper, Parakeet, Cohere, own S1; S2 on Voice Arena | Modes, screen-aware Super Mode, vocabulary, meetings |
| 23 | [VoiceInk](https://tryvoiceink.com) | Mac; separate iOS app | $25 to $49 once; source free (GPL-3.0) | Both | Parakeet, Whisper, Cohere, Apple Speech | Per-app modes, learns from corrections, live preview, auto-Return |
| 24 | [MacWhisper](https://www.macwhisper.com/) | Mac | Free; Pro €64 once | Both | Whisper, Parakeet and others | Mostly transcription; also system-wide dictation and app prompts |
| 25 | [Spokenly](https://spokenly.app) | Mac, Windows, Linux, iOS, Android | Local free; Local+ $39 once; Pro $144/year | Both (cloud by default) | Scribe, Nova-3, Parakeet, Whisper and others | AI modes, files, meetings, voice control, MCP |
| 26 | [VoiceTypr](https://voicetypr.com) | Mac, Windows | $39 once and up | Local; cloud optional | Parakeet, Nemotron, Whisper, Cohere | Per-app styles, dictionary, spoken punctuation, CLI |
| 27 | [Dictato](https://dicta.to) | Mac (Apple silicon) | €19.99 once | Local | Apple SpeechAnalyzer, Parakeet, Whisper, Qwen3; Gemma cleanup | Paragraphs, number and date formatting, per-app tones, voice commands |
| 28 | [Voibe](https://www.getvoibe.com) | Mac, Windows | $9.90/month, $99/year or $199 once | Local on Apple silicon with formatting off; otherwise cloud | Whisper large | Spoken shortcuts, developer mode, meetings |
| 29 | [BetterDictation](https://betterdictation.com) | Mac (Apple silicon) | $39 once; Pro add-on $2/month | Local; Pro uses OpenAI | whisper-large-v3-turbo | Toggle mode, cleanup in Pro |
| 30 | [Dragon Professional](https://dragon.nuance.com/en-us/dragon-professional) | Windows | not published | not published | not published | Custom voice commands, macros and words |
| 31 | [Enzo](https://tryenzo.ai/benchmark) | Mac | Free tier; paid prices not published on the page | Local dictation; cloud chat | not published | Meetings and memory chat; publishes a benchmark |

### Free and open-source apps

| # | Product | Platforms | Price | Where speech is processed | Engine or model | Notable |
|---:|---|---|---|---|---|---|
| 32 | [Handy](https://handy.computer) | Mac, Windows, Linux | Free | Local | Whisper, Parakeet ([source](https://amical.ai/blog/best-open-source-dictation-apps)) | Small, simple push-to-talk |
| 33 | [FluidVoice](https://github.com/altic-dev/FluidVoice) | Mac; Windows and Linux beta | Free (GPL-3.0) | Local; cloud cleanup optional | Fluid Speech, Parakeet, Whisper, Apple and others; own cleanup model | Live preview, per-app styles, edit and command modes |
| 34 | [MacParakeet](https://macparakeet.com) | Mac (Apple silicon) | Free (GPL-3.0) | Local; AI optional | Parakeet, WhisperKit, Cohere | Files, meetings, custom vocabulary |
| 35 | [Amical](https://amical.ai) | Mac, Windows, iOS, Android | Free local; Premium price not published on the page | Both | Whisper, Parakeet, Amical ASR 1 | Per-app tone, vocabulary, snippets, draft mode |
| 36 | [Whispering](https://github.com/EpicenterHQ/epicenter/tree/main/apps/whispering) | Mac, Windows, Linux | Free; optional cloud sync | Both | Parakeet, Nemotron, Whisper | Chat-model cleanup, dictionary, pauses music |
| 37 | [OpenWhispr](https://openwhispr.com) | Mac, Windows, Linux, iOS, Android | Free local; paid prices not published on the page | Both | Orukeet, Parakeet, Whisper and others | Dictionary learns from corrections, meetings, spoken commands |
| 38 | [Hex](https://anoma.ly/hex/) | Mac, Windows, Linux, iOS, Android | Free (MIT) | Local | Parakeet, Whisper, Apple Speech | Meeting transcripts, scripted rewrites, CLI, MCP |
| 39 | [Elchi / Eshlik](https://github.com/Patientdesk-AI/elchi) | Mac, Windows, Linux | On-device free; Pro ₺200/month | Both (cloud formatting on by default) | Duyu-small; Duyu Pro | Turkish and English, self-corrections, lists |
| 40 | [TypeWhisper](https://github.com/TypeWhisper/typewhisper-mac) | Mac (also iOS, Windows) | Free (GPL-3.0); Premium price not published | Both | WhisperKit, Parakeet, Apple and cloud engines | Per-app workflows, term packs, snippets, live preview |
| 41 | [Tambourine](https://tambourinevoice.com) | Mac, Windows | Free self-hosted | Both | Your choice, such as Whisper and Ollama | Spoken corrections, lists, dictionary |
| 42 | [FreeFlow](https://github.com/zachlatta/freeflow) | Mac | Free (MIT) with your own Groq key | Cloud by default | not published | Reads app context for names, edit mode |
| 43 | [Ghost Pepper](https://github.com/matthartman/ghost-pepper) | Mac (Apple silicon) | Free (MIT) | Local | Whisper small.en, Parakeet, Qwen3; Qwen cleanup | Self-corrections, meetings |
| 44 | [OpenVoiceFlow](https://github.com/shimoverse/openvoiceflow) | Mac | Free (AGPL-3.0) | Local; cloud optional | Parakeet, Whisper | Live preview, snippets, per-app styles |
| 45 | [Presspeech](https://github.com/rcourtman/presspeech) | Mac, Windows | Free (MIT) | Local | Parakeet TDT v3 | Correction rules, spoken formatting |
| 46 | [Google AI Edge Eloquent](https://spokenly.app/blog/google-ai-edge-eloquent-review) | Mac, iOS (Windows reported) | Free | Local | Gemma-based | Offline cleanup and voice editing (third-party reviews) |
| 47 | [nerd-dictation](https://github.com/ideasman42/nerd-dictation) | Linux | Free (GPL-3.0) | Local | Vosk | Scriptable; numbers to digits |
| 48 | [Speech Note](https://github.com/mkiol/dsnote) | Linux, Sailfish OS | Free (MPL-2.0) | Local | Whisper, Vosk, Parakeet and others | Notes, translation, subtitles |
| 49 | [WhisperWriter](https://github.com/savbell/whisper-writer) | Windows, Linux, Mac (setup steps) | Free (GPL-3.0) | Both | faster-whisper or OpenAI | Little activity since 2024 |
| 50 | [Vocalinux](https://github.com/jatinkrmalik/vocalinux) | Linux | Free (AGPL-3.0) | Local; remote optional | whisper.cpp, Parakeet, Vosk and others | Voice commands |
| 51 | [Talon](https://talonvoice.com) | Mac, Windows, Linux | Free; paid Patreon tier | not published | not published | Hands-free control and custom commands |

### Built into an operating system or product

| # | Product | Platforms | Price | Where speech is processed | Engine or model | Notable |
|---:|---|---|---|---|---|---|
| 52 | [Apple Dictation](https://support.apple.com/guide/mac-help/use-dictation-mh40584/mac) | macOS | Free | Device or Apple servers, depending on setup | Apple | Spoken punctuation, "new line", emoji |
| 53 | [Apple Voice Control](https://support.apple.com/guide/mac-help/use-voice-control-commands-mh40719/mac) | macOS | Free | not published | Apple | Edit by voice, spelling and Swift modes, custom vocabulary |
| 54 | [Windows voice typing](https://support.microsoft.com/en-us/windows/use-voice-typing-to-talk-instead-of-type-on-your-pc-fec94565-c4bd-329d-e59a-af033fa5689f) | Windows | Free | Cloud (Azure); cleanup local on Copilot+ PCs | Azure Speech | "Scratch that", punctuation commands, fluid cleanup |
| 55 | [Windows Voice Access](https://www.elevenforum.com/t/enable-or-disable-fluid-dictation-in-voice-access-on-windows-11.39630/) | Windows | Free | Local | Microsoft | PC control by voice, fluid cleanup |
| 56 | [Google Docs voice typing](https://support.google.com/docs/answer/4492226) | Chrome, Edge, Safari | Free | Browser's recognition service | not published | Punctuation, formatting and editing commands |
| 57 | [Gboard voice typing](https://support.google.com/gboard/answer/11197787) | Android (Pixel 6+ for advanced) | Free | Mostly local | Google | Edit by voice, "send", proofreading |

## What rivals have that Cadence lacks

Cadence today has: hold to dictate, double-tap to have phrases typed while speaking,
Esc to cancel, removal of "um" and "uh", capitals and a final full stop, a personal dictionary, snippets, history with
retry, and automatic updates.

**How this is counted.** A rival counts only if the material we read states the feature,
so each count is a floor. "Rivals" is out of 57. The effect on editing is our
judgement: High is 3, Medium 2, Low 1. The score is the count times the effect.

| Rank | Cadence lacks | Rivals | Effect on editing | Score | Examples | Why it matters |
|---:|---|---:|---|---:|---|---|
| 1 | AI or smart cleanup of the text | 36 | High | 108 | Wispr Flow, Aqua Voice, Willow Voice | Grammar, punctuation and restarts |
| 2 | Formatting or tone that follows the app | 21 | Medium | 42 | Wispr Flow, Aqua Voice, Willow Voice | Casing and punctuation for chat, email, code |
| 3 | Reads the screen or app for names | 10 | High | 30 | Wispr Flow, Aqua Voice, Granola Voice Typing | Fixes words no formatter can |
| 4 | Spoken self-corrections ("no, Tuesday", "scratch that") | 9 | High | 27 | Wispr Flow, Aqua Voice, Kivi (Sarvam) | Otherwise the wrong version is deleted by hand |
| 5 | Learns from the person's corrections | 8 | High | 24 | Wispr Flow, Willow Voice, Kivi (Sarvam) | Stops the same fix being made twice |
| 6 | Spoken punctuation and "new line" | 11 | Medium | 22 | Wispr Flow, Voice In, Speechnotes | Layout can be set while speaking |
| 7 | Edit selected text by voice | 19 | Low | 19 | Wispr Flow, Aqua Voice, Willow Voice | Still an edit, only done by voice |
| 8 | Turns speech into lists or paragraphs | 8 | Medium | 16 | Wispr Flow, Granola Voice Typing, Kivi (Sarvam) | Layout |
| 9 | Voice commands | 15 | Low | 15 | Aqua Voice, Voice In, SpeechTexter | Overlaps the row above for text |
| 10 | Live preview while speaking | 13 | Low | 13 | Soniox App, Voice In, Speechnotes | Shows errors sooner |
| 11 | Code and developer terms | 4 | High | 12 | Wispr Flow, Kivi (Sarvam), Voibe | Identifiers, commands, product names |
| 12 | Stated number and date formatting | 2 | High | 6 | Dictato, nerd-dictation | Money, times, dates |
| 13 | Presses Return or sends by voice | 4 | Low | 4 | Aqua Voice, VoiceInk, Windows voice typing | Saves a keypress |
| 14 | Pauses or mutes other audio | 3 | Low | 3 | Granola Voice Typing, VoiceInk, Whispering | Keeps other sound out of the text |
| 15 | Stated whispered speech support | 3 | Low | 3 | Wispr Flow, Willow Voice, Typeless | Accuracy when speaking quietly |

Not ranked, because they cannot change whether text needs editing: languages besides English (38; out of scope); Windows, Linux or web versions (32; out of scope); a choice of model or provider (22; against principle 6); phone apps (22; out of scope); meeting notes (21; not dictation); audio file transcription (14; not dictation); command line, MCP or API access (10; no effect on the text); translation (10; out of scope); sync across devices (3; needs a network).

Numbers and dates rank low because few pages mention them, not because they matter
little. Whisper already writes many numbers as digits.

## Ten things to build next

Goals are numbered as in GOALS.md: 1 instant, 2 no lost words, 3 stays on the Mac,
4 stays light, 5 people use it. "Edits" means the Zero Edit Rate target in PLAN.md's
Cadence 2.0 scoreboard, which serves goal 5. Zero Edit Rate is the share of dictations
that can be sent with no change at all.

The main evidence for the order is a trial on the 151 public Voice Arena clips, in
[pull request #36](https://github.com/koryei/Cadence/pull/36) (open, not merged). It
used a Linux copy of the engine's rules rather than the app, and no tidying rules, so
treat it as a guide, not a result. Of 144 clips that did not match exactly: 118 had
wrong words, 20 differed in paragraph breaks, 2 kept a retracted phrase, 1 missed the
final mark and 3 differed in other ways. A clip with several faults is counted once,
under the first.

| # | Build | Moves | Conflict with PRINCIPLES.md |
|---:|---|---|---|
| 1 | **Stop breaking lines at every sentence.** Join the engine's lines into paragraphs. 16 of the 20 paragraph failures had too many breaks. The real engine does this too: its `text_out` writes one line per segment, and Cadence's tidying keeps line breaks (read in the source, not run on a Mac) | Edits | None. Formatting is allowed by principle 3 |
| 2 | **Measure the judged score on the real app.** Run PR #36's clips through the app on a Mac and use the five-judge protocol, or submit to Voice Arena. Without it, the gains from items 3 to 10 are guesses | Edits | The judges are cloud models. Acceptable for a test on public clips, never inside the app (principle 2) |
| 3 | **Use words already on screen** to settle names and terms (window title, file path, nearby text) | Edits; goal 5 | Principle 4: must stay within PLAN's 2 ms. Principle 3: a wrong swap changes what was said, so swap only on a close sound match |
| 4 | **Built-in list of developer, AI and internet names** | Edits; goal 5 | Principle 3: needs context guards so ordinary words stay |
| 5 | **Numbers, money, times, dates and addresses** written as people type them | Edits | Principle 3: rules must leave doubtful cases alone |
| 6 | **Spoken self-corrections and "scratch that"**, keeping the untouched text in History | Edits; goal 5 | Principle 1: removing speech is the risk, so the original must be saved. Principle 3 allows removal but not guessing |
| 7 | **Learn from the person's corrections** to inserted text, on the Mac only | Edits; goal 5 | None with principle 6, which it serves. Watching a text field needs care; goal 3 holds if nothing leaves the Mac |
| 8 | **Spoken "new line", "new paragraph", punctuation and "bullet point"** | Edits | Principle 3: someone may mean the words literally |
| 9 | **Fit the app being typed into**: casing and final full stop for chat, search and code | Edits; goal 5 | Principle 6: choose good defaults rather than add per-app settings |
| 10 | **Test a better speech model**, as PLAN.md plans (`small.en`, quantised weights). Wrong words are the largest failure | Edits; goal 1 guardrail (word error rate) | Principles 4 and 5, and goal 4. PLAN says 2.0 wins without a bigger model, and also reopens the model question. The owner should settle which holds |

Polished mode (local AI cleanup, step 5 of PLAN.md) stays after these. Cleanup is the
most common thing rivals have, but a local AI model costs memory (goal 4) and time.
Its longer time limit is already an approved exception to principle 4.

Not recommended, although rivals have them: cloud models (principle 2), a model picker
(principle 6), and more languages, phones, Windows, meeting notes or file transcription
(principle 7).

## Who is ahead, and on what evidence

### Accuracy

**Third-party:** [Voice Arena Dictation Bench](https://voicearena.com/dictation-bench),
read 2026-12-30. It plays recordings into the real Mac apps. Five language-model judges
decide whether each draft could be sent as it is. Higher is better. The private column
(607 clips) is the harder one to tune for. The public column (151 clips) is as copied in
[Blurt's README](https://github.com/AssemblyAI/blurt), a vendor's page.

| App | Private | Public |
|---|---:|---:|
| Function (no Mac app; run through Blurt) | 87.64% | 88.67% |
| Blurt | 86.66% | 80.00% (an earlier version) |
| Typeless | 86.00% | 87.33% |
| Earmark | 85.34% | 89.33% |
| Speechify | 84.84% | 88.00% |
| Granola | 83.86% | 88.67% |
| Wispr Flow | 82.54% | 87.33% |
| FluidVoice Wave (early access) | 81.55% | 88.00% |
| Aqua Voice | 79.90% | 84.67% |
| Superwhisper (S2) | 79.08% | 90.00% |
| Apple Dictation | 34.43% | 35.33% |

The page lists 26 entries, including Claude Quick write 77.10%, Willow 76.44%, Gemini
75.62%, ChatGPT 64.25% and Perplexity 52.72% (a voice mode that does not type into
other apps).

- **Ahead of Cadence:** unknown by how much. Cadence is not on the bench. The 4.6% in
  PR #36 is exact text matching, a different method, and must never be set beside these.
- FluidVoice Wave is labelled a 4-billion-parameter model. Do not assume a figure in
  this table comes from a model that runs on the Mac.

**Vendor claims**, each on its own test, so none can be compared:

| Claim | Source |
|---|---|
| Aqua Avalon 2: 7.78% word error rate on 600 English clips | [Aqua](https://aquavoice.com/blog/introducing-avalon-2) |
| Superwhisper S1-Voice: 6.6% word error rate; its local Parakeet V3: 10.7% | [Superwhisper](https://superwhisper.com/models) |
| Voicy: "over 99%" accuracy | [Voicy](https://usevoicy.com) |
| Dragon: "up to 99%" accuracy | [Nuance](https://dragon.nuance.com/en-us/dragon-professional) |
| MacParakeet: "~2.5%" error rate, no method given | [MacParakeet](https://macparakeet.com) |

### Speed

Cadence's own figures (GOALS.md and BENCHMARKS.md, M5 MacBook Air): 137 ms median and
255 ms p95 through the app's dictation code, and 84 ms median, 91 ms p95 on 1.5 s bursts
in a trial on a busy Mac. ("p95" is the time 95 of 100 runs do not exceed.) **Neither
includes the microphone, the hotkey or typing into another app.** The two tests below
include typing into another app, so Cadence cannot yet be ranked against them.

[Talkify's latency bench](https://github.com/tornikegomareli/talkify-latency-bench/blob/main/RESULTS.md):
a vendor's test (the author makes Talkify), M4 Max, macOS 26, August 2026, one short
phrase, 20 trials, from ending the recording to the final text.

| App | Median | p95 |
|---|---:|---:|
| Talkify (Apple SpeechAnalyzer) | 123 ms | 140 ms |
| Spokenly (local Parakeet) | 189 ms | 209 ms |
| Superwhisper (local) | 216 ms | 247 ms |
| VoiceInk (local Parakeet) | 324 ms | 351 ms |
| Wispr Flow (cloud) | 587 ms | 693 ms |
| Aqua Voice (cloud) | 630 ms | 872 ms |
| MacWhisper (Whisper large v3 turbo) | 1,149 ms | 1,226 ms |

[Enzo's benchmark](https://tryenzo.ai/benchmark): a vendor's test, M4 with 16 GB, macOS
15.8.1, November 2026, 5-second clip. Superwhisper cloud 204 ms, Aqua 420 ms, VoiceInk
448 ms, Willow 485 ms, Apple Dictation 529 ms, Wispr Flow 763 ms, Granola 874 ms. Its
own 60 ms covers transcription only, so it is left out of the ranking.

The two tests disagree widely for the same apps, which shows how much the method matters.

Other vendor claims: Aqua about 300 ms median across its users
([source](https://aquavoice.com/blog/introducing-avalon-2)); Willow "as little as 200ms"
([source](https://willowvoice.com)); Amical "under 300 ms" for short dictations
([source](https://amical.ai)); Presspeech 90 to 150 ms for recognition only
([source](https://github.com/rcourtman/presspeech)); OpenVoiceFlow 89 ms to transcribe
7 s of speech on an M3 Pro
([source](https://github.com/shimoverse/openvoiceflow)).

**Who is ahead:** nobody can be shown to be. Talkify, Spokenly and Superwhisper are
close enough that adding the missing steps to Cadence's figure could put them in front.

### Memory

Cadence: 22 MB idle (M5 MacBook Air). Peak about 318 MB, which is the engine's 296 MB
plus the app's idle figure, added and not measured together (GOALS.md). A later trial
saw 313 MB (BENCHMARKS.md).

| App | Idle | While active | Evidence |
|---|---:|---:|---|
| Apple Dictation | 70 MB | 91 MB | Vendor's test ([Enzo](https://tryenzo.ai/benchmark), M4) |
| VoiceInk | 79 MB | 85 MB | Same |
| Enzo | 87 MB | 610 MB | Same (its own app) |
| Superwhisper (cloud mode) | 110 MB | 203 MB | Same |
| Willow Voice | 133 MB | 140 MB | Same |
| Aqua Voice | 395 MB | 474 MB | Same |
| Granola | 449 MB | 561 MB | Same |
| Wispr Flow | 837 MB | 904 MB | Same |
| Dictato | not published | 2 to 3 GB with an engine loaded | [Vendor claim](https://dicta.to) |

- **Idle:** Cadence's 22 MB is lower than every figure found.
- **While active:** Apple Dictation, VoiceInk, Willow and Superwhisper's cloud mode show
  less than Cadence's peak. The methods differ, some figures may leave out Neural Engine
  or helper memory, and cloud apps hold no speech model. This is weak evidence either way.
- PLAN.md's scoreboard says no rival publishes a peak memory figure. Dictato publishes
  a range, and Enzo publishes active figures for others.

## What would settle it

1. Run `bench/rival.sh` for Cadence and the leading local apps (Superwhisper, VoiceInk,
   Spokenly, FluidVoice) on a separate Mac, never the owner's. That gives speed and
   memory from one instrument.
2. Run the judged Zero Edit Rate on the app itself (item 2 above).

## Limits of this research

- No app was installed, so every rival feature is taken from a page about it.
- Pages were read through a tool that summarises them, and a few facts come from search
  summaries. Check a figure at its link before quoting it in public.
- Voice Arena's method paper was too large to read.
