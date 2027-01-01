// Builds each button's layers of light and moves them. The light trails the pointer by a
// tenth of a second, waits a moment after the pointer leaves, then glides back to rest.

const calm = matchMedia("(prefers-reduced-motion: reduce)");

function layer(parent, className, before = true) {
  const element = document.createElement("span");
  element.className = className;
  element.setAttribute("aria-hidden", "true");
  if (before) parent.prepend(element);
  else parent.append(element);
  return element;
}

const rim = (button, side) => {
  const glow = layer(button, `glow ${side}`);
  for (const name of ["bloom", "close", "hair"]) {
    const part = layer(glow, name, false);
    part.appendChild(document.createElement("b"));
  }
  return glow;
};

for (const button of document.querySelectorAll(".button")) {
  const primary = button.classList.contains("primary");
  const face = layer(button, "face");
  const beam = layer(face, "beam", false);
  const right = primary ? rim(button, "right") : null;
  const left = primary ? rim(button, "left") : null;
  if (!primary) rim(button, "own");
  // A quiet button to the right of a main one catches some of its light.
  const neighbour = primary && button.nextElementSibling?.matches(".button") ? button.nextElementSibling : null;
  const spill = neighbour ? layer(neighbour, "spill", false) : null;

  let rest = 0, at = 0, target = 0, frame = 0, last = 0, leftAt = 0, glide = null;

  const show = () => {
    beam.style.transform = `translate3d(${at}px, 0, 0)`;
    if (!primary) return;
    right.style.opacity = Math.max(0, Math.min(1, at / rest));
    left.style.opacity = Math.max(0, Math.min(1, -at / rest));
    if (spill) spill.style.opacity = right.style.opacity;
  };
  const step = (now) => {
    frame = 0;
    const passed = Math.min(50, last ? now - last : 16);
    last = now;
    if (glide) {
      const done = Math.max(0, Math.min(1, (now - glide.from) / 600));
      at = glide.start + (rest - glide.start) * (1 - (1 - done) ** 3);
      if (done === 1) glide = null;
    } else {
      at += (target - at) * (1 - Math.exp(-passed / 45));
    }
    show();
    if (glide || Math.abs(target - at) > 0.2) frame = requestAnimationFrame(step);
    else last = 0;
  };
  const move = () => (frame ||= requestAnimationFrame(step));

  new ResizeObserver(() => {
    rest = primary ? button.offsetWidth / 2 - 6 : 0;
    at = target = rest;
    show();
  }).observe(button);

  button.addEventListener("pointermove", (event) => {
    if (calm.matches) return;
    clearTimeout(leftAt);
    glide = null;
    const box = button.getBoundingClientRect();
    target = event.clientX - box.left - box.width / 2;
    move();
  });
  button.addEventListener("pointerleave", () => {
    leftAt = setTimeout(() => {
      if (!primary) return;
      target = rest;
      glide = { from: performance.now(), start: at };
      move();
    }, 900);
  });
}
