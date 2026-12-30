// The moving parts of the landing page: the liquid, and the ribbon of speech that runs
// through Cadence's pill. The speech is a sample. The microphone is never used.

import { createLiquid } from "./liquid.js?v=dev";

const find = (selector) => document.querySelector(selector);
const calmMotion = matchMedia("(prefers-reduced-motion: reduce)");

// What someone says, and what Cadence makes of it. It drops hesitations and leaves
// every other word alone, so both sides say the same thing.
const spoken =
  "um so the launch is uh moving to friday can you tell sam that i’ll er send the new " +
  "screenshots tonight and um if the build passes let’s ship it before lunch oh and uh " +
  "book the big room for the demo      ";
const written =
  "So the launch is moving to Friday. Can you tell Sam that I’ll send the new " +
  "screenshots tonight? And if the build passes, let’s ship it before lunch. Oh, and " +
  "book the big room for the demo.      ";
const loopSeconds = 40;

// ------------------------------------------------------------------ The ribbon

const ribbon = find("#ribbon");
const pen = ribbon.getContext("2d");
const pill = find(".pill");
const bars = Array.from({ length: 19 }, () => pill.appendChild(document.createElement("i")));
const style = getComputedStyle(document.documentElement);
const cream = style.getPropertyValue("--cream").trim();
const ink = style.getPropertyValue("--ink").trim();
const edge = "#6b655f"; // Cream at about 40% on ink, without see-through overlaps.

let view = { width: 0, height: 0, x: 0, y: 0, pillWidth: 0, font: 24, swing: 0, calm: [] };
let speech = { spoken: null, written: null };

/// The position of every letter along the ribbon, and the length of the whole text.
function setLetters(text) {
  const letters = [...text].map((letter, index) => ({
    letter,
    at: pen.measureText(text.slice(0, index)).width,
    width: pen.measureText(letter).width,
  }));
  return { letters, length: pen.measureText(text).width };
}

/// The areas the liquid stays out of, so that text is readable: left, top, right, bottom.
function keepClear(page) {
  const box = (selector) => find(selector).getBoundingClientRect();
  if (page.width <= 860) {
    // Text fills a narrow page, and boxes around it would show. Whole bands do not.
    return [
      [-1e4, -1e4, 1e4, box(".actions").bottom - page.top + 4],
      [-1e4, box("footer p").top - page.top - 4, 1e4, 1e4],
    ];
  }
  return ["header", "h1", ".actions", "footer p"].map((selector) => {
    const text = box(selector);
    return [text.left - 8, text.top - page.top - 4, text.right + 8, text.bottom - page.top + 4];
  });
}

function measure() {
  const page = document.body.getBoundingClientRect();
  const box = pill.getBoundingClientRect();
  const density = Math.min(devicePixelRatio || 1, 2);
  const font = page.width < 700 ? 18 : Math.min(28, page.width / 62);
  view = {
    width: page.width,
    height: page.height,
    x: box.left + box.width / 2,
    y: box.top + box.height / 2 - page.top,
    pillWidth: box.width,
    font,
    swing: Math.min(110, page.width * 0.09, find(".stream").clientHeight * 0.42),
    calm: keepClear(page),
  };
  ribbon.width = Math.round(view.width * density);
  ribbon.height = Math.round(view.height * density);
  pen.setTransform(density, 0, 0, density, 0, 0);
  pen.font = `500 ${font}px "Host Grotesk", system-ui, sans-serif`;
  pen.textBaseline = "middle";
  speech = { spoken: setLetters(spoken), written: setLetters(written) };
}

/// The height of the ribbon at `x`. It is flat at the pill and swings out to the sides.
function heightAt(x, time) {
  const away = (x - view.x) / Math.max(view.width, 700);
  const swing = (1 - Math.exp(-9 * away * away)) * view.swing;
  return view.y + swing * Math.sin(away * 9.5 + time * 0.34)
    + swing * 0.35 * Math.sin(away * 17 - time * 0.46);
}

