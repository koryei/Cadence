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

export function createSmoke(canvas, fragment, sharpness) {
  const gl = canvas.getContext("webgl", { premultipliedAlpha: true });
  if (!gl) return null;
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
