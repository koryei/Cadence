// The download page: starts the download, and plays the three steps that follow it.

import { createLiquid, afterFirstPaint } from "../liquid.js?v=dev";

const find = (selector) => document.querySelector(selector);
const still = matchMedia("(prefers-reduced-motion: reduce)");

// ---------------------------------------------------------------- The download

// Only for people who came from the button. Opening or reloading this page later
// should not download anything again.
if (location.hash === "#start") {
  history.replaceState(null, "", location.pathname);
  const link = find("#file");
  find("#status").replaceChildren("Your download has started. If it hasn’t, ", link, ".");
  link.textContent = "download it here";
  link.click();
}

// ------------------------------------------------------------------- The scene

// Every frame is worked out from the time alone, so that a click on a step can jump
// anywhere. Times are in seconds.
const steps = [{ from: 0, to: 3.2 }, { from: 3.2, to: 7.6 }, { from: 7.6, to: 16.4 }];
const end = steps.at(-1).to;
// A moment that explains each step on its own, for people who asked for less motion.
const stills = [1.5, 5.6, 12.6];

/// From 0 to 1 between two times: gathers, travels and settles.
function ease(time, from, to) {
  const part = Math.min(1, Math.max(0, (time - from) / (to - from)));
  return part ** 3 * (part * (part * 6 - 15) + 10);
}
const mix = (from, to, part) => from + (to - from) * part;

const pieces = Object.fromEntries(
  ["disk", "folder-window", "folder", "app-icon", "blocked", "done", "privacy", "allow", "ready", "pointer"]
    .map((id) => [id, document.getElementById(id)]));

/// Shows a piece, moved by `x` and `y` and scaled around `center`.
function put(id, { shown = 1, scale = 1, x = 0, y = 0, center = [320, 180] }) {
  const piece = pieces[id];
  piece.style.opacity = shown;
  piece.style.visibility = shown > 0.001 ? "visible" : "hidden";
  const [a, b] = center;
  piece.setAttribute("transform", `translate(${a + x} ${b + y}) scale(${scale}) translate(${-a} ${-b})`);
}

/// 1 normally, a little less at the moment of a click.
const press = (time, at) => 1 - 0.06 * ease(time, at - 0.12, at) * (1 - ease(time, at, at + 0.25));

// Where the pointer goes: time, x and y. It rests between two equal places.
const path = [
  [0, 470, 320], [1.1, 326, 166], [2.0, 326, 166],
  [3.5, 480, 300], [4.4, 214, 182], [4.7, 214, 182], [6.3, 434, 182], [6.8, 434, 182],
  [7.9, 500, 320], [9.0, 330, 236], [9.6, 330, 236],
  [10.6, 380, 330], [12.0, 492, 264], [12.8, 492, 264], [14.2, 560, 350], [end, 560, 350],
];
function pointerAt(time) {
  const next = Math.max(1, path.findIndex(([at]) => at > time));
  const [a, b] = [path[next - 1], path[next] ?? path.at(-1)];
  const part = ease(time, a[0], b[0]);
  // A slight arc, as a hand would draw it.
  const bend = Math.sin(part * Math.PI) * Math.hypot(b[1] - a[1], b[2] - a[2]) * 0.08;
  return [mix(a[1], b[1], part), mix(a[2], b[2], part) - bend];
}

