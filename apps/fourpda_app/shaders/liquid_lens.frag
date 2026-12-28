#version 460 core
#include <flutter/runtime_effect.glsl>

// Полный 1-в-1 порт оптического шейдера Liquid Glass 2.0 из
// IconRecolorLiquid (`com.github.QWEA0:liquidglass:v2.0.11` -> GlassLensRenderer.LENS_AGSL):
//   1. Круглый/скруглённый SDF + численный градиент нормали
//   2. Профиль толщины кромки (обратно-степенная гравитационная линза + 5-точечный профиль)
//   3. Внутреннее сжатие/преломление с 3-точечным сглаживанием кромки (rimSoft)
//   4. Хроматическая дисперсия R/G/B строго вдоль нормали
//   5. Нелинейная насыщенность Vibrancy (с защитой светов)
//   6. Попиксельная адаптивная тонировка + физическое поглощение/рассеяние стекла (glassTint)
//   7. Двухлепестковая зеркальная фаска iOS 26 (`pow(4.5)`) + направленное внутреннее свечение

uniform vec2  uSize;         // задаёт движок (индексы 0, 1)
uniform vec4  uRect;         // x, y, w, h стекла в физических пикселях (2..5)
uniform float uRadius;       // радиус скругления в физических пикселях (6)
uniform float uBand;         // ширина фаски bevelWidth в физических пикселях (7)
uniform float uStrength;     // сила преломления refractPx (8)
uniform float uChroma;       // хроматическая дисперсия dispersion (9)
uniform float uProf0;        // профиль преломления в edge = 0.00 (10)
uniform float uProf1;        // профиль преломления в edge = 0.25 (11)
uniform float uProf2;        // профиль преломления в edge = 0.50 (12)
uniform float uProf3;        // профиль преломления в edge = 0.75 (13)
uniform float uProf4;        // профиль преломления в edge = 1.00 (14)
uniform vec2  uLightDir;     // направление света (15, 16)
uniform float uSpec;         // яркость зеркальной фаски specStrength (17)
uniform float uRimBand;      // макс. ширина внутреннего свечения rimBandMax (18)
uniform vec4  uGlassTint;    // цвет тела стекла r,g,b,a (19..22)
uniform float uAdaptiveTint; // 1.0 = попиксельный Regular adaptive tint (23)
uniform float uSatFactor;    // vibrancy saturation (1.18 по умолчанию) (24)
uniform float uRimSoft;      // 3-точечное сглаживание кромки в px (25)
uniform sampler2D uTexture;

out vec4 fragColor;

vec4 sampleAt(vec2 p) {
  vec2 lo = uRect.xy + vec2(1.0);
  vec2 hi = uRect.xy + uRect.zw - vec2(1.0);
  vec2 clamped = clamp(p, lo, hi);
  vec2 uv = clamp(clamped / uSize, 0.0, 1.0);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTexture, uv);
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