/// Follows the ribbon outwards from the pill and notes how far along it each step is.
/// `side` is -1 for the left and 1 for the right.
function followRibbon(side, time) {
  const stepWidth = 6;
  const end = side < 0 ? view.x : view.width - view.x;
  const lengths = [0];
  let last = heightAt(view.x, time);
  for (let away = stepWidth; away <= end + 60; away += stepWidth) {
    const next = heightAt(view.x + side * away, time);
    lengths.push(lengths.at(-1) + Math.hypot(stepWidth, next - last));
    last = next;
  }
  return {
    length: lengths.at(-1),
    /// Where on the page a letter goes that is `along` pixels from the pill.
    place(along) {
      let low = 0;
      let high = lengths.length - 1;
      while (high - low > 1) {
        const middle = (low + high) >> 1;
        if (lengths[middle] <= along) low = middle;
        else high = middle;
      }
      const part = (along - lengths[low]) / (lengths[high] - lengths[low]);
      return view.x + side * (low + part) * stepWidth;
    },
  };
}

function drawBand(from, to, time, color, alpha, width = view.font * 1.75) {
  pen.beginPath();
  for (let x = from; x <= to + 8; x += 8) pen.lineTo(x, heightAt(x, time));
  pen.globalAlpha = alpha;
  pen.strokeStyle = color;
  pen.lineWidth = width;
  pen.stroke();
}

/// Lays the letters along one side of the ribbon. `shift` is how far the text has
/// travelled. Distances are measured along the curve, so letters keep their spacing.
function drawLetters({ letters, length }, side, shift, time, color, loose) {
  const curve = followRibbon(side, time);
  const [from, to] = side < 0 ? [-curve.length, 0] : [0, curve.length];
  pen.globalAlpha = 1;
  pen.fillStyle = color;
  for (let start = Math.floor((from + shift) / length) * length - shift; start < to; start += length) {
    letters.forEach(({ letter, at, width }, index) => {
      const along = start + at + width / 2;
      if (along < from || along > to || letter === " ") return;
      const x = curve.place(Math.abs(along));
      const slope = (heightAt(x + 4, time) - heightAt(x - 4, time)) / 8;
      // Unedited speech is a little unsteady; finished text is not.
      const wobble = loose ? Math.sin(index * 2.4 + time * 1.3) : 0;
      pen.save();
      pen.translate(x, heightAt(x, time) + wobble * view.font * 0.12);
      pen.rotate(Math.atan(slope) + wobble * 0.09);
      pen.fillText(letter, -width / 2, view.font * 0.04);
      pen.restore();
    });
  }
}

function drawRibbon(time) {
  pen.clearRect(0, 0, view.width, view.height);
  // Everything runs to the right: speech goes in on the left, writing comes out on the
  // right. Both take the same time to go round, so they stay in step at the pill.
  const part = -time / loopSeconds;
  const { spoken: before, written: after } = speech;
  const width = view.font * 1.75;
  // A thin edge, so that the black ribbon also shows on black.
  drawBand(-8, view.x, time, edge, 1, width + 2.5);
  drawBand(-8, view.x, time, ink, 1, width);
  drawLetters(before, -1, part * before.length, time, cream, true);
  drawBand(view.x, view.width, time, cream, 1, width);
  drawLetters(after, 1, part * after.length, time, ink, false);
}

// ------------------------------------------------------------------- The voice

// Rises and falls like syllables, with a short breath now and then.
function loudness(time) {
  const syllable = Math.abs(Math.sin(time * 3.4)) ** 1.5;
  const phrase = 0.78 + 0.22 * Math.sin(time * 1.3);
  return (0.25 + 0.75 * syllable) * phrase;
}

function drawBars(time) {
  bars.forEach((bar, index) => {
    // The sound moves to the right with the text.
    const heard = loudness(time - index * 0.075);
    const uneven = 0.6 + 0.4 * Math.abs(Math.sin(index * 7.3));
    bar.style.transform = `scaleY(${0.12 + 0.88 * heard * uneven})`;
  });
}

// ------------------------------------------------------------------ The liquid

