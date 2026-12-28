import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

/// Полный GPU-рендерер Liquid Glass 2.0 (порт `QWEA0/liquidglass` из
/// `IconRecolorLiquid`) на Impeller фрагментном шейдере `liquid_lens.frag`:
///   - Гауссово размытие фона (внутренний слой `ImageFilter.blur`)
///   - SDF-преломление кромки + 3-точечное сглаживание + хроматическая дисперсия
///   - Нелинейная насыщенность Vibrancy + попиксельная адаптивная тонировка
///   - Физическое поглощение/рассеяние [tintColor]
///   - Двухлепестковая зеркальная фаска iOS 26 (`pow 4.5`)
///
/// На платформах без поддержки shader ImageFilter автоматически деградирует в
/// классический `BackdropFilter.blur`.
class LiquidLens extends StatefulWidget {
  const LiquidLens({
    super.key,
    required this.sigma,
    required this.radius,
    required this.intensity,
    this.lens = const ThemeLens(),
    this.tintColor = Colors.transparent,
    this.tintStrength = 0.0,
    this.adaptiveTint = true,
    this.saturation = 1.18,
    required this.child,
  });

  final double sigma, radius, intensity;
  final ThemeLens lens;
  final Color tintColor;
  final double tintStrength;
  final bool adaptiveTint;
  final double saturation;
  final Widget child;

  static bool get isShaderSupported => ui.ImageFilter.isShaderFilterSupported;

  @override
  State<LiquidLens> createState() => _LiquidLensState();
}

class _LiquidLensState extends State<LiquidLens> {
  static Future<ui.FragmentProgram>? _loading;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    _loading ??= ui.FragmentProgram.fromAsset('shaders/liquid_lens.frag');
    _loading!.then((p) {
      if (mounted) setState(() => _shader = p.fragmentShader());
    }, onError: (Object e) => debugPrint('liquid_lens: $e'));
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    final lens = widget.lens.clamped();
    if (shader == null || (widget.intensity <= 0.02 && lens.strength <= 0.05)) {
      return BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: widget.sigma,
          sigmaY: widget.sigma,
          tileMode: TileMode.clamp,
        ),
        child: widget.child,
      );
    }
    return _LensBox(
      shader: shader,
      sigma: widget.sigma,
      radius: widget.radius,
      intensity: widget.intensity,
      lens: lens,
      tintColor: widget.tintColor,
      tintStrength: widget.tintStrength,
      adaptiveTint: widget.adaptiveTint,
      saturation: widget.saturation,
      dpr: MediaQuery.devicePixelRatioOf(context),
      child: widget.child,
    );
  }
}

class _LensBox extends SingleChildRenderObjectWidget {
  const _LensBox({
    required this.shader,
    required this.sigma,
    required this.radius,
    required this.intensity,
    required this.lens,
    required this.tintColor,
    required this.tintStrength,
    required this.adaptiveTint,
    required this.saturation,
    required this.dpr,
    required super.child,
  });

  final ui.FragmentShader shader;
  final double sigma, radius, intensity, tintStrength, saturation, dpr;
  final ThemeLens lens;
  final Color tintColor;
  final bool adaptiveTint;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLens(this);

  @override
  void updateRenderObject(BuildContext context, _RenderLens renderObject) {
    renderObject.config = this;
  }
}

class _RenderLens extends RenderProxyBox {
  _RenderLens(this._config);

  _LensBox _config;
  set config(_LensBox value) {
    _config = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = _config;
    final l = c.lens.clamped();
    final prof = l.profile;
    final origin = localToGlobal(Offset.zero) * c.dpr;
    final wPx = size.width * c.dpr;
    final hPx = size.height * c.dpr;
    final shortSide = math.min(wPx, hPx);

    // Адаптивное масштабирование фаски/преломления под размер виджета (как
    // `adaptiveLensScale` в `QWEA0/liquidglass`), чтобы маленькие чипы и кнопки
    // не превращались в сплошную искажённую полосу.
    final bevelPx = math.min(l.width * c.dpr * 1.4, shortSide * 0.42);
    final refractPx = math.min(
      l.strength * math.max(c.intensity, 0.35) * c.dpr * 1.6,
      shortSide * 0.48,
    );
    final rimBandMax = math.min(
      6.0 * c.dpr * (0.6 + 0.8 * l.highlightWidth),
      shortSide * 0.16,
    );

    // Направление света: по умолчанию 135° -> ось 30° сверху-слева как в iOS 26 / QWEA0.
    final angleRad = (l.highlightAngle - 105.0) * math.pi / 180.0;
    final lx = math.cos(angleRad);
    final ly = math.sin(angleRad);

    final tc = c.tintColor;
    final ta = c.tintStrength.clamp(0.0, 0.65);

    final values = <double>[
      origin.dx, // 2: uRect.x
      origin.dy, // 3: uRect.y
      wPx, // 4: uRect.z (w)
      hPx, // 5: uRect.w (h)
      c.radius * c.dpr, // 6: uRadius
      bevelPx, // 7: uBand
      refractPx, // 8: uStrength
      l.chromatic, // 9: uChroma
      prof[0], // 10: uProf0
      prof[1], // 11: uProf1
      prof[2], // 12: uProf2
      prof[3], // 13: uProf3
      prof[4], // 14: uProf4
      lx, // 15: uLightDir.x
      ly, // 16: uLightDir.y
      c.intensity.clamp(0.0, 1.0), // 17: uSpec
      rimBandMax, // 18: uRimBand
      tc.r, // 19: uGlassTint.r
      tc.g, // 20: uGlassTint.g
      tc.b, // 21: uGlassTint.b
      ta, // 22: uGlassTint.a
      c.adaptiveTint ? 1.0 : 0.0, // 23: uAdaptiveTint
      c.saturation, // 24: uSatFactor
      1.8 * c.dpr, // 25: uRimSoft
    ];
    // Индексы 0 и 1 (uSize) заполняет движок Impeller.
    for (var i = 0; i < values.length; i++) {
      c.shader.setFloat(i + 2, values[i]);
    }
    final blurSigma = (c.sigma * 0.42).clamp(2.0, 16.0);
    final filter = ui.ImageFilter.compose(
      outer: ui.ImageFilter.shader(c.shader),
      inner: ui.ImageFilter.blur(
        sigmaX: blurSigma,
        sigmaY: blurSigma,
        tileMode: TileMode.clamp,
      ),
    );
    final backdrop = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    backdrop.filter = filter;
    layer = backdrop;
    context.pushLayer(backdrop, super.paint, offset);
  }
}