float evalProfile(float edge) {
  float x = clamp(edge, 0.0, 1.0) * 4.0;
  if (x <= 1.0) return mix(uProf0, uProf1, x);
  if (x <= 2.0) return mix(uProf1, uProf2, x - 1.0);
  if (x <= 3.0) return mix(uProf2, uProf3, x - 2.0);
  return mix(uProf3, uProf4, x - 3.0);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = uRect.zw * 0.5;
  vec2 p = frag - uRect.xy - halfSize;
  float r = min(uRadius, min(halfSize.x, halfSize.y));

  float d = sdRoundedBox(p, halfSize, r);

  // 1. Численный градиент SDF -> внешняя нормаль (как в LENS_AGSL)
  vec2 n = vec2(
    sdRoundedBox(p + vec2(1.0, 0.0), halfSize, r) -
        sdRoundedBox(p - vec2(1.0, 0.0), halfSize, r),
    sdRoundedBox(p + vec2(0.0, 1.0), halfSize, r) -
        sdRoundedBox(p - vec2(0.0, 1.0), halfSize, r)
  );
  float nLen = length(n);
  n = (nLen > 0.0001) ? (n / nLen) : vec2(0.0, -1.0);

  // 2. Профиль толщины кромки: t = 1 в центре, t = 0 на краю; edge = 1 - t
  float bevel = max(uBand, 1.0);
  float t = clamp(-d / bevel, 0.0, 1.0);
  float edge = 1.0 - t;
  // Обратно-степенной профиль гравитационной линзы (falloff = 2.0 из QWEA0)
  // плавно согласованный с 5-точечным профилем ThemeLens.
  float gB = pow(5.0, -2.0);
  float invPow = (pow(1.0 + 4.0 * t, -2.0) - gB) / (1.0 - gB);
  float customSlope = evalProfile(edge);
  float slope = mix(invPow, customSlope, 0.45);

  // 3. Преломление вдоль нормали внутрь (компрессионное кольцо iOS 26)
  vec2 offset = -n * (slope * uStrength);

  // 4. Хроматическая дисперсия вдоль нормали + 3-точечное сглаживание кромки
  vec2 cR = frag + offset * (1.0 - uChroma * slope);
  vec2 cG = frag + offset;
  vec2 cB = frag + offset * (1.0 + uChroma * slope);

  vec3 col;
  if (uRimSoft > 0.01 && slope > 0.001) {
    vec2 sm = n * (uRimSoft * slope);
    col = vec3(
      (sampleAt(cR).r + sampleAt(cR - sm).r + sampleAt(cR + sm).r) / 3.0,
      (sampleAt(cG).g + sampleAt(cG - sm).g + sampleAt(cG + sm).g) / 3.0,
      (sampleAt(cB).b + sampleAt(cB - sm).b + sampleAt(cB + sm).b) / 3.0
    );
  } else {
    col = vec3(sampleAt(cR).r, sampleAt(cG).g, sampleAt(cB).b);
  }

  // 5. Нелинейная насыщенность Vibrancy (из QWEA0/LENS_AGSL)
  float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
  if (uSatFactor <= 1.0) {
    col = mix(vec3(lum), col, uSatFactor);
  } else {
    float satNow = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
    float room = 1.0 - smoothstep(0.2, 0.85, satNow);
    float hl = 1.0 - smoothstep(0.75, 0.98, lum);
    float amount = 1.0 + (uSatFactor - 1.0) * mix(0.3, 1.0, room * hl);
    col = clamp(mix(vec3(lum), col, amount), 0.0, 1.0);
  }

  // 6. Попиксельная адаптивная тонировка Regular (автоматически осветляет тёмный
  // фон и приглушает слишком яркий, обеспечивая читаемость как в iOS 26)
  if (uAdaptiveTint > 0.5) {
    float lumT = dot(col, vec3(0.2126, 0.7152, 0.0722));
    float e = smoothstep(0.35, 0.75, lumT);
    col = mix(col, vec3(1.0 - e), 0.14 + 0.08 * e);
  }

  // 7. Физическое тело окрашенного стекла (поглощение + рассеяние)
  if (uGlassTint.a > 0.002) {
    float lumTint = dot(col, vec3(0.2126, 0.7152, 0.0722));
    vec3 absorbed = col * mix(vec3(1.0), uGlassTint.rgb, 0.85);
    vec3 scattered = uGlassTint.rgb * (0.38 * (1.0 - lumTint));
    col = mix(col, clamp(absorbed + scattered, 0.0, 1.0), uGlassTint.a);
  }

  // 8. Двухлепестковая зеркальная фаска iOS 26 (`pow 4.5` на освещённой и
  // противоположной грани, нулевая на боках) + направленное свечение на освещённой стороне
  float facing = dot(n, -uLightDir);
  float lobeF = pow(max(facing, 0.0), 4.5);
  float lobeB = pow(max(-facing, 0.0), 4.5);
  float bandW = clamp(bevel * 0.3, 2.0, max(uRimBand, 2.0));
  float glowIn = clamp((-d - 1.0) / 2.0, 0.0, 1.0);
  float glow = glowIn * pow(clamp(1.0 - (-d - 3.0) / bandW, 0.0, 1.0), 1.5);
  float hair = clamp(1.0 - abs(d + 1.0) / 2.0, 0.0, 1.0);
  float spec = (hair * 0.72 * (lobeF + lobeB) + glow * 0.12 * lobeF) * uSpec;
  col = clamp(col + vec3(spec), 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}