const liquidCanvas = find("#liquid");
let liquid = createLiquid(liquidCanvas);
// A computer can take the graphics away, for example after sleep. The canvas would
// turn white, so it hides until they are back.
liquidCanvas.addEventListener("webglcontextlost", (event) => {
  event.preventDefault();
  liquid = null;
  liquidCanvas.style.visibility = "hidden";
});
liquidCanvas.addEventListener("webglcontextrestored", () => {
  liquid = createLiquid(liquidCanvas);
  liquidCanvas.style.visibility = "";
  wake();
});
const pointer = { x: 0, y: 0, stir: 0 };
addEventListener("pointermove", (event) => {
  const moved = Math.hypot(event.movementX, event.movementY);
  pointer.stir = Math.min(1, pointer.stir + moved / 1100);
  pointer.targetX = event.clientX;
  pointer.targetY = event.clientY + scrollY;
}, { passive: true });

let flow = 80; // A moment with colour on both sides, also used for the still.
let ribbonTime = 7;
let isPaused = calmMotion.matches;
/// From 0, at rest, to 1, at full speed. Things start and stop gradually, as if heavy.
let momentum = 0;
let frame = 0;
let lastTime = 0;

function draw(now) {
  frame = 0;
  const elapsed = Math.min(0.05, Math.max(0, (now - lastTime) / 1000));
  lastTime = now;
  momentum += ((isPaused ? 0 : 1) - momentum) * (1 - Math.exp(-elapsed / (isPaused ? 0.45 : 1.1)));
  if (isPaused && (momentum < 0.01 || calmMotion.matches)) momentum = 0;
  if (momentum > 0) {
    const follow = 1 - Math.exp(-1.7 * elapsed);
    pointer.x += ((pointer.targetX ?? view.x) - pointer.x) * follow;
    pointer.y += ((pointer.targetY ?? view.y) - pointer.y) * follow;
    pointer.stir *= Math.exp(-0.7 * elapsed);
    flow += elapsed * momentum * (0.5 + pointer.stir * 0.7);
    ribbonTime += elapsed * momentum;
  }
  liquid?.draw({
    time: flow,
    voice: pointer.stir * 0.8,
    source: [pointer.x, pointer.y],
    calm: view.calm,
    // The picture is soft, so fewer pixels look the same and save power.
    scale: 0.6,
  });
  drawRibbon(ribbonTime);
  drawBars(ribbonTime);
  if (!isPaused || momentum > 0) wake();
}
function wake() {
  if (!frame) frame = requestAnimationFrame(draw);
}

const motionButton = find("#motion");
function setPaused(value) {
  isPaused = value;
  motionButton.setAttribute("aria-label", value ? "Play motion" : "Pause motion");
  motionButton.classList.toggle("is-paused", value);
  document.body.classList.toggle("is-still", value);
  wake();
}
motionButton.hidden = calmMotion.matches;
motionButton.addEventListener("click", () => setPaused(!isPaused));
calmMotion.addEventListener("change", () => {
  motionButton.hidden = calmMotion.matches;
  setPaused(calmMotion.matches);
});

// Letters are measured, so this has to wait for the typeface.
document.fonts.load('500 24px "Host Grotesk"').finally(() => {
  pointer.x = innerWidth / 2;
  new ResizeObserver(() => {
    measure();
    wake();
  }).observe(find("main"));
  addEventListener("resize", () => {
    measure();
    wake();
  });
});

// ----------------------------------------------------------------- The buttons

// The liquid wells up where the pointer comes in, and drains where it leaves.
for (const button of document.querySelectorAll(".button")) {
  for (const name of ["pointerenter", "pointerleave", "pointerdown"]) {
    button.addEventListener(name, (event) => {
      const box = button.getBoundingClientRect();
      const across = Math.min(1, Math.max(0, (event.clientX - box.left) / box.width));
      button.style.setProperty("--from", `${across * 100}%`);
    });
  }
}

// ------------------------------------------------------------------- Copying

const copy = find("#copy");
const command = find("#command");
const copied = find("#copied");
let reset = 0;
copy.hidden = !navigator.clipboard;
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(command.textContent);
    copy.classList.add("is-done");
    copied.textContent = "Copied. Paste it into Terminal.";
  } catch {
    getSelection().selectAllChildren(command);
    copied.textContent = "Selected. Press Command C to copy.";
  }
  clearTimeout(reset);
  reset = setTimeout(() => {
    copy.classList.remove("is-done");
    copied.textContent = "";
  }, 2500);
});
