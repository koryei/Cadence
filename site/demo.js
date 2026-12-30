// The demo on the landing page. Holding the key stirs the liquid, and letting go puts
// a sentence at the caret, all at once, as the app does. The sound is made up here:
// the microphone is never used.

import { createLiquid } from "./liquid.js";

const key = document.getElementById("key");
const hint = document.getElementById("hint");
const words = document.getElementById("words");
const canvas = document.getElementById("liquid");

const calm = matchMedia("(prefers-reduced-motion: reduce)");
const narrow = matchMedia("(max-width: 860px)");
const touch = matchMedia("(pointer: coarse)");

const sentences = [
  "Can you send me the draft before lunch?",
  "The second option is better, so let’s use that.",
  "I’m running late. Start without me.",
  "Let’s move the call to Thursday.",
];
const resting = touch.matches ? "Press and hold" : "Hold this, or Right\u00a0Option";

const shortest = 300; // Milliseconds. A tap is too short to have said anything.
const resultDelay = 137; // The app's typical time from letting go to finished text.

// ------------------------------------------------------------------ The liquid

const liquid = createLiquid(canvas);
const textBlocks = [...document.querySelectorAll("h1 span, .lead, .install")];
const pauseButton = document.getElementById("motion");
let isPaused = calm.matches;
let flow = 58; // A moment that looks good, for the first picture and for stills.
let voice = 0;
let pressedAt = null;
let releasedAt = 0;
let frame = 0;
let lastTime = 0;

// Rises and falls like syllables.
function loudness(seconds) {
  return 0.45 + 0.55 * Math.abs(Math.sin(seconds * 5.2)) * (0.7 + 0.3 * Math.sin(seconds * 2.1));
}

function draw(now) {
  frame = 0;
  const elapsed = Math.min(0.05, Math.max(0, (now - lastTime) / 1000));
  lastTime = now;
  if (!isPaused) {
    const target = pressedAt === null ? 0 : loudness((now - pressedAt) / 1000);
    // Starts from what is on screen, so a new press can interrupt at any point.
    voice += (target - voice) * (1 - Math.exp(-(pressedAt === null ? 3 : 7) * elapsed));
    flow += elapsed * (0.8 + voice * 1.6);
  }
  const page = canvas.getBoundingClientRect();
  const box = key.getBoundingClientRect();
  // The liquid starts where the text ends, so that the text stays readable.
  const textEnd = Math.max(...textBlocks.map((block) => block.getBoundingClientRect().right));
  liquid.draw({
    time: flow,
    voice,
    source: [box.left + box.width / 2 - page.left, box.top + box.height / 2 - page.top],
    layout: narrow.matches ? 1 : 0,
    edge: (textEnd - page.left) / page.width,
    // The picture is soft, so fewer pixels look the same and save power.
    scale: 0.6,
  });
  if (!isPaused) wake();
}
function wake() {
  if (!liquid || frame) return;
  frame = requestAnimationFrame(draw);
}

pauseButton.hidden = !liquid || calm.matches;
pauseButton.addEventListener("click", () => {
  isPaused = !isPaused;
  pauseButton.textContent = isPaused ? "Play motion" : "Pause motion";
  wake();
});
calm.addEventListener("change", () => {
  isPaused = calm.matches;
  pauseButton.hidden = !liquid || calm.matches;
  pauseButton.textContent = "Pause motion";
  wake();
});
new ResizeObserver(wake).observe(canvas);

// --------------------------------------------------------------------- The key

let turn = 0;
let pending = 0;
let introduction = 0;
let previous = words.textContent;

function show(text) {
  words.textContent = text;
}

function press() {
  if (pressedAt !== null) return;
  clearTimeout(pending);
  clearTimeout(introduction);
  pressedAt = performance.now();
  key.classList.add("is-down");
  hint.textContent = "Let go to finish";
  show("");
}

function release() {
  if (pressedAt === null) return;
  releasedAt = performance.now();
  const tooShort = releasedAt - pressedAt < shortest;
  pressedAt = null;
  key.classList.remove("is-down");
  if (tooShort) {
    hint.textContent = "Hold it a little longer";
    show(previous);
    return;
  }
  hint.textContent = resting;
  pending = setTimeout(() => {
    previous = sentences[turn++ % sentences.length];
    show(previous);
  }, resultDelay);
}

// The visitor takes over. From here on, screen readers hear each new sentence.
function takeOver() {
  clearTimeout(introduction);
  words.setAttribute("aria-live", "polite");
}

// One press without anyone holding the key: once on arrival, and for assistive
// technology that can only activate a button.
function playOnce() {
  press();
  introduction = setTimeout(release, 2100);
}

key.addEventListener("pointerdown", (event) => {
  if (event.button !== 0) return;
  key.setPointerCapture(event.pointerId);
  takeOver();
  press();
});
for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) {
  key.addEventListener(name, release);
}
key.addEventListener("contextmenu", (event) => event.preventDefault());

const holds = (event) =>
  event.code === "AltRight" ||
  (event.target === key && (event.code === "Space" || event.code === "Enter"));
addEventListener("keydown", (event) => {
  if (!holds(event)) return;
  event.preventDefault();
  if (event.repeat) return;
  takeOver();
  press();
});
addEventListener("keyup", (event) => {
  if (!holds(event)) return;
  event.preventDefault();
  release();
});
// A click that no pointer or key made comes from assistive technology.
key.addEventListener("click", (event) => {
  if (event.detail !== 0 || pressedAt !== null || performance.now() - releasedAt < 100) return;
  takeOver();
  playOnce();
});
addEventListener("blur", release);

hint.textContent = resting;
if (!calm.matches) introduction = setTimeout(playOnce, 1200);

// ----------------------------------------------------------- The menu bar clock

const clock = document.getElementById("clock");
function tick() {
  const now = new Date();
  clock.textContent = now.toLocaleTimeString("en", { hour: "numeric", minute: "2-digit" });
  setTimeout(tick, 60_000 - (now % 60_000));
}
tick();

// ------------------------------------------------------------------- Copying

const copy = document.getElementById("copy");
const command = document.getElementById("command");
let copied = 0;
copy.hidden = !navigator.clipboard;
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(command.textContent);
    copy.textContent = "Copied";
  } catch {
    getSelection().selectAllChildren(command);
    copy.textContent = "Press ⌘C";
  }
  clearTimeout(copied);
  copied = setTimeout(() => (copy.textContent = "Copy command"), 2500);
});
