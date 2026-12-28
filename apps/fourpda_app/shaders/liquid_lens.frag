#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;      // задаёт движок (индексы 0, 1)
uniform vec4 uRect;      // x, y, w, h стекла в физических пикселях (2..5)
uniform float uRadius;   // радиус скругления в физических пикселях (6)
uniform float uBand;     // ширина преломляющей кромки (7)
uniform float uStrength; // максимальное смещение (8)
uniform float uChroma;   // хроматическая аберрация R/B (9)
uniform float uProf0;    // профиль преломления в k = 0.00 (10)
uniform float uProf1;    // профиль преломления в k = 0.25 (11)
uniform float uProf2;    // профиль преломления в k = 0.50 (12)
uniform float uProf3;    // профиль преломления в k = 0.75 (13)
uniform float uProf4;    // профиль преломления в k = 1.00 (14)
uniform sampler2D uTexture;

out vec4 fragColor;

vec4 sampleAt(vec2 p) {
  vec2 uv = clamp(p / uSize, 0.0, 1.0);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv);
}

float evalProfile(float k) {
  float t = clamp(k, 0.0, 1.0) * 4.0;
  if (t <= 1.0) return mix(uProf0, uProf1, t);
  if (t <= 2.0) return mix(uProf1, uProf2, t - 1.0);
  if (t <= 3.0) return mix(uProf2, uProf3, t - 2.0);
  return mix(uProf3, uProf4, t - 3.0);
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
  float curve = evalProfile(k);
  vec2 off = -n * curve * uStrength;

  vec4 c = sampleAt(frag + off);
  if (uChroma > 0.001) {
    c.r = sampleAt(frag + off * (1.0 + uChroma)).r;
    c.b = sampleAt(frag + off * (1.0 - uChroma)).b;
  }

  // Оптика «толстой капли стекла» (по мотивам IconRecolorLiquid/engine.rs):
  // свет сверху-слева (-0.5609, -0.8279) даёт освещённую грань (`lit`) и
  // внутреннюю каустику на противоположной грани (`away^2`).
  if (k > 0.01 && uStrength > 0.05) {
    vec2 lightDir = vec2(-0.5609, -0.8279);
    float ndl = dot(n, lightDir);
    float lit = max(ndl, 0.0);
    float away = max(-ndl, 0.0);
    float bevel = k * k;
    float caustic = bevel * (0.045 * lit + 0.055 * away * away);
    c.rgb = clamp(c.rgb + vec3(caustic), 0.0, 1.0);
  }

  fragColor = c;
}
