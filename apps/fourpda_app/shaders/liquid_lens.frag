#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;      // задаёт движок
uniform vec4 uRect;      // x, y, w, h стекла в физических пикселях
uniform float uRadius;
uniform float uBand;     // ширина преломляющей кромки
uniform float uStrength; // максимальное смещение
uniform sampler2D uTexture;

out vec4 fragColor;

vec4 sampleAt(vec2 p) {
  vec2 uv = clamp(p / uSize, 0.0, 1.0);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = uRect.zw * 0.5;
  vec2 p = frag - uRect.xy - halfSize;
  float r = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 q = abs(p) - halfSize + r;
  float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;

  vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  vec2 n = (q.x > 0.0 && q.y > 0.0)
      ? s * normalize(q)
      : (q.x > q.y ? vec2(s.x, 0.0) : vec2(0.0, s.y));

  float k = clamp(1.0 + d / max(uBand, 1.0), 0.0, 1.0);
  vec2 off = -n * k * k * uStrength;

  vec4 c = sampleAt(frag + off);
  c.r = sampleAt(frag + off * 1.08).r;
  c.b = sampleAt(frag + off * 0.92).b;
  fragColor = c;
}