function show(time) {
  // 1. A double click on the disk image opens it.
  const opened = ease(time, 1.7, 2.6);
  put("disk", { shown: ease(time, 0, 0.5) * (1 - ease(time, 1.7, 2.1)), center: [320, 160],
    scale: press(time, 1.3) * press(time, 1.6) * mix(1, 1.15, opened) });

  // 2. The app goes into the folder.
  const windowGone = ease(time, 7.3, 7.9);
  const inside = ease(time, 6.5, 7.0);
  put("folder-window", { shown: opened * (1 - windowGone), scale: mix(0.6, 1, opened) });
  put("folder", { center: [430, 176],
    scale: 1 + 0.12 * ease(time, 5.7, 6.3) * (1 - ease(time, 6.6, 7.2)) });
  const [x, y] = pointerAt(time);
  const isDragging = time > 4.6;
  put("app-icon", {
    // A copy travels, and the original stays in the window.
    shown: ease(time, 4.55, 4.75) * 0.92 * (1 - inside), center: [210, 176],
    scale: (1 + 0.05 * ease(time, 4.5, 4.8)) * mix(1, 0.35, inside),
    x: isDragging ? Math.min(220, x - 214) : 0, y: isDragging ? y - 182 : 0 });

  // 3. macOS blocks it once, and System Settings lets it through.
  const blocked = ease(time, 7.8, 8.6);
  const dismissed = ease(time, 9.5, 10.0);
  put("blocked", { shown: blocked * (1 - dismissed), scale: mix(0.92, 1, blocked) * mix(1, 0.97, dismissed) });
  put("done", { center: [320, 231], scale: press(time, 9.35) });
  const settings = ease(time, 10.0, 10.9);
  const allowed = ease(time, 12.9, 13.5);
  put("privacy", { shown: settings * (1 - allowed), y: mix(24, 0, settings), scale: mix(1, 0.97, allowed) });
  put("allow", { center: [486, 260], scale: press(time, 12.6) });
  const ready = ease(time, 13.3, 14.3);
  put("ready", { shown: ready * (1 - ease(time, end - 0.5, end)), scale: mix(0.85, 1, ready) });

  put("pointer", { x, y, center: [0, 0], shown: ease(time, 0.2, 0.7) * (1 - ease(time, 13.0, 13.6)) });
}

const buttons = [...document.querySelectorAll(".steps button")];
const bars = buttons.map((button) => button.querySelector("i"));
let current = -1;
function mark(time) {
  const now = steps.findIndex(({ to }) => time < to);
  steps.forEach(({ from, to }, index) => {
    const part = still.matches ? 0 : Math.min(1, Math.max(0, (time - from) / (to - from)));
    bars[index].style.transform = `scaleX(${index === now ? part : 0})`;
  });
  if (now === current) return;
  current = now;
  buttons.forEach((button, index) => {
    if (index === now) button.setAttribute("aria-current", "step");
    else button.removeAttribute("aria-current");
  });
}

// ----------------------------------------------------------------- Keeping time

const canvas = find("#liquid");
let liquid = null; // made once the page is on screen
let painted = 0;
afterFirstPaint(() => {
  liquid = createLiquid(canvas);
  wake();
});
canvas.addEventListener("webglcontextlost", (event) => {
  event.preventDefault();
  liquid = null;
  canvas.style.visibility = "hidden";
});
canvas.addEventListener("webglcontextrestored", () => {
  liquid = createLiquid(canvas);
  canvas.style.visibility = "";
});

let sceneTime = still.matches ? stills[0] : 0;
let flow = 112;
let calm = [];
let last = 0;
let frame = 0;

function measure() {
  const page = document.body.getBoundingClientRect();
  const box = (selector) => find(selector).getBoundingClientRect();
  calm = page.width <= 860
    ? [[-1e4, -1e4, 1e4, 1e4]]
    : [".logo", ".intro", "#scene", ".steps", "footer"].map((selector) => {
      const part = box(selector);
      // The last line is centred in a box as wide as the page.
      const inset = selector === "footer" ? page.width * 0.3 : -8;
      return [part.left + inset, part.top - page.top - 4, part.right - inset, part.bottom - page.top + 4];
    });
}
function draw(now) {
  frame = 0;
  const elapsed = Math.min(0.05, Math.max(0, (now - last) / 1000));
  last = now;
  if (!still.matches) {
    sceneTime = (sceneTime + elapsed) % end;
    flow += elapsed * 0.5;
  }
  show(sceneTime);
  mark(sceneTime);
  if (liquid && (still.matches || now - painted > 30)) {
    painted = now;
    liquid.draw({ time: flow, calm, scale: 0.6 });
    canvas.classList.add("ready");
  }
  if (!still.matches) wake();
}
function wake() {
  if (!frame) frame = requestAnimationFrame(draw);
}
buttons.forEach((button, index) => button.addEventListener("click", () => {
  sceneTime = still.matches ? stills[index] : steps[index].from + 0.01;
  wake();
}));
new ResizeObserver(() => {
  measure();
  wake();
}).observe(find("main"));
still.addEventListener("change", wake);

// --------------------------------------------------------------------- Copying

const copy = find("#copy");
let reset = 0;
copy.hidden = !navigator.clipboard;
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(find("#command").textContent);
    copy.textContent = "Copied";
  } catch {
    getSelection().selectAllChildren(find("#command"));
    copy.textContent = "Press ⌘C";
  }
  clearTimeout(reset);
  reset = setTimeout(() => (copy.textContent = "Copy"), 2500);
});
