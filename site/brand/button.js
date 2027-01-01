// Each button's light follows the pointer, and drifts back when it leaves.
for (const button of document.querySelectorAll(".button")) {
  button.addEventListener("pointermove", (event) => {
    const box = button.getBoundingClientRect();
    button.style.setProperty("--at", `${((event.clientX - box.left) / box.width) * 100}%`);
  });
  button.addEventListener("pointerleave", () => button.style.removeProperty("--at"));
}
