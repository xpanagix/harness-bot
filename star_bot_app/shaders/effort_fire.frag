#version 460 core
#include <flutter/runtime_effect.glsl>

// Port of dsh-effort-slider's WebGL2 fire (BSD-3-Clause). The reference runs a
// three-pass ping-pong simulation; Flutter fragment shaders cannot own FBOs, so
// this is the same flame model collapsed into one pass: the feedback decay is
// replaced by an analytic smear between the lagging and current fronts, and the
// blur/composite tone map is folded into the output.

uniform vec2 uSize;
uniform float uTime;
uniform float uSlider;
uniform float uPrevSlider;
uniform float uElapsed;

out vec4 fragColor;

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 g = uv * vec2(72.0, 6.0);
  vec2 id = floor(g);
  vec2 cf = fract(g);
  float h = hash(id);
  vec2 ap = abs(cf - 0.5);
  float cell = smoothstep(0.34, 0.22, max(ap.x * 0.9, ap.y));
  float fadeMask = smoothstep(0.0, 0.03, uv.x);

  float intensity = smoothstep(0.0, 0.2, uSlider) *
      mix(0.08, 1.0, pow(uSlider, 0.55));
  float t = uTime;
  float cellDelay = h * 1.2;
  float cellAge = max(uElapsed - cellDelay, 0.0);
  float ignited = step(0.001, cellAge);
  float cellSpd = 0.85 + h * 0.30;
  float eased = 1.0 - pow(1.0 - clamp(cellAge / 2.5, 0.0, 1.0), 3.0);
  float dist = eased * uSlider * cellSpd * ignited;
  float cellOff = (h - 0.5) * 0.05;
  float front = max(uSlider - dist - cellOff, 0.02);
  float tail = max(uSlider - front, 0.001);

  float inZ = step(front - 0.003, uv.x) * step(uv.x, uSlider + 0.003);
  float dn = clamp(max(uSlider - uv.x, 0.0) / tail, 0.0, 1.0);
  float bright = pow(1.0 - dn, 0.65);
  bright = max(bright, 0.04 * ignited) * inZ;
  bright *= 1.0 - smoothstep(0.94, 1.05, dn);

  float es = mix(0.15, 0.5, min(uElapsed / 1.0, 1.0));
  float vy = abs(uv.y - 0.5) * 2.0;
  float vf = pow(max(1.0 - vy * vy * 0.45, 0.0), 0.75);
  float ts = mix(0.85, 1.0, min(uElapsed / 1.5, 1.0));

  float f1 = sin(uv.x * 30.0 + t * 15.0 * ts + h * 6.28);
  float f2 = sin(uv.x * 17.0 + t * 8.0 * ts + h * 3.14);
  float f3 = sin(uv.x * 52.0 + t * 25.0 * ts + h * 10.0);
  float flame = smoothstep(0.08, 0.92, (f1 + f2 * 0.5 + f3 * 0.25) * 0.35 + 0.5);

  float r1 = sin(dn * 16.0 - t * 5.0 * ts + h * 3.0);
  float r2 = sin(dn * 8.0 - t * 2.5 * ts + h * 5.0);
  float rhythm = smoothstep(-0.15, 0.55, r1) * (r2 * 0.5 + 0.5);
  rhythm = pow(max(rhythm, 0.0), 1.2);

  float avgSpd = dist / max(cellAge, 0.001);
  float age = max(cellAge - max(uSlider - uv.x, 0.0) / max(avgSpd, 0.001), 0.0);
  float flash = step(0.0, age) * exp(-age * 3.2);

  float sp = fract(t * (0.38 + h * 0.15) + h * 7.0);
  float sX = uSlider - sp * tail;
  float sY = 0.5 + sin(sp * 11.0 + h * 6.28) * 0.28;
  float spark = smoothstep(0.014, 0.0, abs(uv.x - sX)) *
      smoothstep(0.18, 0.0, abs(uv.y - sY)) *
      (1.0 - sp) * (1.0 - sp) * es;

  float energy = bright * vf * (flame * 0.42 + rhythm * 0.38) +
      flash * bright * vf * 0.55 +
      spark * 0.7 * inZ;
  energy *= es * intensity;

  float edgeBase = exp(-pow((uv.x - front) * 18.0, 2.0));
  float ef1 = sin(uv.x * 45.0 + t * 20.0 * ts + h * 6.28) * 0.5 + 0.5;
  float ef2 = sin(uv.x * 28.0 + t * 11.0 * ts + h * 3.14) * 0.5 + 0.5;
  float edge = edgeBase * (0.25 + ef1 * ef2 * 1.5) * 1.6 * intensity * es;

  float leadD = front - uv.x;
  float leadZone = smoothstep(0.07, 0.0, leadD) * step(0.0, leadD) * vf;
  float h2 = hash(id + vec2(99.0, 33.0));
  float leadF = sin(leadD * 100.0 + t * 20.0 * ts + h2 * 6.28) * 0.5 + 0.5;
  float leadSpark = leadZone * step(0.6, h2) * leadF * intensity * es * 0.5;

  float total = energy + edge + leadSpark;

  // Analytic afterimage: the reference feeds the previous frame back through a
  // 0.90 decay, which smears embers behind a front that is still advancing.
  float prevFront = max(uPrevSlider - 0.015, 0.0);
  float smear = smoothstep(prevFront - 0.02, prevFront + 0.005, uv.x) *
      (1.0 - smoothstep(uSlider - 0.01, uSlider + 0.01, uv.x));
  total += smear * 0.22 *
      (0.5 + 0.5 * sin(t * 9.0 + uv.x * 40.0 + h * 6.28)) * intensity;

  vec3 ember = vec3(0.28, 0.10, 0.58);
  vec3 wpur = vec3(0.62, 0.32, 1.0);
  vec3 wht = vec3(1.0, 0.94, 0.98);
  float temp = 1.0 - dn;
  vec3 tint = mix(ember, wpur, temp);
  tint = mix(tint, wht, pow(temp, 4.5));
  vec3 col = tint * total;

  float pulse = sin(t * 2.8) * 0.15 + 1.0;
  float core = exp(-pow((uv.x - uSlider) * 16.0, 2.0));
  col += wht * core * 2.2 * pulse * intensity * es;
  col += wpur * exp(-pow((uv.x - uSlider) * 3.5, 2.0)) * 0.12 * intensity * es;

  col *= cell;
  col *= fadeMask;

  // The reference blurs the whole canvas before compositing, so its glow
  // crosses the cell gaps. Approximate that with an analytic bloom added after
  // the cell mask instead of a second render pass.
  float bloomBand = exp(-pow((uv.x - uSlider) * 7.0, 2.0));
  float bloomField = smoothstep(0.03, 0.8, total);
  col += (wpur * bloomBand * 0.45 + tint * bloomField * 0.5) * intensity * es *
      fadeMask;

  // The reference clip-reveals the canvas with a CSS mask that ends at the
  // thumb; keep the glow from spilling past the slider edge.
  col *= 1.0 - smoothstep(uSlider + 0.002, uSlider + 0.014, uv.x);

  // Fold of the reference's blur + additive composite passes.
  vec3 outCol = 1.0 - exp(-(col * 1.25 + col * col * 0.18));
  fragColor = vec4(min(outCol, vec3(1.0)), 1.0);
}
