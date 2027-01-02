# Benchmark figures and cards

The [comparison page](../../site/compare/) and the three 1600x900 cards for announcements
take their figures from one file: [`site/compare/results.json`](../../site/compare/results.json).

## Fill in the figures

Replace each `null` under `cadence`. A `null` shows as a dash (—), so a figure that has not
been measured can never look like a result.

| Field | What to write | Example of the form |
|---|---|---|
| `measured` | Date of the run, in quotes | `"D Month YYYY"` |
| `mac`, `macos` | The Mac and macOS version | `"a MacBook … (chip, memory)"`, `"NN.N"` |
| `speed_clips`, `accuracy_clips` | What was measured on, as a phrase that can start a sentence | `"N clips from LibriSpeech"` |
| `timing` | Where the clock starts and stops. Change it if the run measured something else | already filled |
| `p50_ms`, `p95_ms` | Median and 95th percentile, key release to text, in ms | number, no quotes |
| `wer_percent` | Word error rate on open clips | number, no quotes |
| `peak_private_mb`, `idle_mb` | Peak private memory while dictating, and memory while idle | number, no quotes |

Use only figures measured on open clips. Never enter a figure from a private test set.

## Make the cards

Needs Node 20 or newer and Chrome (or Playwright's headless Chrome). Nothing is installed.

```sh
node scripts/cards/render.mjs            # preview, dashes allowed
node scripts/cards/render.mjs --final    # refuses while any figure or fact is missing
```

The pictures are written to `build/cards/` as `speed.png`, `accuracy.png` and `memory.png`,
3200 by 1800 pixels (1600x900 at 2x). They are not committed. If Chrome is somewhere unusual,
name it: `CHROME=/path/to/chrome node scripts/cards/render.mjs`.

## Check the page

```sh
python3 -m http.server 8000 --directory site
```

Then open <http://localhost:8000/compare/>. Opening the file directly shows dashes, because
browsers do not let a page read `results.json` from disk.

The cards show only Cadence. The rival speeds on the page come from another project's test,
with its source and date in the page's footer.

A rival figure is changed in `results.json` under `rivals`. Its source, date and test setup are
written in the footer of `site/compare/index.html` and must be changed with it.
