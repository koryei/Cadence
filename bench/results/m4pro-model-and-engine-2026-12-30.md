# base.en against small.en, and two engine changes, on an M4 Pro

Measured on 2026-12-30 with `bench/perf.sh` / PerfBench, full mode, `held-out` clips.

- Mac: Mac16,8, Apple M4 Pro (14 cores), 48 GB, macOS 27.3.1 (26C91)
- App code: `main` at 96479ab. Engines: main 96479ab, trim adbe4ff, stacked 999c78f
- Models: `ggml-base.en.bin`, `ggml-small.en.bin`
- Mains power, low power mode off, no memory warning. Background security software was running
- Text is not inserted anywhere (`--insert none`), and there is no real microphone
- Memory is Cadence's dictation code plus the engine, not the whole app

## Read these before the tables

- **The base.en against small.en run was disturbed.** Somebody used the Mac from about 18:16 to
  18:18, partway through it. We cannot tell which part that overlapped, and the repeat could not
  run because the Mac went onto battery. Treat its **times** as provisional. Its word error rates
  do not depend on timing. The other two runs were not disturbed.
- The benchmark crashed at start with this Mac's Swift tools: it could not find
  `spelling-variants.txt` in its resource bundle. We copied the file one folder up in the build
  output. No source was changed.
- All three engines passed `engine/test_session.py` (8 of 8).

## In short

| comparison (A, B) | 20 s or 15 s clips, median / p95 ms | peak MB | clean word error rate |
|---|---|---|---|
| base.en, small.en (20 s) | 167 / 247, 410 / 634 | 363, 824 | 7.70%, 4.83% |
| main, 500 ms trim (15 s) | 137 / 173, 283 / 493 | 359, 359 | 7.70%, 9.22% |
| stacked: copied, in-place weights (15 s) | 116 / 156, 118 / 148 | 285, 143 | 7.70%, 7.70% |

- `small.en` makes fewer errors but 25% of its 20 s clips missed 500 ms, even on this Mac.
- Trimming at 500 ms made this engine **slower and less accurate**. Do not ship it as it is.
- Reading weights in place halved peak memory with identical text and about the same speed.

## small.en with weights read in place (added later, on battery)

Stacked engine (999c78f), `ggml-small.en.bin`, same Mac. Accuracy does not depend on power.

| weights | engine peak memory, MB | clean word error rate |
|---|---|---|
| copied | 682 | 4.83% |
| read in place | 193 | 4.83% |

- All 1,260 `held-out` clip and condition pairs gave **identical text** both ways
  (clean, noise10, noise5, quiet12, quiet20; error rates 4.83, 6.54, 9.33, 4.91, 5.18%).
- `engine/test_session.py` passed 8 of 8 with `small.en`.
- **The memory figures are indicative only:** one engine process each on two clips, read with
  `/usr/bin/time -l`, without Cadence's own code, on battery. The counted measurement, with speed,
  still has to run on mains power.
- A first repeat of the base.en against small.en timing was stopped and discarded because the Mac
  was in use. Timing is still to be repeated.

---

## Run: base-vs-small

A is base.en, B is small.en (main engine). Times are provisional.


- Apple M4 Pro, 48 GB, 14 cores, macOS Version 27.3.1 (Build 26C91)
- Power: AC Power, low power mode off
- During the run: heat fair, nominal, memory pressure normal
- Text goes to: none. Memory taken away: 0 GB
- Took 61.3 minutes

### Key release until the text is visible, in ms

| clips            | side | median | p95 | max | count | failed | under 500 ms |
|------------------|------|--------|-----|-----|-------|--------|--------------|
| 1.5 s            | A    | 79     | 85  | 88  | 48    | 0      | 100.0%       |
| 1.5 s            | B    | 160    | 172 | 179 | 48    | 0      | 100.0%       |
| 5 s              | A    | 101    | 117 | 122 | 24    | 0      | 100.0%       |
| 5 s              | B    | 202    | 314 | 318 | 24    | 0      | 100.0%       |
| 15 s             | A    | 133    | 176 | 188 | 24    | 0      | 100.0%       |
| 15 s             | B    | 293    | 400 | 412 | 24    | 0      | 100.0%       |
| 20 s             | A    | 167    | 247 | 251 | 24    | 0      | 100.0%       |
| 20 s             | B    | 410    | 634 | 642 | 24    | 0      | 75.0%        |
| first run, 1.5 s | A    | 84     | 88  | 88  | 4     | 0      | 100.0%       |
| first run, 1.5 s | B    | 130    | 148 | 148 | 4     | 0      | 100.0%       |

