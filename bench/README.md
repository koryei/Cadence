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

## Hunt for speed and memory with PerfBench

`PerfBench` runs clips through the app's own dictation code and compares two
versions of it. It reports time for each length of clip, time for each stage,
memory over time, and accuracy.

```sh
bench/perf.sh quick      # 2.5 minutes, or 4.5 with two sides: does an idea do anything?
bench/perf.sh full       # 44 minutes, or 87 with two sides: the result to believe
```

Add `--plan` to see what would run and how long it takes, without running it. The
times are estimates until someone has run it on a Mac. The first run downloads
up to 930 MB and needs about 2.3 GB of free space in `vendor/` and `models/`, plus
the build. It writes a `.md` with the tables and a `.json` with every run to
`results/`. Close other apps, plug the Mac in and leave it alone while it measures.

Before it measures, PerfBench prepares each side's model the way the app does, in a temporary
folder that it deletes afterwards. That needs about as much free space as the model, and a third
more for turbo. The report says whether the engine could use the file. If not, its memory figures
are higher than in the app.

### Compare two versions

Name the two sides. Anything without a name is shared by both.

```sh
# Two engines
bench/perf.sh quick --engine A=build/engine/whisper_blood --engine B=/path/to/new/whisper_blood

# Two versions of Cadence's own code
git worktree add ../cadence-b my-branch
worker=$(bench/scripts/build_worker.sh ../cadence-b | tail -1)
bench/perf.sh quick --worker A=bench/.build/release/AppWorker --worker B="$worker"
```

The sides take turns on every clip, and who goes first swaps each time, so neither
always gets the cooler Mac. Only one engine runs at a time. Comparing a version
with itself shows how large a difference can be by chance.

### Compare speech models

```sh
bench/scripts/setup_models.sh     # downloads about 940 MB, uses 1.9 GB of space
bench/perf.sh full --model A=models/ggml-base.en.bin --model B=models/ggml-small.en.bin
```

The engine cannot read quantized models, which store each weight in about 5 or 8 bits
instead of 16. Its loader refuses them and its GPU code only reads 16-bit weights.
[`unquantize.cpp`](scripts/unquantize.cpp) therefore expands them to 16 bits, as
`models/ggml-small.en-q5_1-as-fp16.bin` and `-q8_0-as-fp16.bin`. **Only the accuracy of
these files means anything:** the lost precision stays lost, but they are as large as the
original, so their speed and memory are those of `small.en`. That is enough to decide
whether quantized weights are worth teaching to the engine.

### Measure the work at pauses

Turbo's engine transcribes finished clauses while the key is held. This compares that with
transcribing every dictation in one piece, for speed and for accuracy:

```sh
bench/perf.sh full --model models/ggml-large-v3-turbo-q8_0.bin --clauses A=off --clauses B=on \
  --parts speed,accuracy --sets clean,paused
```

The model's file name must contain `large-v3-turbo`, because the app joins clauses for that model only.

The table **What was left to transcribe at the release** sorts the clips by what decides the wait: nothing,
only the last clause, or the whole recording. The last row is speech without a usable pause.
The `paused` clips are two sentences of one speaker with 0.6 seconds of quiet between them.

To compare with a version from before this switch, build `AppWorker` in that version's own
`bench` folder and give its path to `--worker A=`.

### Try difficult conditions

| Option | What it does |
|---|---|
| `--gaps 0,100,300` | Time in milliseconds from letting go of the key to pressing it again. It counts dictations that were dropped or mixed up. Before 2.0 Cadence ignored the key while it was still busy, and such a press counts as dropped |
| `--pressure 4` | A helper takes 4 GB of memory during the run and always gives it back. The most it accepts is 8 GB on a 16 GB Mac |
| `--parts cold` | First runs, with a new process and never-used copies of the engine and model. macOS also keeps prepared GPU code in a shared cache that cannot be cleared safely, so a real first run may be slower |
| `--insert accessibility` | Uses Cadence's real insertion code to write into another program's window |
| `--insert paste` | The same, but the window refuses Accessibility, so Cadence has to paste |

The last two need Accessibility permission for the program you start them from,
usually Terminal. Their window comes to the front. **Do not touch the Mac
meanwhile.** Before every insertion the benchmark checks that its own window is in
front, and it stops if not, but a click at the wrong moment could still send test
text to another app. `paste` borrows the clipboard for a second, like the app.

