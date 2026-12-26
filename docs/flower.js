// The flower turns under the mouse, and spins after a copy or a download.
(() => {
  const flower = document.querySelector(".flower");
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
  // Only the petals turn. The label stays still.
  const petals = flower.querySelector(".flower-petals");

  let angle = 0;
  let speed = 0;
  let target = 0;
  let frame = 0;
  let last = 0;
  const PLAYS = 200;   // degrees a second, like a record
  const PUSH = 640;
  const step = (now) => {
    const dt = Math.min(0.05, Math.max(0, (now - last) / 1000));
    last = now;
    speed += (target - speed) * (1 - Math.exp(-dt * (target > speed ? 3 : 1.5)));
    angle += speed * dt;
    petals.setAttribute("transform", `rotate(${(angle % 360).toFixed(2)})`);
    frame = target || speed > 2 ? requestAnimationFrame(step) : 0;
  };
  const turn = () => {
    if (frame || reduceMotion.matches) return;
    last = performance.now();
    frame = requestAnimationFrame(step);
  };

  const place = flower.closest("a") || flower;
  place.addEventListener("pointerenter", (event) => {
    if (event.pointerType !== "mouse") return;
    target = PLAYS;
    turn();
  });
  place.addEventListener("pointerleave", () => { target = 0; });
  document.addEventListener("petunia:cheer", () => {
    if (reduceMotion.matches) return;
    speed = Math.max(speed, PUSH);
    turn();
  });
})();
