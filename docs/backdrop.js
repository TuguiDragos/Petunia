// The light behind the pictures, in the colors of the one shown. It draws only when a color changes or the page moves.
(() => {
  // Two colors for each theme: the light and the edges.
  const THEMES = {
    discover: [[49, 46, 36], [8, 7, 6]],
    "video-up-next": [[28, 50, 52], [5, 8, 8]],
    lyrics: [[59, 41, 33], [9, 7, 6]],
    "up-next": [[62, 39, 39], [10, 6, 6]],
    video: [[55, 43, 33], [9, 7, 6]],
    "liked-music": [[59, 39, 51], [9, 6, 8]],
    library: [[46, 47, 38], [7, 7, 6]],
    playlist: [[35, 50, 41], [6, 8, 7]],
    artists: [[52, 45, 34], [8, 7, 6]],
    profile: [[45, 43, 63], [7, 7, 10]],
  };
  // A new color spreads in rings. Each ring starts this many seconds after the one inside it.
  const RINGS = 12;
  const BEHIND = 0.085;
  // How long the color behind the picture takes to change, in seconds.
  const EASES = 0.9;
  const root = document.documentElement;
  const stage = document.querySelector(".book-stage");
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");

  const holder = document.createElement("div");
  holder.className = "backdrop";
  holder.setAttribute("aria-hidden", "true");
  const canvas = document.createElement("canvas");
  holder.append(canvas);
  const gl = canvas.getContext("webgl", {
    alpha: false,
    antialias: false,
    depth: false,
    failIfMajorPerformanceCaveat: true,
    powerPreference: "low-power",
    preserveDrawingBuffer: true,
  });
  if (!gl) return;

  const VERTEX = "attribute vec2 at; void main() { gl_Position = vec4(at, 0.0, 1.0); }";
  const FRAGMENT = `
    precision highp float;
    uniform vec2 spot, reach;
    uniform float tall, lift, ratio;
    uniform vec3 rings[${RINGS}];
    void main() {
      // Counted from the top of the window, not of the canvas.
      vec2 dots = floor(vec2(gl_FragCoord.x, tall - gl_FragCoord.y - lift));
      vec2 here = (dots + 0.5) / ratio;
      // The rings, blended softly. The last one reaches the corners.
      float along = min(1.0, length((here - spot) / reach)) * ${(RINGS - 1).toFixed(1)};
      vec3 light = vec3(0.0);
      float all = 0.0;
      for (int i = 0; i < ${RINGS}; i += 1) {
        float t = abs(along - float(i));
        float w = t < 1.0 ? (4.0 - 6.0 * t * t + 3.0 * t * t * t) / 6.0 : t < 2.0 ? (2.0 - t) * (2.0 - t) * (2.0 - t) / 6.0 : 0.0;
        light += rings[i] * w;
        all += w;
      }
      // A little noise, so the dark colors show no stripes.
      float noise = fract(52.9829189 * fract(0.06711056 * dots.x + 0.00583715 * dots.y)) - 0.5;
      gl_FragColor = vec4((light / all + noise) / 255.0, 1.0);
    }`;
  const program = gl.createProgram();
  for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const at = gl.getAttribLocation(program, "at");
  gl.enableVertexAttribArray(at);
  gl.vertexAttribPointer(at, 2, gl.FLOAT, false, 0, 0);
  const uniform = Object.fromEntries(["spot", "reach", "tall", "lift", "ratio", "rings"]
    .map((name) => [name, gl.getUniformLocation(program, name)]));

  const wanted = () => THEMES[root.dataset.theme].flat();
  const aim = wanted();
  const pace = aim.map(() => 0);
  const rings = Array.from({ length: RINGS }, wanted);
  const spread = (seconds) => {
    const goal = wanted();
    const pull = (2 * Math.PI) / EASES;
    for (let left = Math.min(seconds, 0.5); left > 0; left -= 0.008) {
      const dt = Math.min(left, 0.008);
      const share = 1 - Math.exp(-dt / BEHIND);
      const decay = Math.exp(-pull * dt);
      for (let k = 0; k < goal.length; k += 1) {
        const offset = aim[k] - goal[k];
        const push = pace[k] + pull * offset;
        aim[k] = goal[k] + (offset + push * dt) * decay;
        pace[k] = (pace[k] - pull * push * dt) * decay;
      }
      for (let i = RINGS - 1; i >= 0; i -= 1) {
        const inner = i ? rings[i - 1] : aim;
        for (let k = 0; k < goal.length; k += 1) rings[i][k] += (inner[k] - rings[i][k]) * share;
      }
    }
    const all = [aim, ...rings];
    const moving = !reduceMotion.matches && all.some((ring) => ring.some((v, k) => Math.abs(goal[k] - v) > 0.3));
    if (!moving) all.forEach((ring) => goal.forEach((v, k) => { ring[k] = v; }));
    return moving;
  };

  let size = [0, 0];
  const draw = () => {
    // The light sits behind the picture. When the picture is out of view, it stays near the edge.
    const { left, top, width, height } = stage.getBoundingClientRect();
    const [middle, room] = [size[1] / 2, size[1] * 0.26];
    gl.uniform2f(uniform.spot, left + width / 2, middle + room * Math.tanh((top + height / 2 - middle) / room));
    gl.uniform2f(uniform.reach, height * 0.77 + Math.max(size[0] * 0.42, 260), height / 2 + Math.max(size[1] * 0.42, 260));
    gl.uniform3fv(uniform.rings, rings.flatMap(([a, b, c, d, e, f], i) => {
      const out = i / (RINGS - 1);
      const far = out * out * (3 - 2 * out);
      return [a + (d - a) * far, b + (e - b) * far, c + (f - c) * far];
    }));
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
  const fit = () => {
    const ratio = devicePixelRatio;
    const above = -canvas.offsetTop;
    size = [canvas.clientWidth, canvas.clientHeight - above];
    if (!size[0]) return;
    canvas.width = Math.round(size[0] * ratio);
    canvas.height = Math.round(above * ratio) + Math.round(size[1] * ratio);
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.uniform1f(uniform.tall, canvas.height);
    gl.uniform1f(uniform.lift, Math.round(above * ratio));
    gl.uniform1f(uniform.ratio, ratio);
    draw();
  };

  let last = 0;
  let frame = 0;
  let lost = false;
  const step = (now) => {
    const moving = spread(Math.max(0, (now - last) / 1000));
    last = now;
    draw();
    frame = moving ? requestAnimationFrame(step) : 0;
  };
  const soon = () => {
    if (frame || lost) return;
    last = performance.now();
    frame = requestAnimationFrame(step);
  };

  document.body.prepend(holder);
  fit();
  root.classList.add("drawn");
  new ResizeObserver(fit).observe(canvas);
  const watchRatio = () => matchMedia(`(resolution: ${devicePixelRatio}dppx)`)
    .addEventListener("change", () => { fit(); watchRatio(); }, { once: true });
  watchRatio();
  // The light follows the picture while you scroll.
  addEventListener("scroll", soon, { passive: true });
  document.addEventListener("petunia:theme", soon);
  canvas.addEventListener("webglcontextlost", () => {
    lost = true;
    root.classList.remove("drawn");
    holder.remove();
  });
})();