### Stages over all speed clips, in ms

| stage                     | A median | A p95  | B median | B p95  |
|---------------------------|----------|--------|----------|--------|
| press → microphone code   | 1.16     | 1.33   | 1.16     | 1.36   |
| press → engine process    | 3.72     | 4.35   | 3.71     | 4.33   |
| press → engine ready      | 135.66   | 151.47 | 233.06   | 251.32 |
| release → audio written   | 0.13     | 0.19   | 0.11     | 0.16   |
| transcription             | 76.38    | 188.21 | 164.59   | 472.51 |
| cleanup                   | 0.07     | 0.13   | 0.03     | 0.08   |
| save                      | 5.85     | 9.52   | 4.01     | 6.06   |
| insertion                 | 0.00     | 0.00   | 0.00     | 0.00   |
| engine finished → visible | 6.08     | 9.76   | 4.11     | 6.15   |
| release → visible         | 84.00    | 193.68 | 168.90   | 478.88 |

### Memory of Cadence's code and the engine together, in MB

| side | idle | average while active | peak  | average resident | peak resident | engine's own maximum | host's own maximum | longest gap between samples (ms) |
|------|------|----------------------|-------|------------------|---------------|----------------------|--------------------|----------------------------------|
| A    | 8.2  | 293.1                | 363.3 | 332.8            | 337.1         | 352.0                | 16.3               | 7.0                              |
| B    | 8.0  | 750.2                | 823.5 | 972.4            | 988.3         | 813.2                | 16.6               | 5.3                              |

### Bursts close together (gap from key release to next press, times in ms)

| gap | side | presses | dropped | mixed up | median | p95 | max | peak MB |
|-----|------|---------|---------|----------|--------|-----|-----|---------|
| 0   | A    | 24      | 12      | 0        | 81     | 88  | 88  | 353.4   |
| 0   | B    | 24      | 12      | 0        | 160    | 170 | 170 | 814.7   |
| 100 | A    | 24      | 0       | 0        | 81     | 85  | 89  | 353.4   |
| 100 | B    | 24      | 12      | 0        | 160    | 165 | 165 | 814.8   |
| 300 | A    | 24      | 0       | 0        | 81     | 83  | 85  | 353.4   |
| 300 | B    | 24      | 0       | 0        | 161    | 174 | 199 | 814.9   |

### Resampling 48 kHz sound, in ms

| seconds | side | piece median | piece max | all pieces | drain median | drain max |
|---------|------|--------------|-----------|------------|--------------|-----------|
| 1.5     | A    | 0.010        | 0.039     | 0.52       | 0.018        | 0.027     |
| 5.0     | A    | 0.011        | 0.028     | 1.76       | 0.017        | 0.020     |
| 15.0    | A    | 0.011        | 0.043     | 5.25       | 0.018        | 0.027     |
| 20.0    | A    | 0.011        | 0.042     | 7.01       | 0.016        | 0.017     |
| 1.5     | B    | 0.010        | 0.030     | 0.50       | 0.017        | 0.019     |
| 5.0     | B    | 0.011        | 0.026     | 1.69       | 0.016        | 0.017     |
| 15.0    | B    | 0.010        | 0.026     | 5.02       | 0.017        | 0.017     |
| 20.0    | B    | 0.010        | 0.023     | 6.69       | 0.015        | 0.015     |

### Word error rate, in %

| set     | side | rate  | 95% interval   | wrong words | last word missing |
|---------|------|-------|----------------|-------------|-------------------|
| clean   | A    | 7.70  | 6.21 to 9.42   | 370 of 4804 | 4 of 252          |
| clean   | B    | 4.83  | 3.89 to 5.91   | 232 of 4804 | 4 of 252          |
| noise10 | A    | 10.85 | 8.68 to 13.82  | 521 of 4804 | 6 of 252          |
| noise10 | B    | 6.54  | 5.34 to 7.87   | 314 of 4804 | 5 of 252          |
| noise5  | A    | 15.92 | 13.92 to 18.10 | 765 of 4804 | 7 of 252          |
| noise5  | B    | 9.33  | 7.78 to 10.99  | 448 of 4804 | 8 of 252          |
| quiet12 | A    | 7.56  | 6.28 to 8.97   | 363 of 4804 | 7 of 252          |
| quiet12 | B    | 4.91  | 3.95 to 6.05   | 236 of 4804 | 7 of 252          |
| quiet20 | A    | 8.06  | 6.67 to 9.65   | 387 of 4804 | 13 of 252         |
| quiet20 | B    | 5.18  | 4.20 to 6.32   | 249 of 4804 | 11 of 252         |