### What is measured

- **Release to visible** is the headline: from letting go of the key until the text
  is in the field and drawn. The report also splits it into stages.
- **Memory** is read every 2 milliseconds for the engine and the process that hosts
  Cadence's code, from the key press until the engine is gone. Both are added at the
  same instant. *Footprint* is the figure Activity Monitor shows. *Resident* also
  counts files mapped from the drive, such as the speech model. The *own maximum*
  comes from macOS and has no gaps. Look at all three: a change that only moves
  memory from one to another has not saved anything.
- **Resampling** times the code that turns 48 kHz sound into what the engine reads,
  with made-up sound and without a microphone.
- **Accuracy** runs feed sound faster than real time, through the same recording,
  draft and engine code. Drafts are made at the same places as at speaking speed: 36
  of 36 speed clips gave identical requests both ways, tried on Linux with a pretend
  engine.

### What is still not measured

- The real microphone: how long it takes to switch on and deliver its first and last
  sound. "Press to microphone code" ends when the app asks for sound.
- The real key, and the `Microphone` class around the resampling code.
- The time until the screen shows a drawn window, up to one refresh of the screen.
- Cadence's windows, menu and pill. The hosting process has only the dictation code
  and one small text field, so its idle memory is **not** the app's idle memory. Use
  `scripts/check_app.sh` or `footprint` for that.
- Memory that macOS or the GPU driver holds outside both processes.
- Processor, GPU and battery use.

### The clips

Two lists, chosen by the fixed rules at the top of
[`prepare_perf_clips.py`](scripts/prepare_perf_clips.py). Only the lists and their
checksums are stored here; `scripts/setup_perf.sh` rebuilds the sound and checks it.

- [`clips/speed.json`](clips/speed.json): 24 bursts of four words and about 1.5
  seconds, and 12 clips each of 5, 15 and 20 seconds. Within a group, every clip has
  a different speaker. Bursts are cut only inside real pauses.
- [`clips/paused.json`](clips/paused.json): 216 pairs made from the accuracy clips, with a pause
  between the two. Speed runs use 12 of the `tune` pairs.
- [`clips/accuracy.json`](clips/accuracy.json): 504 clips with 9,896 words from 72
  speakers. Half are `tune`, for trying things out. The other half are `held-out`,
  and **only those count as a result**. No speaker is in both. The full run uses
  `held-out` and the quick run a sample of `tune`.

The accuracy clips also come in four harder versions: with cafeteria noise 10 or 5 dB
below the speech (`noise10`, `noise5`), and with the last word lowered by 12 or 20 dB
(`quiet12`, `quiet20`).

### Reading the accuracy tables

