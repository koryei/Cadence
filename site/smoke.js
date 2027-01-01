// Smoke in the brand's colours: a band that rises and clears, and the same smoke streaming
// sideways to fill letters.

const common = `
precision highp float;
uniform vec2 size;
uniform float time, rise;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
  float v = 0., a = .5;
  for (int i = 0; i < 5; i++) { v += a * noise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; }
  return v;
}

const vec3 blue = vec3(31., 75., 255.) / 255.;
const vec3 cream = vec3(255., 240., 220.) / 255.;
const vec3 orange = vec3(255., 143., 43.) / 255.;
const vec3 red = vec3(232., 56., 44.) / 255.;
const vec3 ember = vec3(110., 20., 34.) / 255.;
`;

// The sweep: a band of smoke with a blue leading edge and nothing behind it.
export const sweep = common + `
void main() {
  vec2 uv = gl_FragCoord.xy / size;
  vec2 p = vec2(uv.x, uv.y * size.y / size.x) * 2.2;
  // Noise folded through itself twice gives the curls of smoke.
  vec2 q = vec2(fbm(p + vec2(0., -time * .45)), fbm(p + vec2(5.2, -time * .32)));
  vec2 r = vec2(fbm(p + 2.6 * q + vec2(1.7, -time * .55)), fbm(p + 2.6 * q + vec2(8.3, time * .16)));
  float billow = fbm(p + 2.4 * r);

  // How far below the rising front this point is. The order of colours follows the front.
  float front = mix(-1., 3.1, rise);
  float d = front - uv.y + (billow - .5) * 1.15 + (r.x - .5) * .35;

  vec3 c = blue;
  c = mix(c, cream, smoothstep(.10, .24, d));
  c = mix(c, orange, smoothstep(.28, .46, d));
  c = mix(c, red, smoothstep(.48, .70, d));
  c += (billow - .5) * .24;

  float alpha = smoothstep(-.10, .14, d) * (1. - smoothstep(.72, 1.25, d + (r.y - .5) * .5));
  gl_FragColor = vec4(c * alpha, alpha);
}`;

// Inside the letters the same smoke streams sideways, in colours that show on cream.
export const letters = common + `
void main() {
  vec2 uv = gl_FragCoord.xy / size;
  vec2 p = vec2(uv.x * size.x / size.y * .42 + time * .55, uv.y * 1.3);
  vec2 q = vec2(fbm(p + vec2(0., time * .12)), fbm(p + vec2(5.2, -time * .1)));
  float v = fbm(p + 1.9 * q);
  float w = fbm(p * 1.4 + 2.2 * q + vec2(time * .25, 3.1));

  vec3 c = blue;
  c = mix(c, ember, smoothstep(.34, .46, v));
  c = mix(c, red, smoothstep(.44, .54, v));
  c = mix(c, orange, smoothstep(.54, .66, v));
  c = mix(c, blue, smoothstep(.56, .70, w));
  gl_FragColor = vec4(c, 1.);
}`;