These are the `held-out` clips.

### B compared with A, clip by clip

| set     | better | worse | same | p-value | rate change (points) | 95% interval   |
|---------|--------|-------|------|---------|----------------------|----------------|
| clean   | 75     | 12    | 165  | 0.0000  | -2.87                | -4.01 to -1.92 |
| noise10 | 97     | 21    | 134  | 0.0000  | -4.31                | -7.09 to -2.58 |
| noise5  | 134    | 18    | 100  | 0.0000  | -6.60                | -7.89 to -5.37 |
| quiet12 | 78     | 11    | 163  | 0.0000  | -2.64                | -3.41 to -1.92 |
| quiet20 | 85     | 15    | 152  | 0.0000  | -2.87                | -3.80 to -2.03 |

---

## Run: trim

A is the main engine, B is the trim engine with --trim-ms 500 (both base.en).


- Apple M4 Pro, 48 GB, 14 cores, macOS Version 27.3.1 (Build 26C91)
- Power: AC Power, low power mode off
- During the run: heat fair, nominal, memory pressure normal
- Text goes to: none. Memory taken away: 0 GB
- Took 20.9 minutes

### Key release until the text is visible, in ms

| clips | side | median | p95 | max | count | failed | under 500 ms |
|-------|------|--------|-----|-----|-------|--------|--------------|
| 1.5 s | A    | 80     | 86  | 86  | 24    | 0      | 100.0%       |
| 1.5 s | B    | 376    | 409 | 420 | 24    | 0      | 100.0%       |
| 5 s   | A    | 98     | 115 | 115 | 12    | 0      | 100.0%       |
| 5 s   | B    | 228    | 536 | 536 | 12    | 0      | 91.7%        |
| 15 s  | A    | 137    | 173 | 173 | 12    | 0      | 100.0%       |
| 15 s  | B    | 283    | 493 | 493 | 12    | 0      | 100.0%       |

### Stages over all speed clips, in ms

| stage                     | A median | A p95  | B median | B p95  |
|---------------------------|----------|--------|----------|--------|
| press → microphone code   | 1.14     | 1.29   | 1.17     | 1.32   |
| press → engine process    | 3.76     | 4.49   | 3.94     | 4.46   |
| press → engine ready      | 142.52   | 156.28 | 144.08   | 159.54 |
| release → audio written   | 0.13     | 0.19   | 0.13     | 0.17   |
| transcription             | 74.31    | 142.95 | 285.74   | 441.75 |
| cleanup                   | 0.08     | 0.13   | 0.03     | 0.07   |
| save                      | 6.13     | 9.82   | 4.10     | 7.87   |
| insertion                 | 0.00     | 0.00   | 0.00     | 0.00   |
| engine finished → visible | 6.32     | 9.94   | 4.17     | 7.97   |
| release → visible         | 81.49    | 148.85 | 291.35   | 450.05 |

### Memory of Cadence's code and the engine together, in MB

| side | idle | average while active | peak  | average resident | peak resident | engine's own maximum | host's own maximum | longest gap between samples (ms) |
|------|------|----------------------|-------|------------------|---------------|----------------------|--------------------|----------------------------------|
| A    | 7.4  | 293.3                | 358.5 | 327.3            | 332.3         | 350.0                | 8.7                | 5.9                              |
| B    | 7.6  | 296.4                | 358.6 | 328.0            | 333.2         | 350.2                | 8.7                | 5.7                              |

### Bursts close together (gap from key release to next press, times in ms)

| gap | side | presses | dropped | mixed up | median | p95 | max | peak MB |
|-----|------|---------|---------|----------|--------|-----|-----|---------|
| 100 | A    | 24      | 2       | 0        | 81     | 98  | 98  | 352.7   |
| 100 | B    | 24      | 10      | 0        | 371    | 416 | 416 | 352.7   |

### Word error rate, in %

| set     | side | rate  | 95% interval   | wrong words  | last word missing |
|---------|------|-------|----------------|--------------|-------------------|
| clean   | A    | 7.70  | 6.21 to 9.42   | 370 of 4804  | 4 of 252          |
| clean   | B    | 9.22  | 7.10 to 12.02  | 443 of 4804  | 7 of 252          |
| quiet20 | A    | 8.06  | 6.67 to 9.65   | 387 of 4804  | 13 of 252         |
| quiet20 | B    | 9.08  | 7.19 to 11.55  | 436 of 4804  | 14 of 252         |
| noise5  | A    | 15.92 | 13.92 to 18.10 | 765 of 4804  | 7 of 252          |
| noise5  | B    | 27.00 | 18.60 to 37.42 | 1297 of 4804 | 9 of 252          |

