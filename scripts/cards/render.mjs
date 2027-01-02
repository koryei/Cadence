// Draws the three 1600x900 benchmark cards as Retina (2x) PNGs, from the same data
// file as the comparison page. See README.md beside this file.
//
//   node scripts/cards/render.mjs            preview; missing figures show as a dash
//   node scripts/cards/render.mjs --final    refuses while any figure is missing

import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const site = pathToFileURL(join(root, "site/")).href;
const output = join(root, "build/cards");
const final = process.argv.includes("--final");

const { cadence } = JSON.parse(readFileSync(join(root, "site/compare/results.json"), "utf8"));
const modes = [["Default", cadence.default], ["Ultra Fast", cadence.ultra]];
const figures = ["p50_ms", "p95_ms", "wer_percent", "peak_private_mb", "idle_mb"];
const facts = ["version", "measured", "mac", "macos", "speed_clips", "accuracy_clips", "timing"];

// A wrong figure on a picture cannot be taken back once it is posted, so check first.
const missing = facts.filter((name) => !cadence[name]);
for (const [mode, values] of modes) {
  for (const name of figures) {
    const value = values[name];
    if (value === null) missing.push(`${mode} ${name}`);
    else if (!Number.isFinite(value) || value < 0) fail(`${mode} ${name} must be a number or null, not ${JSON.stringify(value)}`);
  }
  if (values.p50_ms !== null && values.p95_ms !== null && values.p95_ms < values.p50_ms) {
    fail(`${mode}: p95 is below the median`);
  }
}
if (final && missing.length) fail(`still missing: ${missing.join(", ")}`);

function fail(message) {
  console.error(`error: ${message}`);
  process.exit(1);
}

const text = (value) => String(value ?? "—").replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[c]);

const cards = {
  speed: {
    title: "From key release to text",
    big: (v) => [v.p50_ms, "ms"],
    small: (v) => `median · p95 ${text(v.p95_ms)} ms`,
    note: () => `${text(cadence.speed_clips)}, read aloud. Time runs ${text(cadence.timing)}.`,
  },
  accuracy: {
    title: "Word error rate",
    big: (v) => [v.wer_percent, "%"],
    small: () => "of words wrong, missing or extra",
    note: () => `${text(cadence.accuracy_clips)}, open clips read aloud. Lower is better.`,
  },
  memory: {
    title: "Memory",
    big: (v) => [v.peak_private_mb, "MB"],
    small: (v) => `peak private · ${text(v.idle_mb)} MB idle`,
    note: () => "Private memory while dictating, and memory while idle.",
  },
};

function page(card) {
  const columns = modes.map(([mode, values]) => {
    const [value, unit] = card.big(values);
    return `<div class="mode">
      <h2>${mode}</h2>
      <p class="big">${text(value)}<i>${unit}</i></p>
      <p class="small">${card.small(values)}</p>
      <p class="model">${text(values.model)}</p>
    </div>`;
  }).join("");
  return `<!doctype html>
<meta charset="utf-8">
<link rel="stylesheet" href="${site}brand/tokens.css">
<style>
  * { box-sizing: border-box; margin: 0; }
  body { position: relative; width: 1600px; height: 900px; overflow: hidden; background: var(--background);
    color: var(--text); font: 400 26px/1.4 var(--font-sans); text-align: center; -webkit-font-smoothing: antialiased; }
  canvas { position: absolute; inset: 0; width: 100%; height: 100%; }
  img, h1, .modes, footer { position: absolute; left: 50%; translate: -50% 0; }
  img { top: 54px; height: 46px; }
  h1 { top: 140px; white-space: nowrap; font-size: 88px; font-weight: 500; line-height: 1; letter-spacing: -0.035em; }
  .modes { top: 292px; display: grid; grid-template-columns: 1fr 1fr; gap: 32px; width: 1240px; }
  .mode { height: 410px; padding-top: 38px; border-radius: 36px; background: var(--ink); border: 2px solid var(--line); }
  .mode:first-child { background: var(--cream); color: var(--ink); border-color: var(--cream); }
  h2 { font-size: 36px; font-weight: 600; }
  .big { font-size: 176px; font-weight: 500; line-height: 1.15; letter-spacing: var(--tracking-display); font-variant-numeric: tabular-nums; }
  .big i { margin-left: 14px; font-size: 56px; font-style: normal; letter-spacing: 0; }
  .small { font-size: 30px; }
  .model { margin-top: 10px; font: 22px var(--font-mono); opacity: 0.75; }
  footer { bottom: 40px; width: 1420px; color: var(--text-quiet); font-size: 22px; }
  footer p { text-wrap: balance; }
</style>
<canvas></canvas>
<img src="${site}brand/logo/lockup-cream.svg" alt="">
<h1>${card.title}</h1>
<div class="modes">${columns}</div>
<footer>
  <p>${card.note()}</p>
  <p>Cadence ${text(cadence.version)}, measured by us on ${text(cadence.mac)}, macOS ${text(cadence.macos)}, ${text(cadence.measured)}.</p>
</footer>
<script type="module">
  import { createLiquid } from "${site}liquid.js";
  await document.fonts.ready;
  const canvas = document.querySelector("canvas");
  // The liquid is kept away from the words, as on the site.
  const calm = ["img", "h1", ".modes", "footer"].map((selector) => {
    const box = document.querySelector(selector).getBoundingClientRect();
    return [box.left - 8, box.top - 4, box.right + 8, box.bottom + 4];
  });
  createLiquid(canvas)?.draw({ time: 8, calm, scale: 1 });
</script>`;
}

// Any Chrome will do: the one named in CHROME, an installed one, or Playwright's.
function findChrome() {
  const playwright = join(homedir(), ".cache/ms-playwright");
  const downloaded = existsSync(playwright)
    ? readdirSync(playwright)
      .filter((name) => name.startsWith("chromium_headless_shell-")).sort().reverse()
      .map((name) => join(playwright, name, "chrome-headless-shell-linux64/chrome-headless-shell"))
    : [];
  const found = [
    process.env.CHROME,
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
    ...downloaded,
  ].find((path) => path && existsSync(path));
  return found ?? fail("no Chrome found; set CHROME to its program file");
}

const chrome = findChrome();
const work = mkdtempSync(join(tmpdir(), "cadence-cards-"));
mkdirSync(output, { recursive: true });
try {
  for (const [name, card] of Object.entries(cards)) {
    const html = join(work, `${name}.html`);
    const png = join(output, `${name}.png`);
    writeFileSync(html, page(card));
    rmSync(png, { force: true }); // so that an old picture cannot pass for a new one
    execFileSync(chrome, [
      "--headless", "--hide-scrollbars", "--allow-file-access-from-files",
      // Some Linux systems do not let Chrome start its sandbox. It only opens the page made above.
      ...(process.platform === "linux" ? ["--no-sandbox"] : []),
      "--use-angle=swiftshader", "--enable-unsafe-swiftshader", // the liquid, without a graphics chip
      "--window-size=1600,900", "--force-device-scale-factor=2", "--virtual-time-budget=5000",
      `--user-data-dir=${join(work, "profile")}`, `--screenshot=${png}`, pathToFileURL(html).href,
    ], { stdio: "ignore", timeout: 60_000 });
    if (!existsSync(png)) fail(`Chrome did not write ${png}`);
    console.log(png);
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
if (missing.length) console.log(`preview only, still missing: ${missing.join(", ")}`);