The scoring rule is the one described [below](#clips-and-accuracy), unchanged.

- The **95% interval** shows how far the rate could move with other clips like these.
  It is found by drawing the clips again at random 10,000 times. It treats clips as
  independent, although seven come from each speaker, so it is a little too narrow.
- **Better** and **worse** count the clips on which B made fewer or more errors than A.
  The **p-value** is the chance of a split at least that uneven if both were equally
  good. Below 0.05 is a hint. With five sets compared at once, one such hint by pure
  luck is not unusual.
- **Last word missing** counts clips whose final word was left out. A final word that
  was misheard is an error, but not missing.

### Speech and noise used

Speech: LibriSpeech, credited below. Noise: the cafeteria recording from
[DEMAND](https://zenodo.org/records/1227121) by Joachim Thiemann, Nobutaka Ito and
Emmanuel Vincent, CC BY 4.0. Word timings, used only to choose the clips:
[LibriSpeech Alignments](https://zenodo.org/records/2619474) by Loren Lugosch,
CC BY 4.0. We mix, cut and lower the sound as described above.

## Compare with other dictation apps

`RivalBench` measures a real dictation app the way a person uses it: it presses
the app's hotkey, plays a clip into a virtual microphone, waits for text at the
cursor, and reads it back. Cadence goes through the same code, so our figures and
a rival's come from one instrument.

Once, before the first run:

- [BlackHole 2ch](https://existential.audio/blackhole/), which turns sound played
  into it back into a microphone. Install it yourself: this tool installs and
  downloads nothing.
- Accessibility permission for the program you start the run from, usually
  Terminal, under System Settings > Privacy & Security > Accessibility. It is
  needed to press the hotkey and to read the text field.
- Microphone permission for the app under test, and its own Accessibility
  permission if it asks for one. Another app's permissions cannot be granted or
  read from here; if it hears nothing, every clip fails and the table says so.
- A clip folder holding `manifest.json` and its sound files. Each clip in the
  manifest has a `reference` text, because a clip without one cannot be scored.

```sh
cp bench/rivals.example.json bench/rivals.json   # fill in the apps you have
bench/rival.sh --config bench/rivals.json --clips vendor/rival-clips --plan
bench/rival.sh --config bench/rivals.json --clips vendor/rival-clips --app cadence
```

`--plan` prints what would run and touches nothing: no sound, no other app, no
permission. A real run makes the virtual device the default input, and puts the
previous device back on every way out, including Ctrl-C.

One app per run: bring it to the front, click into a text field, then start the
run. The run stops if the app is not in front, because the text would go
somewhere else. Apps in the config are measured one at a time, each with its own
run, on the same clips and the same Mac. Scores only compare when the machine,
the clips and the network are the same, which is why the report names all three.

### What is measured

- **Zero Edit Rate** is the headline: the share of clips whose text a person
  could send without changing a character. Capitals and punctuation count;
  whitespace around the whole text does not. A failed clip stays in the count.
- **Word error rate** follows the same rule as the accuracy tables above, so the
  figure can be read next to Cadence's own.
- **Clips with no word errors** ignores capitals and punctuation, so it is the
  kindest the accuracy can look. Compare it with the Zero Edit Rate beside it.
- **Time** runs from letting go of the key until text first appears in the field,
  which is read every 5 milliseconds through the Accessibility API. A figure is
  therefore accurate to about one reading.
- **Memory** is the app's footprint together with the helpers it starts, read
  every 2 milliseconds from the key press until the text is read. Peak and a
  time-weighted average are reported against the owner's 200 MB limit.

### What is still not measured

- The first dictation after launching an app: the run starts straight away.
- Whether a cloud app answered for the right clip. The field only shows text, so
  a late answer is scored as the text it wrote.
- Another app's permissions, as above. Only the failures table shows an app that
  heard nothing.
- An app this tool cannot reach: one whose hotkey is not a key it knows, one that
  needs a menu click, or a web page.

# The earlier benchmarks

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
Mr, Mrs, Dr and St, turn whole numbers into words, and match up British and
American spellings, so that "favour" and "favor" are the same word. The list of
those spellings is [`Resources/spelling-variants.txt`](Sources/BenchCore/Resources/spelling-variants.txt).

Matching the spellings arrived on 2026-12-30 and lowered every figure: it took
0.14 points off the 504-clip set. Figures printed before then counted the two
spellings as different words, so a rate from under one rule is never compared
with a rate from under the other. The [accuracy lab](accuracy-lab/README.md)
counts every run both ways and holds the figures behind this one. It is not comparable with the engine's
published 3.41%, which comes from five long recordings and a different way of
matching spellings.

## Where things are

| Path | Purpose |
|---|---|
| `Sources/BenchCore` | Recording, running the engine, statistics and word error rate |
| `Sources/LatencyBench` | The measurements and the report |
| `Sources/SessionBench` | Replays clips through the app's own dictation code |
| `Sources/InsertTarget` | The small window that receives text through Accessibility |
| `Sources/PerfBench` | Chooses the order, samples memory, compares and reports |
| `Sources/AppWorker` | Hosts Cadence's code for PerfBench, one process for each side |
| `Sources/BenchKit` | Runs clips through the app's dictation code and notes the times |
| `Sources/BenchCore/Rival` | Clip manifests, zero-edit scoring, times, memory and the rival report |
| `Sources/RivalBench` | Measures real dictation apps through a virtual microphone |
| `Sources/MemoryHog` | Takes memory away, for `--pressure` |
| `scripts/smoke_test.py` | Proves that PerfBench works, with a pretend engine |
| `Tests` | Checks for the statistics, accuracy, memory sums, plan and timing |

Everything except the parts in `Mac` folders, `LatencyBench`, `InsertTarget` and
`RivalBench` also builds on Linux: `swift test --package-path bench`.
