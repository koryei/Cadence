// The liquid metal behind the page: one shader, drawn with the five brand colours.
// Black covers most of it. Each fold of the liquid catches the light once, going
// blue, cream, orange, red and back to black.

const shader = `
precision highp float;
uniform vec2 size;      // of the canvas, in pixels
uniform vec2 source;    // where the voice comes from, in the same pixels
uniform float time;     // seconds of flow
uniform float voice;    // 0 when silent, 1 when loud
uniform float layout;   // 0: wide page, 1: narrow page, 2: poster
uniform float edge;     // wide page: where the text ends, as a share of the width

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
  // The wide page shows the liquid on its right half, at a scale set by the height.
  float unit = layout < .5 ? size.y * .46 : size.x * .62;
  vec2 p = (at - vec2(layout < .5 ? size.x * .46 : 0., 0.)) / unit;

  float away = distance(at, source) / unit;
  float ripple = voice * exp(-away * 1.1);
  p += ripple * .16 * vec2(sin(away * 9. - time * 7.), cos(away * 8. - time * 6.));

  vec2 q = p + .42 * vec2(wave(p * .8 + 3.1, time), wave(p.yx * .7 + 7.7, time * .8));
  float folds = p.y * .55 + .34 * wave(q * .72, time * .6) + ripple * .22;
  float t = fract(folds * .92 + time * .012);

  // Some folds are sharp and some lie out of focus.
  float focus = .5 + .5 * sin(q.x * 1.3 + q.y * .9 + 1.);
  vec3 c = metal(t);
  c = mix(c, (metal(t - .05) + metal(t + .05) + metal(t - .1) + metal(t + .1)) * .25, focus * .8);

  float light = smoothstep(-1.15, .1, sin(q.x * .9 - q.y * .6 + 2.2) + ripple * .8);
  vec2 s = at / size;
  if (layout < .5) light *= smoothstep(edge + .02, edge + .19, s.x + .03 * sin(s.y * 6. + time * .2)) * smoothstep(.94, .70, s.y);
  else if (layout < 1.5) light *= smoothstep(.27, .37, s.y) * smoothstep(.565, .46, s.y);
  else light *= smoothstep(.06, .26, s.y) * smoothstep(1., .72, s.y);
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
    ["size", "source", "time", "voice", "layout", "edge"].map((name) => [name, input(name)]));

  return {
    /// `scale` is canvas pixels per CSS pixel. The picture is soft, so 1 is plenty.
    draw({ time, voice = 0, source = [0, 0], layout = 0, edge = 0.5, scale = 1 }) {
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
      gl.uniform1f(inputs.layout, layout);
      gl.uniform1f(inputs.edge, edge);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
  };
}
