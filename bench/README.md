# Cadence speed test

This folder answers one question: after you let go of the key, does your text
appear in under half a second (500 ms)? It is step 1 of [PLAN.md](../PLAN.md),
and the target comes from [GOALS.md](../GOALS.md).

## Run it

On a Mac with Apple silicon and Apple's command line tools:

```sh
bench/run_all.sh
```

The first run downloads about 1.1 GB into `vendor/` and `models/`, which are
never committed. Nothing is installed elsewhere. Then it builds the engine and
the benchmark, runs the tests and measures. It uses one task at a time and
keeps builds and downloads at low priority.

Each run adds two files to `results/`:

- a `.md` file with the tables, which is the one to read
- a `.json` file with every single run, including failures

For fair numbers, plug the Mac in and leave it alone while it measures.

## Compare two engine builds

```sh
bench/run_all.sh --engine new=/path/to/another/whisper_blood
```

Both builds then transcribe the same clips in the same order, taking turns to
go first. Run `bench/.build/release/LatencyBench` to see every option.

## Time the app's own dictation code

`SessionBench` plays each clip at speaking speed into the code the app uses. The
engine starts at the pretend key press, pauses are transcribed early, and the text
is tidied and saved to history. The clock runs from key release until the text is
handed over for insertion. It needs the patched engine from `engine/build.sh`.

```sh
nice -n 10 swift build --package-path bench -c release --product SessionBench --jobs 2
bench/.build/release/SessionBench --engine build/engine/whisper_blood \
  --model models/ggml-base.en.bin --manifest bench/clips/manifest.json \
  --clips vendor/bench-clips --rounds 3 --output bench/results/session.json
```

One round takes about five minutes, because the clips play in real time. The Mac is
mostly idle meanwhile. Inserting into another app is not included.

## What is timed

**Engine alone** (`engineAlone`): one engine process, from just before it starts
until it has exited.

**Whole path** (`wholePath`): the clock starts at a pretend key release and
stops when the complete text can be read back from a text field. In between:

1. Finish the recording: write the last tenth of a second and close the file.
2. Run the engine.
3. Clean up the text. This is a placeholder that removes "um" and "uh".
4. Save the text to a file on the drive, standing in for history.
5. Insert the text and read it back.

Each kind of run is reported separately:

| Name | Meaning |
|---|---|
| `first` | A never-used copy of the engine, with its model read from the drive, close to the first dictation after installing. The real one may be slower, because macOS keeps a shared cache of prepared GPU code that we do not clear |
| `warmUp` | One run to prepare the normal copy. Saved, but not in the tables |
| `warm` | The main result: ten rounds over all clips, in a new shuffled order each round |
| `afterPause` | One round with three idle seconds before each clip, closer to how people dictate |

"p95" is the time that 95 out of 100 runs did not exceed. Slow runs are never
dropped, and a failed run counts as missing the target.

## What is not timed

- The real microphone, the real hotkey and converting the microphone's sound
  format. Clips are fed in from files.
- The time for the screen to redraw after the text is in the field.
- Insertion into another app, **unless** macOS already trusts the program that
  starts the benchmark for Accessibility. The benchmark never asks for that
  permission. Without it, text goes into the benchmark's own text field, and
  the results say so at the top.

## Clips and accuracy

The 24 clips are real speech from 24 people, 3 to 20 seconds long.
[`clips/manifest.json`](clips/manifest.json) lists them with their transcripts.
[`scripts/prepare_clips.py`](scripts/prepare_clips.py) rebuilds them, checks
that they are identical, and explains the fixed rule that picked them.

They come from [LibriSpeech](https://www.openslr.org/12) test-clean by Vassil
Panayotov and others, used under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). We convert the
recordings to WAV files and do not commit them.

Word error rate is the share of words that are wrong, missing or extra. Before
comparing, we ignore capitals and punctuation, split hyphenated words, write out
Mr, Mrs, Dr and St, and turn whole numbers into words. British and American
spellings count as different, so the rate is slightly pessimistic. It is not
comparable with the engine's published 3.41%, which comes from five long
recordings and a different way of matching spellings.

## Where things are

| Path | Purpose |
|---|---|
| `Sources/BenchCore` | Recording, running the engine, statistics and word error rate |
| `Sources/LatencyBench` | The measurements and the report |
| `Sources/SessionBench` | Replays clips through the app's own dictation code |
| `Sources/InsertTarget` | The small window that receives text through Accessibility |
| `Tests` | Checks for the statistics, word error rate and recording |