These are the `held-out` clips.

### B compared with A, clip by clip

| set     | better | worse | same | p-value | rate change (points) | 95% interval  |
|---------|--------|-------|------|---------|----------------------|---------------|
| clean   | 0      | 9     | 243  | 0.0039  | 1.52                 | 0.21 to 3.77  |
| quiet20 | 7      | 10    | 235  | 0.6291  | 1.02                 | -0.15 to 3.01 |
| noise5  | 25     | 40    | 187  | 0.0817  | 11.07                | 3.02 to 21.37 |

---

## Run: prepared

Stacked engine, base.en. A copies the weights, B reads a prepared file in place.


- Apple M4 Pro, 48 GB, 14 cores, macOS Version 27.3.1 (Build 26C91)
- Power: AC Power, low power mode off
- During the run: heat nominal, memory pressure normal
- Text goes to: none. Memory taken away: 0 GB
- Took 14.4 minutes

### Key release until the text is visible, in ms

| clips | side | median | p95 | max | count | failed | under 500 ms |
|-------|------|--------|-----|-----|-------|--------|--------------|
| 1.5 s | A    | 75     | 79  | 79  | 24    | 0      | 100.0%       |
| 1.5 s | B    | 73     | 89  | 90  | 24    | 0      | 100.0%       |
| 5 s   | A    | 87     | 109 | 109 | 12    | 0      | 100.0%       |
| 5 s   | B    | 86     | 95  | 95  | 12    | 0      | 100.0%       |
| 15 s  | A    | 116    | 156 | 156 | 12    | 0      | 100.0%       |
| 15 s  | B    | 118    | 148 | 148 | 12    | 0      | 100.0%       |

### Stages over all speed clips, in ms

| stage                     | A median | A p95  | B median | B p95  |
|---------------------------|----------|--------|----------|--------|
| press → microphone code   | 1.18     | 1.52   | 1.14     | 1.29   |
| press → engine process    | 3.93     | 4.54   | 3.87     | 4.57   |
| press → engine ready      | 142.51   | 159.82 | 123.46   | 132.17 |
| release → audio written   | 0.13     | 0.22   | 0.13     | 0.18   |
| transcription             | 69.79    | 124.05 | 68.89    | 127.31 |
| cleanup                   | 0.09     | 0.38   | 0.08     | 0.27   |
| save                      | 6.51     | 8.58   | 6.34     | 9.23   |
| insertion                 | 0.00     | 0.00   | 0.00     | 0.00   |
| engine finished → visible | 6.76     | 9.10   | 6.56     | 9.64   |
| release → visible         | 76.42    | 132.67 | 75.53    | 133.49 |

### Memory of Cadence's code and the engine together, in MB

| side | idle | average while active | peak  | average resident | peak resident | engine's own maximum | host's own maximum | longest gap between samples (ms) |
|------|------|----------------------|-------|------------------|---------------|----------------------|--------------------|----------------------------------|
| A    | 7.5  | 224.2                | 284.5 | 327.7            | 333.1         | 275.8                | 8.8                | 5.9                              |
| B    | 7.6  | 85.1                 | 142.8 | 55.0             | 56.0          | 133.8                | 9.1                | 5.1                              |

### Bursts close together (gap from key release to next press, times in ms)

| gap | side | presses | dropped | mixed up | median | p95 | max | peak MB |
|-----|------|---------|---------|----------|--------|-----|-----|---------|
| 100 | A    | 24      | 1       | 0        | 74     | 82  | 90  | 282.9   |
| 100 | B    | 24      | 1       | 0        | 75     | 87  | 89  | 140.9   |

### Word error rate, in %

| set   | side | rate | 95% interval | wrong words | last word missing |
|-------|------|------|--------------|-------------|-------------------|
| clean | A    | 7.70 | 6.21 to 9.42 | 370 of 4804 | 4 of 252          |
| clean | B    | 7.70 | 6.21 to 9.42 | 370 of 4804 | 4 of 252          |

These are the `held-out` clips.

### B compared with A, clip by clip

| set   | better | worse | same | p-value | rate change (points) | 95% interval |
|-------|--------|-------|------|---------|----------------------|--------------|
| clean | 0      | 0     | 252  | 1.0000  | 0.00                 | 0.00 to 0.00 |
