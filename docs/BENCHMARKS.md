# How Cadence compares with other dictation tools

The owner's aim, stated 2026-12-30: be first, or at worst top three, among dictation
tools. This file records what can be measured, what is only claimed, and what Cadence
would have to prove before either is said out loud.

Read this with [GOALS.md](../GOALS.md): our own targets are stricter than any public
benchmark's, so passing one does not mean passing ours.

## The one public benchmark that tests real apps

**Voice Arena Dictation Bench** plays recordings into the real Mac applications rather
than their APIs: 761 recordings from 87 speakers, headline figure **Zero Edit Rate
(ZER)**, the share of dictations sent without any edit. It publishes its methodology and
a reproducible harness.

Standings as reported on 2026-12-30 (not re-measured by us):

| App | Zero Edit Rate |
|---|---:|
| Wispr Flow (Canto-2) | 83.5% |
| Function Voice 1 | 82.7% |
| Aqua Voice | 80.5–80.9% |
| Gemini Dictation | 75.8% |
| Willow Voice | 75.7–77.5% |
| Granola | 71.7% |
| Superwhisper (local Whisper) | 59.8–61.6% |
| Apple Dictation | 34.6–35.1% |

Two readings matter. First, "number one" means beating 83.5%. Second, a local Whisper
app sits near 60%, but another on-device project reports reaching 78%, so the distance is
not purely a matter of model size.

## Model-level, for reference

**Hugging Face Open ASR Leaderboard** ranks models, not apps, on WER and speed (RTFx).
The leaders on its English track sit around 5.3–5.4% average WER. Cadence runs
`base.en`, chosen for size and speed, so a model-for-model comparison is not where we
win and not where we should aim.

## Latency figures in the wild are advertising

The circulating app numbers — Dictato ~80 ms, Willow Voice 190–230 ms, MacWhisper
<300 ms, Superwhisper 480–900 ms, Wispr Flow 400–900 ms — are each published by the
vendor being measured. None of them states its clips, its Mac or how "the text appeared"
was observed. Treat them as claims. Nobody neutral keeps score on app latency, which is
an opening: a published, re-runnable method would be the first of its kind.

## What Cadence can honestly claim today

Nothing yet. As of 2026-12-30:

- **ZER: not measured, and not measurable on our current clips.** They come from
  LibriSpeech, which has no gold punctuation or casing, so "needs no edit" cannot be
  scored. What we can compute is a floor: the share of clips with no word errors.
- **WER: 5.18% on the 733-word `tune` half** of the new accuracy set. That is a trial
  figure, not a result; only `held-out` counts.
- **Latency: 84 ms median, 91 ms p95 on 1.5 s bursts**, from a trial run on a Mac that
  was in use at the time.
- **Memory: 313 MB peak, 282 MB average active.** Target is 200 MB peak.

## What we would need before claiming a rank

1. A clip set with gold punctuation and casing, so ZER is real rather than a proxy. The
   open 27-clip `mac-dictation-wer-benchmark` set is a start but scores WER only.
2. The `held-out` accuracy baseline on the owner's M5, and a ZER floor from the same run.
3. A published scorecard: date, Mac, macOS version, method, per-clip results, and a
   script anyone can re-run. Without that, our numbers are as soft as everyone else's.

## Where we can plausibly finish first

Being honest about the axes: raw accuracy and language coverage are lost causes against
cloud models with no memory limit. These are not:

- **Burst latency on Apple silicon.** Already at parity with the fastest claim; the
  encode work in PR #25 targets the constant cost that no competitor has addressed.
- **Memory.** No cloud app competes; local ones are heavy. Under 200 MB would be alone.
- **Offline and price.** No network at all, and $0.

Top three on ZER is a formatting battle — casing, punctuation, numbers, names — which is
the cleanup layer, not the model. That is why the model question waits for measurement.
