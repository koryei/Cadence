// The liquid metal behind the page: one shader, drawn with the five brand colours.
// Black covers most of it. Each fold of the liquid catches the light once, going
// blue, cream, orange, red and back to black.

const shader = `
precision highp float;
uniform vec2 size;      // of the canvas, in pixels
uniform vec2 source;    // where the voice comes from, in the same pixels
uniform float time;     // seconds of flow
uniform float voice;    // 0 when silent, 1 when loud
uniform float poster;   // 1 for the tall brand sheet, 0 for the page
uniform float portrait; // 1 when the page is taller than it is wide
uniform float calmFloor; // how much of the liquid shows inside the boxes around text
uniform vec4 calm[5];   // boxes around text (left, top, right, bottom), kept black

const vec3 ink = vec3(7., 8., 15.) / 255.;
const vec3 blue = vec3(31., 75., 255.) / 255.;
const vec3 cream = vec3(255., 240., 220.) / 255.;
const vec3 orange = vec3(255., 143., 43.) / 255.;
const vec3 red = vec3(232., 56., 44.) / 255.;

float wave(vec2 p, float t) {
  return sin(p.x * 1.7 + sin(p.y * 1.3 + t * .31) * 1.4 + t * .23)
       + sin(p.y * 1.9 - p.x * .8 + sin(p.x * 1.1 - t * .27) * 1.2) * .8;
}

vec3 metal(float t) {
  // The bright edge is crisp on the blue side and trails off on the red side.
  vec3 c = mix(ink, blue, smoothstep(.30, .43, t));
  c = mix(c, cream, smoothstep(.44, .50, t));
  c = mix(c, orange, smoothstep(.52, .62, t));
  c = mix(c, red, smoothstep(.62, .76, t));
  return mix(c, ink, smoothstep(.76, .97, t));
}

void main() {
  vec2 at = vec2(gl_FragCoord.x, size.y - gl_FragCoord.y);
  // A phone is mostly height, so the folds are measured against a shorter ruler: the
  // same liquid then shows two or three of its colours down the page instead of a
  // single slow slope, which reads as black.
  float unit = poster > .5 ? size.x * .62
    : portrait > .5 ? max(size.y * .40, size.x * .36)
    : max(size.y * .62, size.x * .36);
  vec2 p = at / unit;

  float away = distance(at, source) / unit;
  float ripple = voice * exp(-away * 1.1);
  p += ripple * .16 * vec2(sin(away * 9. - time * 7.), cos(away * 8. - time * 6.));

  vec2 q = p + .42 * vec2(wave(p * .8 + 3.1, time), wave(p.yx * .7 + 7.7, time * .8));
  // The page is wide, so its folds lean and bend more. Level ones would look like stripes.
  float folds = poster > .5
    ? p.y * .55 + .34 * wave(q * .72, time * .6)
    : portrait > .5
      ? p.y * .52 + p.x * .18 + .42 * wave(q * .8, time * .6)
      : p.y * .34 + p.x * .26 + .44 * wave(q * .8, time * .6);
  folds += ripple * .22;
  float t = fract(folds * .92 + time * .012);

  // Some folds are sharp and some lie out of focus.
  float focus = .5 + .5 * sin(q.x * 1.3 + q.y * .9 + 1.);
  vec3 c = metal(t);
  c = mix(c, (metal(t - .05) + metal(t + .05) + metal(t - .1) + metal(t + .1)) * .25, focus * .8);

  float light = smoothstep(-1.15, .1, sin(q.x * .9 - q.y * .6 + 2.2) + ripple * .8);
  vec2 s = at / size;
  if (poster > .5) {
    light *= smoothstep(.06, .26, s.y) * smoothstep(1., .72, s.y);
  } else {
    // Fades to black around the text, however the page is laid out.
    // Adding up the boxes this way melts them into one round shape, which is never
    // closer to the text than the nearest box.
    // A phone has no room beside the words, so the boxes are only dimmed there:
    // calmFloor is the share of the liquid left showing under the text.
    float reach = min(size.y * .17, size.x * .12);
    float near = 0.;
    for (int i = 0; i < 5; i++) {
      vec2 outside = max(max(calm[i].xy - at, at - calm[i].zw), 0.);
      near += exp(-length(outside) / reach * 2.5);
    }
    float gap = -log(max(near, 1e-6)) / 2.5;
    light = (.55 + .45 * light) * smoothstep(0., 1., gap
      + .16 * (sin(at.y / unit * 7. + time * .4) * sin(at.x / unit * 5. - time * .3) - 1.));
    light = mix(calmFloor, 1., light);
  }
  c = mix(ink, c, light);

  // A little noise, so dark slopes do not show bands.
  float grain = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - .5;
  gl_FragColor = vec4(c + grain / 160., 1.);
}`;

/// Returns null where WebGL is missing. The still picture behind the canvas stays.
export function createLiquid(canvas) {
  const gl = canvas.getContext("webgl", { antialias: false, powerPreference: "low-power" });
  if (!gl) return null;
  const program = gl.createProgram();
  const parts = [
    [gl.VERTEX_SHADER, "attribute vec2 p; void main() { gl_Position = vec4(p, 0., 1.); }"],
    [gl.FRAGMENT_SHADER, shader],
  ];
  for (const [kind, code] of parts) {
    const part = gl.createShader(kind);
    gl.shaderSource(part, code);
    gl.compileShader(part);
    gl.attachShader(program, part);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  // One triangle that covers the whole canvas.
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.bindAttribLocation(program, 0, "p");
  gl.vertexAttribPointer(gl.getAttribLocation(program, "p"), 2, gl.FLOAT, false, 0, 0);
  const input = (name) => gl.getUniformLocation(program, name);
  const inputs = Object.fromEntries(
    ["size", "source", "time", "voice", "poster", "portrait", "calmFloor", "calm"]
      .map((name) => [name, input(name)]));

  return {
    /// `scale` is canvas pixels per CSS pixel. The picture is soft, so 1 is plenty.
    draw({ time, voice = 0, source = [0, 0], poster = 0, portrait = 0, calmFloor = 0,
      calm = [], scale = 1 }) {
      const width = Math.round(canvas.clientWidth * scale);
      const height = Math.round(canvas.clientHeight * scale);
      if (canvas.width !== width || canvas.height !== height) {
        canvas.width = width;
        canvas.height = height;
      }
      gl.viewport(0, 0, width, height);
      gl.uniform2f(inputs.size, width, height);
      gl.uniform2f(inputs.source, source[0] * scale, source[1] * scale);
      gl.uniform1f(inputs.time, time);
      gl.uniform1f(inputs.voice, voice);
      gl.uniform1f(inputs.poster, poster);
      gl.uniform1f(inputs.portrait, portrait);
      gl.uniform1f(inputs.calmFloor, calmFloor);
      // Unused boxes sit far outside the picture.
      const boxes = [0, 1, 2, 3, 4].flatMap((i) => calm[i] ?? [-1e5, -1e5, -1e5, -1e5]);
      gl.uniform4fv(inputs.calm, boxes.map((value) => value * scale));
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
  };
}

/// Runs `work` after the page has been painted, so that setting up the graphics never
/// holds back the words and buttons.
export function afterFirstPaint(work) {
  requestAnimationFrame(() => setTimeout(work, 0));
}
