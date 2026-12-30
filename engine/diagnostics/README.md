# Measuring the speech engine

This folder builds a second copy of the engine that reports where its time and memory
go. We never ship that copy. It exists to answer one question before we change
anything: what does the engine really spend its time on?

- [Build and run it](#build-and-run-it)
- [What it reports](#what-it-reports)
- [What the measuring itself costs](#what-the-measuring-itself-costs)
- [Code map](#code-map)
- [Differences from the reference](#differences-from-the-reference)
- [Questions for the measurements](#questions-for-the-measurements)
- [What has and has not been checked](#what-has-and-has-not-been-checked)

## Build and run it

You need the same tools as for the [normal engine](../README.md#build-it), a speech
model, and a folder of WAV clips (16-bit, mono, 16 kHz).

```sh
engine/build.sh --diagnostics --blood /path/to/blood
python3 engine/diagnostics/measure.py build/engine/whisper_blood_diagnostics MODEL.bin CLIPS
python3 engine/diagnostics/measure.py build/engine/whisper_blood_diagnostics MODEL.bin CLIPS --mode detailed
```

The first command makes `build/engine/whisper_blood_diagnostics` from its own source
folder, `vendor/whisper.blood-diagnostics`. The shipped engine and its source stay as
they are. `engine/build.sh --check --diagnostics` checks the patch on Linux.

The script prints a table for starting up and one set of tables per clip length, all as
Markdown. By default a clip goes to the nearest of 1.5, 5, 10, 15 and 20 seconds, and the
heading gives the real lengths. The benchmark clips in `vendor/bench-clips` last 3 to
20 seconds, so a table for 1.5 seconds needs shorter recordings of your own.

| Option | Use |
|---|---|
| `--rounds N` | Send every clip N times (default 3) |
| `--starts N` | Start the engine N times (default 5) |
| `--pause S` | Wait S seconds before each clip. Without it the GPU never rests, which is unlike dictation |
| `--lengths 3,7` | Use other table lengths |
| `--raw FILE` | Where to keep the raw reports (default `build/diagnostics/`) |
| `--overhead` | Measure what the measuring costs, described below |

Plug the Mac in, turn low power mode off and leave it alone. The heading of the output
names the Mac, macOS and model, and how hot the Mac was (thermal state 0 is cool).

### Without the script

The diagnostic engine takes the same commands as the normal one. Two environment
variables control it:

- `WB_PROBE`: `off` (the default), `coarse` or `detailed`
- `WB_PROBE_OUT`: a file that gets one line of JSON per report. Without it, reports go to
  standard error. Standard output never changes.

`session` writes one report after `ready` and one after each answer. `transcribe` writes
one at the end.

## What it reports

All times are nanoseconds on one clock, the Mac's `mach_absolute_time`. The GPU times
from Metal use that clock too ([Apple: gpuStartTime][gpustart]), so they can be compared
directly.

**CPU steps.** Each step begins where the one before it ended, so nothing is left out.
The first begins when macOS created the process. Creating the process and loading it are
therefore included. After larger steps the report adds two memory figures:

- the *footprint*, the memory macOS charges to the process (`phys_footprint`)
- *Metal memory*, the total size of all Metal resources (`currentAllocatedSize`)

**Command buffers.** A command buffer is one package of work for the GPU. For each one:

| Column | From | To |
|---|---|---|
| `cpu encodes` | the CPU starts writing the package | it is written |
| `commit` | written | handed to Metal |
| `kernel schedules` | macOS starts scheduling it | scheduled |
| `until gpu starts` | handed over | the GPU starts |
| `gpu runs` | the GPU starts | the GPU finishes |
| `until cpu wakes` | the GPU finishes | the waiting CPU continues |
| `cpu waits` | the CPU starts waiting | it continues |

`until gpu starts` and `until cpu wakes` are the gaps in which neither side does useful
work for us. `kernel schedules` overlaps with other columns. The report also counts
encoders, dispatches (single GPU jobs) and barriers (points where the GPU must finish
earlier jobs first). There is exactly one wait per command buffer.

**GPU stages** (detailed mode only). GPU time of the mel steps, of each encoder block,
the cross-attention cache, and of each decoder layer, the logits and the token choice.
An Apple GPU can only read its clock where an encoder starts or ends
([Apple: sampling points][sampling]). The detailed mode therefore cuts each command
buffer into one encoder per stage. It cuts only where the engine already has a barrier,
and the results are the same. The timing is not quite the same, so take totals from the
coarse mode and *shares* from the detailed one.

**Buffers.** Purpose, size, storage mode, and when each was made and freed.

**Requests.** Real audio frames against the frames the encoder was given, windows, tokens, and
decoder steps. A frame is 10 milliseconds.

The script warns when a report cannot be trusted: events were lost, GPU times fall
outside CPU times, or the stages do not add up to the whole.

## What the measuring itself costs

The coarse mode is *meant* to stay under 2%. It does not change the GPU work. It reads a
clock about ten times per command buffer and the memory counters about six times per
request, and turns the results into text only after the answer has been sent.
**This has not been measured on a Mac.** Check it first:

```sh
python3 engine/diagnostics/measure.py build/engine/whisper_blood_diagnostics MODEL.bin CLIPS \
  --overhead --rounds 5 --shipped build/engine/whisper_blood
```

This sends every clip to four engines in turn: probe off, coarse, detailed, and the
shipped engine. It prints how much longer each took than the engine with the probe off,
and how many answers had different text, which must be 0. If the quarters lie further
apart than 2%, the Mac was too busy to tell. Add rounds.

The probe's own lists count towards the footprint, by well under 1 MB for a short clip.

## A shorter window

Whisper always works on 30 seconds, so a four-word burst pays for the silence after it. The
encoder runs over 1,500 positions whether the person spoke for 1.5 seconds or 25, while the
mel step already computes only the frames that hold sound. `session --trim-ms N` lets the
encoder run over the positions the audio needs plus N milliseconds of silence; see the
[engine README](../README.md#what-we-changed). It is off unless asked for.

This shows what a margin of 500 ms does to every clip, and whether the text survived:

```sh
python3 engine/diagnostics/measure.py build/engine/whisper_blood MODEL.bin CLIPS \
  --compare --trim-ms 500 --rounds 3
```

It runs the same engine twice, once as it ships and once with `--trim-ms`, taking turns so that
heat and other programs cannot favour one side. The table gives, per clip length: how many
clips kept their text, milliseconds before and after, `encode_ms` before and after, and the
seconds of audio each engine encoded. Then it prints every clip whose text changed, with both
versions, and exits with 1 if there was one.

**Exit code 1 is the point.** A shorter window changes what the model sees, so its answer is
not guaranteed to be the same, and a changed answer can be a repeat or a sentence nobody said.
The one result a shorter window cannot ship with is a single changed clip, so this command
turns that into a failing run rather than a table to read carefully.

Send long clips as well as bursts, and include the 20-second clips: the most likely damage is
to the end of a recording, where the window stops. `--rounds 3` is enough to see a difference
between the two sides; the comparison is about text, not milliseconds.

`test_measure.py` in this folder checks the comparison itself against a stand-in engine, so the
harness can be trusted before a Mac is free:

```sh
python3 engine/diagnostics/test_measure.py
```

## Code map

Line numbers refer to the source with our shipped patch applied. Get it with
`engine/build.sh --check`, then look in `vendor/whisper.blood-patched/src`. Adding a patch moves
them, so when a number and a name disagree, the name is right.

### From process start to the answer

| Step | What happens | Where |
|---|---|---|
| Start | `main` reads the command and calls `session` | `main.blood:92`, `:104` |
| Device | One device and one command queue | `metal_bridge.m:38` |
| Library | All kernels are compiled from source text, with Metal 3.2 and otherwise default options | `metal_bridge.m:108` |
| Lane check | A small GPU job finds out how this GPU lays out 8x8 tiles. Its two answers become constants in every later pipeline | `kernel_api.blood:33` |
| Model map | The model file is mapped as a Metal buffer | `model.blood:240`, `metal_bridge.m:59` |
| Header | Up to 4 MB are copied out, and the vocabulary is read byte by byte | `model.blood:241`, `:91` |
| Check | Every tensor's name, type and shape is checked | `model.blood:257` |
| Weights | All tensors are copied by the CPU into one new buffer | `model.blood:304` |
| DFT table | 402 x 416 sines and cosines are computed by the CPU | `model.blood:221`, `:316` |
| Mel pipelines | 7 pipelines | `session.blood:100`, `mel.blood:15` |
| Encoder | 18 buffers and 12 pipelines | `session.blood:101`, `encoder.blood:61` |
| Decoder | 21 buffers and 13 pipelines | `session.blood:72`, `decoder.blood:56` |
| Warm-up | One second of silence through mel, encoder and one decoder step | `session.blood:109` |
| Ready | `{"event":"ready"}` | `session.blood:143` |
| Request | Wait for a line, then read the ID and path | `session.blood:146`, `:40` |
| Audio file | The WAV file is mapped and its header read. Samples are not copied | `wav.blood:17` |
| Mel | Five new buffers and one command buffer. The CPU then finds the loudest value and reads the energies | `mel.blood:24` |
| Plan | One section, unless the audio lasts at least 60 seconds | `lanes.blood:24` |
| Caches | They grow if there are more sections than ever before in this session | `session.blood:126` |
| Encoder | One command buffer per window: mel window, two convolutions, all blocks, cross-attention cache. Runs on the positions the audio needs, 1,500 unless `--trim-ms` | `encoder.blood:185` |
| Prompt | One token, "start of transcript" | `decoder.blood:245` |
| Decoder | One command buffer and one wait per token. The GPU also chooses the token | `decoder.blood:122`, `ops.metal:120` |
| Next window | The timestamps decide where the next window begins, if there is one | `lanes.blood:100` |
| Text | Tokens become bytes, then JSON | `output.blood:42`, `session.blood:71` |
| Answer | The line is written. The mel buffer and audio file are freed | `session.blood:131`, `:123`, `:120` |

In total, 33 pipelines are made. 11 of them repeat an earlier one with the same settings:
the five encoder matrix pipelines (mel and encoder) and the six small ones (encoder and
decoder).

### What is computed per clip

For one window, which is the usual case. `T` is the number of tokens in the answer,
timestamps included.

| Clip | Real frames | Mel frames computed | Frames encoded | Audio positions attended to | Decoder steps |
|---:|---:|---:|---:|---:|---:|
| 1.5 s | 150 | 152 | 3,000 | 1,500 | T + 1 |
| 5 s | 500 | 502 | 3,000 | 1,500 | T + 1 |
| 15 s | 1,500 | 1,502 | 3,000 | 1,500 | T + 1 |
| 20 s | 2,000 | 2,002 | 3,000 | 1,500 | T + 1 |

- Only the mel step depends on the clip length (`mel.blood:28`). The window is always
  filled up to 3,000 frames with zeros (`audio.metal:70`), and the encoder always works
  on 3,000 and then 1,500 rows (`encoder.blood:5`, `:6`).
- With `session --trim-ms` the numbers above shrink: `window_positions` and `mel_frames`
  (`encoder.blood:14`, `:22`) give the positions and rows the audio needs, and the encoder
  runs on those. A 1.5-second clip with a 500 ms margin uses 100 positions and 201 rows.
  The request table reports the audio encoded, so the two modes can be compared directly.
- Cross-attention reads the positions the encoder filled for that window, 1,500 unless the
  window was trimmed (`Decoder.step`, `decoder.blood:122`; the length arrives in `Row.cross`).
- The extra decoder step produces the end token. There is none if the window stops at 224
  tokens (`token_rules.blood:11`, `decoder.blood:255`).
- A clip under 30 seconds can still need a second window. That happens when
  the answer contains two timestamps in a row and does not end with a single one
  (`lanes.blood:80`). The next window then begins at the last pair. The
  second window costs a full encoder run, however little audio is left.

GPU jobs per command buffer:

| | `base.en` | `small.en` |
|---|---:|---:|
| Mel, per 3,000 frames | 3 | 3 |
| Encoder, per window | 83 | 161 |
| Decoder, per step | 94 | 184 |

### Sizes that depend on the clip

The five mel buffers (`mel.blood:29`), made and freed for each request:

| Clip | logmel | energy | fmax | x | spec | Together |
|---:|---:|---:|---:|---:|---:|---:|
| 1.5 s | 48,640 | 1,216 | 608 | 252,928 | 244,416 | 0.5 MB |
| 5 s | 160,640 | 4,016 | 2,008 | 835,328 | 807,216 | 1.7 MB |
| 15 s | 480,640 | 12,016 | 6,008 | 2,499,328 | 2,415,216 | 5.2 MB |
| 20 s | 640,640 | 16,016 | 8,008 | 3,331,328 | 3,219,216 | 6.9 MB |

Sizes are in bytes, except in the last column. The mapped audio file is the only other
buffer that depends on the clip.

### Sizes that are fixed

Every buffer uses shared storage (`metal_bridge.m:74`, `:83`). For one section, in MB of
1,048,576 bytes:

| Buffer | `base.en` | `small.en` | Where |
|---|---:|---:|---|
| `kc`, `vc`: cross-attention cache, each | 8.8 | 26.4 | `encoder.blood:56` |
| `ck`, `cv`: the same values before conversion, each | 17.6 | 52.7 | `encoder.blood:62` |
| `x1`: input of the first convolution | 2.9 | 2.9 | `encoder.blood:59` |
| `h1`: its output | 5.9 | 8.8 | `encoder.blood:64` |
| `x2`: input of the second convolution | 8.8 | 13.2 | `encoder.blood:65` |
| `g`: the wide layer | 11.7 | 17.6 | `encoder.blood:72` |
| `conv`, `y`, `h`, `q`, `k`, `v`, `a`, `o`, each | 2.9 | 4.4 | `encoder.blood:60` |
| **Encoder in total** | **105.5** | **235.8** | |
| `ks`, `vs`: self-attention cache, each | 1.5 | 4.5 | `decoder.blood:75` |
| `logits`: room for 8 rows | 1.6 | 1.6 | `decoder.blood:71` |
| **Decoder in total** | **4.8** | **10.9** | |

Three more buffers stay for the life of the process: the weights, about as large as the
model file (`model.blood:304`), the mapped model file itself, which is never freed
(`model.blood:240`), and 512 bytes of the lane check (`kernel_api.blood:35`).

With several sections, both caches grow to that many slots, at most 8, and never shrink
(`encoder.blood:83`, `decoder.blood:103`).

### What decides accuracy

| Topic | What the engine does | Where |
|---|---|---|
| Samples | 16-bit value / 32768, the start is mirrored, missing samples are 0 | `audio.metal:9` |
| Spectrum | 400 samples every 160, Hann window, a full DFT in 32-bit floats | `model.blood:221`, `mel.blood:47` |
| Mel | The 80 filters come from the model file. Logarithm of at least 1e-10 | `audio.metal:38` |
| Loudness | Values more than 8 below the loudest one in the *whole file* are raised, then (x + 4) / 4 | `mel.blood:57`, `audio.metal:80`, `enc_ops.blood:54` |
| Window | 30 seconds. After the audio come zeros in the finished scale. `session --trim-ms` shortens it, off by default (see above) | `audio.metal:74`, `encoder.blood:14` |
| Sections | From 60 seconds on, cut near even splits at the quietest 200 ms within 5 seconds | `lanes.blood:22` |
| Prompt | Only the start token. No earlier text, no hint | `decoder.blood:237` |
| Blocked tokens | A fixed list of 91 | `token_rules.blood:15` |
| Timestamps | The first token must be a time from 0 to 1.0 s. They come in pairs and only increase | `token_rules.blood:32` |
| Time or text | A timestamp wins when all allowed ones together are likelier than the best text token | `ops.metal:160` |
| Search | Greedy: always the best token. Ties go to the lower number | `ops.metal:86`, `decoder.blood:217` |
| Length limit | 224 tokens per window, then `hit_limit` | `token_rules.blood:11`, `decoder.blood:266` |
| Silence | A window is dropped if `no_speech` > 0.6 and the average log probability < -1 | `lanes.blood:60` |
| Retry | None | |
| Next window | Moves to the last timestamp, or past the window | `lanes.blood:58` |
| Weights | 16-bit floats. Biases, normalisation and positions are 32-bit | `model.blood:143` |
| Arithmetic | 32-bit floats | `matmul_enc.metal:43`, `matmul_dec.metal:7` |
| Caches | Both attention caches of the decoder are 16-bit | `ops.metal:63` |
| GELU | A formula with an error up to 3.3e-7, by its own comment | `common.metal:24` |
| Compiler | Maths mode is left at Metal's default. The code avoids infinities for that reason | `metal_bridge.m:111`, `common.metal:20` |

Cadence itself also decides which audio the engine hears and when, in
[DraftPolicy.swift](../../Sources/CadenceCore/Dictation/DraftPolicy.swift).

## Differences from the reference

Compared with [OpenAI Whisper at `8609812`][openai] and [whisper.cpp at `c331e9c`][cpp],
each with its default settings. Files are `whisper/…` for the first and
`src/whisper.cpp` unless stated for the second. "Same" means the same rule by reading
the code. The numbers were not compared.

| Topic | Engine | OpenAI Whisper | whisper.cpp |
|---|---|---|---|
| Mel, start of audio | Mirrored (`audio.metal:17`) | Same (`audio.py:148`, the default of `torch.stft`) | Same (`:3266`) |
| Mel, loudest value | Over the whole file and its padding (`mel.blood:26`) | Same (`audio.py:155`) | Same (`:3299`) |
| **Padding after the audio** | Zeros in the finished scale (`audio.metal:74`) | Same (`transcribe.py:284`, `:286`) | **Different:** the padding is silence that went through the mel step, so it gets the lowest value, not 0 (`:3255`, `:3308`, `:2441`) |
| Prompt, first window | Start token (`decoder.blood:237`) | Same for `.en` (`decoding.py:588`) | Same for `.en` (`:7314`) |
| **Prompt, later windows** | Start token only | **Different:** the text so far comes first (`transcribe.py:293`, `decoding.py:601`) | **Different:** the text so far comes first (`:7296`), dropped when 5 seconds or less remain (`:7229`) |
| Blocked tokens | 91 (`token_rules.blood:15`) | Same list. We rebuilt it from OpenAI's vocabulary file and the two are equal (`decoding.py:615`, `:455`, `tokenizer.py:242`) | **Different:** symbols such as brackets and music notes are *allowed* by default (`:6138`, `:6447`). Language tokens are blocked (`:6423`) |
| First timestamp | At most 1.0 s (`token_rules.blood:34`) | Same (`decoding.py:491`) | Same (`:6489`) |
| Timestamp pairs | (`token_rules.blood:36`) | Same (`decoding.py:468`) | Same (`:6474`) |
| **End time after text** | Later than the start time (`token_rules.blood:41`) | Same (`decoding.py:483`) | **Different:** may equal the start time (`:6501`) |
| Time or text | (`ops.metal:160`) | Same (`decoding.py:504`) | Same (`:6533`) |
| Token limit | 224 (`token_rules.blood:11`) | Same (`decoding.py:529`) | **Different:** 220 (`:7393`) |
| **Stopping** | At the end token | Same (`decoding.py:289`) | **Different:** also at a timestamp within 0.1 s of the end of the audio (`:7578`) |
| **Search** | Greedy | Greedy in Python (`decoding.py:551`) | Chosen by the caller. The command line tool uses a beam of 5 (`:6194`, `examples/cli/cli.cpp:1250`) |
| **Retry** | None | **Different:** again at temperatures up to 1.0 if the text repeats itself (compression over 2.4) or the average is below -1 (`transcribe.py:43`, `:204`) | **Different:** the same idea, with entropy instead of compression (`:7736`, `:7763`) |
| Silence | `no_speech` > 0.6 and average < -1 (`lanes.blood:60`) | Same, but an average of exactly -1 also counts (`transcribe.py:300`) | Same thresholds (`:7794`) |
| Next window | (`lanes.blood:58`) | Same (`transcribe.py:369`) | Similar: the last timestamp seen, or the whole window after a single one (`:7551`, `:7945`) |
| **Very little audio left** | Any rest of 10 ms or more gets a window (`lanes.blood:114`) | Same (`transcribe.py:276`) | **Different:** stops at 0.1 s or less (`:7210`) |
| **Audio of 60 s or more** | Cut into up to 8 independent sections (`lanes.blood:22`) | **Different:** one window after the other | **Different:** one window after the other |
| Zero-length segments | Kept, but by our reading the timestamp rules never produce one with text | Text removed (`transcribe.py:486`) | Not compared |
| **Arithmetic** | 32-bit, with 16-bit weights | **Different:** 16-bit on a GPU by default, 32-bit on a CPU (`decoding.py:114`, `transcribe.py:127`) | 16-bit weights, and 16-bit K and V in the encoder's attention too (`:930`, `:2186`) |
| Decoder caches | 16-bit (`ops.metal:63`) | Same as the arithmetic | 16-bit (`:3475`, `:3489`) |
| GELU | Close to exact (`common.metal:25`) | Exact (`model.py:200`) | **Different:** the tanh approximation (`:2056`, `ggml/src/ggml-metal/kernels/unary.metal:155`) |

The paper describes the retries, the thresholds of 0.6 and -1, and the earlier text as a
prompt in [section 4.5][paper]. They serve long recordings, which take several windows.

## Questions for the measurements

These are suspicions, not findings. Each names what would settle it.

**Starting up**

1. *Is compiling the kernels from source a large part of the start?* Compare the step
   `library` with the time to ready. Compare the first start after a restart of the Mac
   with later ones, because macOS may keep compiled code.
2. *Do the 11 repeated pipelines cost anything?* Add up their rows in the pipeline table.
3. *Do the CPU loops cost noticeable time?* See `model.header` (vocabulary) and
   `model.dft` (sine table).
4. *Is copying the weights expensive, and does the mapped file still count afterwards?*
   See the time of `model.copy`, and how far footprint and Metal memory rise at
   `model.map` and `model.copy`. If the footprint hardly rises at `model.map` and rises by
   the size of the file at `model.copy`, the mapping is free and the copy is not.
5. *Is one warm-up enough?* Compare the first request of a session with later ones for
   the same clip, in the raw reports.

**Encoder**

6. *Does a 1.5-second clip cost the same encoder time as a 20-second one?* Compare
   `gpu runs` of `encoder` across the tables. Equal times confirm it.
7. *Which part of the encoder is slowest?* See the shares of `conv`, `block` and
   `cross` in the detailed mode.
7b. *How much of the encoder is the silence, and what does a shorter window change?* Run
   `measure.py --compare` with margins of 0, 500 and 1,000 ms over bursts and long clips. The
   `encode_ms` columns give the saving; the identity count gives the price. A margin of 0 is
   the most the design allows, and the most likely to damage the end of a clip.

8. *Are the 35 MB (`base.en`) of `ck` and `cv` a real part of the peak?* They only hold
   values on their way to `kc` and `vc`. See their size against the peak footprint.

**Decoder**

9. *How much of a step is work, and how much is handing over?* For `decoder step`,
   compare `gpu runs` with `until gpu starts` plus `until cpu wakes` plus `cpu encodes`.
10. *What do the logits cost?* Every step scores all 51,864 tokens, including the first,
    where only 51 are allowed. See the shares of `logits` and `pick`.
11. *How much does the last step cost?* It only produces the end token. It is the time of
    one step, against the total.
12. *How often do short clips need a second window?* See `windows` in the request table,
    highest value, and the encoder time that goes with it.

**Around it**

13. *Does the GPU slow down when it has rested?* Compare runs with `--pause 0` and
    `--pause 3`. If `gpu runs` grows, benchmarks without pauses flatter us.
14. *Do the five new mel buffers per request matter?* See `mel.buffers` and
    `until gpu starts` of `mel`.
15. *Does memory stay high after a long recording?* Send a 100-second clip, then a short
    one, and compare Metal memory after `caches`.

**Accuracy** (needs text, not only times)

16. *Does the missing retry lose words?* `whisper_blood transcribe --json` prints
    `avg_logprob` for each window. Count windows below -1, and check their text.
17. *Do the 16-bit decoder caches change any text?* The engine's author saw small drifts
    but identical tokens, in `docs/NOTES.md` of the engine. Compare the tokens of our
    clips with OpenAI's in 32-bit.

## What has and has not been checked

This was written on Linux, where Metal does not exist.

**Checked:**

- The patch applies, and the Blood code passes the compiler's checks.
- The shipped source is identical, byte for byte, with and without the diagnostics.
- The two Objective-C files compile without warnings under the engine's own strict
  settings, against a hand-written copy of the Metal declarations. Method names and types
  were compared with declarations generated from Apple's SDK
  ([objc2-metal 0.3.2](https://docs.rs/objc2-metal/0.3.2/objc2_metal/)).
- The complete diagnostic engine ran against a stand-in for Metal that computes nothing
  but stops on wrong use, such as writing to a finished encoder. Off, coarse and detailed
  gave the same answers. The script printed its tables from those runs.

**Not checked:** a build on a Mac, any real time or memory figure, whether the GPU
timestamps match the CPU clock as Apple describes, and the 2% limit.

## Sources

- Metal: [gpuStartTime][gpustart], [kernelStartTime](https://developer.apple.com/documentation/metal/mtlcommandbuffer/kernelstarttime),
  [where a GPU can be sampled][sampling],
  [GPU to CPU time](https://developer.apple.com/documentation/metal/converting-gpu-timestamps-into-cpu-time),
  [hazard tracking](https://developer.apple.com/documentation/metal/mtlhazardtrackingmode), which keeps
  the stages in order after a cut,
  [currentAllocatedSize](https://developer.apple.com/documentation/metal/mtldevice/currentallocatedsize)
  and [mathMode](https://developer.apple.com/documentation/metal/mtlcompileoptions/mathmode)
- macOS: [`proc_pid_rusage`](https://github.com/apple-oss-distributions/xnu/blob/main/libsyscall/wrappers/libproc/libproc.h)
  for the footprint and the start of the process, and
  [`clock_gettime`](https://github.com/apple-oss-distributions/Libc/blob/main/gen/clock_gettime.3),
  which says that `CLOCK_UPTIME_RAW` equals `mach_absolute_time`
- Whisper: [the paper][paper], [OpenAI's code][openai] and [whisper.cpp][cpp]

[gpustart]: https://developer.apple.com/documentation/metal/mtlcommandbuffer/gpustarttime
[sampling]: https://developer.apple.com/documentation/metal/sampling-gpu-data-into-counter-sample-buffers
[openai]: https://github.com/openai/whisper/tree/86098128c0b4f24f0e2aa2994de830614b474227
[cpp]: https://github.com/ggml-org/whisper.cpp/tree/c331e9ca30b539cb5104150cabd654b6d6cd011c
[paper]: https://arxiv.org/abs/2212.04356