export function createSmoke(canvas, fragment, sharpness, settings = {}) {
  const gl = canvas.getContext("webgl", { premultipliedAlpha: true });
  if (!gl) return null;
  // A browser may take the graphics away, for one when the computer wakes. Without this
  // the canvas would be left as a white box over the words.
  canvas.addEventListener("webglcontextlost", () => (canvas.style.visibility = "hidden"));
  const program = gl.createProgram();
  for (const [kind, code] of [[gl.VERTEX_SHADER, "attribute vec2 a; void main() { gl_Position = vec4(a, 0., 1.); }"],
    [gl.FRAGMENT_SHADER, fragment]]) {
    const part = gl.createShader(kind);
    gl.shaderSource(part, code);
    gl.compileShader(part);
    gl.attachShader(program, part);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
  const size = gl.getUniformLocation(program, "size");
  const clock = gl.getUniformLocation(program, "time");
  const rise = gl.getUniformLocation(program, "rise");
  for (const [name, value] of Object.entries(settings)) gl.uniform1f(gl.getUniformLocation(program, name), value);
  return (time, amount = 0) => {
    const scale = Math.min(devicePixelRatio, 2) * sharpness;
    const width = Math.round(canvas.clientWidth * scale), height = Math.round(canvas.clientHeight * scale);
    if (!width || !height) return;
    if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
    gl.viewport(0, 0, width, height);
    gl.uniform2f(size, width, height);
    gl.uniform1f(clock, time);
    gl.uniform1f(rise, amount);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

// On the landing page the letters sit on ink, and there are fewer of them. The colours
// are packed tighter, with cream and orange in front so the words stay easy to read.
export const lettersOnInk = letters
  .replace("size.x / size.y * .42 + time * .55, uv.y * 1.3", "size.x / size.y * 1.15 + time * .6, uv.y * 2.1")
  .replace("vec3 c = blue;", "vec3 c = orange;")
  .replace("c = mix(c, ember,", "c = mix(c, cream,")
  .replace("c = mix(c, blue, smoothstep(.56, .70, w));", "c = mix(c, blue, smoothstep(.64, .76, w));");

// A button is a small chamber of smoke. It pours in from every side and curls towards the
// middle without stopping; pointing at the button makes it pour harder and fill it. `light`
// picks colours that keep the label readable on a cream or an ink button.
const button = common + `
uniform float light;

// One layer of smoke whose curls travel inwards: the picture is slowly drawn smaller, which
// carries every curl from the edge towards the middle.
vec2 layer(vec2 middle, float age) {
  vec2 p = middle * (1. + age * 1.5) * 1.8;
  vec2 q = vec2(fbm(p + vec2(0., time * .18)), fbm(p + vec2(5.2, 1.3 - time * .15)));
  vec2 r = vec2(fbm(p + 2.6 * q + vec2(1.7, time * .22)), fbm(p + 2.6 * q + vec2(8.3, -time * .2)));
  return vec2(fbm(p + 2.4 * r), r.y);
}

void main() {
  vec2 at = gl_FragCoord.xy / size.y;
  float wide = size.x / size.y;
  // Measured from the middle, with the width squeezed so all four sides are alike.
  vec2 middle = (at - vec2(wide, 1.) * .5) * vec2(.55, 1.);

  // Two layers half a beat apart hand over to each other, so the flow has no seam.
  float age = fract(time * (.22 + rise * .12));
  float other = fract(age + .5);
  vec2 smoke = mix(layer(middle, other), layer(middle, age), 1. - abs(2. * age - 1.));
  float billow = smoke.x;

  // 0 at the edge of the button, 1 in its middle.
  vec2 n = abs(gl_FragCoord.xy / size - .5) * 2.;
  float inward = 1. - max(n.x * n.x * n.x * n.x, n.y * n.y);
  float front = mix(.52, 1.7, rise);
  float d = front - inward * .9 + (billow - .5) * 2.6;

  // From the leading edge back to the source. On ink the colours run deep, for cream words.
  vec3 deep = mix(blue, red, smoothstep(.25, .65, d));
  deep = mix(deep, ember, smoothstep(.70, 1.20, d));
  deep = mix(deep, orange, smoothstep(.56, .74, smoke.y) * .85);
  deep = mix(deep, blue, smoothstep(.52, .70, billow) * .7);
  // On cream they stay warm and light, for ink words.
  vec3 pale = mix(blue * .5 + cream * .5, orange, smoothstep(.15, .50, d));
  pale = mix(pale, red * .38 + orange * .62, smoothstep(.85, 1.35, d));
  pale = mix(pale, cream, smoothstep(.54, .72, smoke.y));
  pale = mix(pale, blue * .5 + cream * .5, smoothstep(.54, .68, billow) * .8);

  vec3 c = mix(deep, pale, light) + (billow - .5) * .25;
  float alpha = smoothstep(-.1, .55, d);
  gl_FragColor = vec4(c * alpha, alpha);
}`;

const calmMotion = matchMedia("(prefers-reduced-motion: reduce)");

/// Puts smoke in every button on the page that has a `.fill` to hold it.
export function smokeButtons() {
  for (const element of document.querySelectorAll(".button")) {
    const holder = element.querySelector(".fill");
    if (!holder) continue;
    const canvas = holder.appendChild(document.createElement("canvas"));
    const draw = createSmoke(canvas, button, 1, { light: element.classList.contains("primary") ? 1 : 0 });
    if (!draw) {
      canvas.remove();
      continue;
    }
    let level = 0, target = 0, last = 0;
    const frame = (now) => {
      // Ease towards the target. Rising is a little slower than draining.
      const passed = Math.min(100, now - (last || now));
      last = now;
      level = calmMotion.matches ? target : level + (target - level) * (1 - Math.exp(-passed / (target ? 300 : 220)));
      draw(calmMotion.matches ? 9 : now / 1000, level);
      if (!calmMotion.matches) requestAnimationFrame(frame);
    };
    const set = (value) => () => {
      target = value;
      if (calmMotion.matches) requestAnimationFrame(frame);
    };
    element.addEventListener("pointerenter", set(1));
    element.addEventListener("pointerdown", set(1));
    for (const name of ["pointerleave", "pointercancel", "blur"]) element.addEventListener(name, set(0));
    element.addEventListener("focus", () => element.matches(":focus-visible") && set(1)());
    requestAnimationFrame(frame);
  }
}
