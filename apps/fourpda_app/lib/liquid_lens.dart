import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

/// Размытие + преломление кромки через фрагментный шейдер `liquid_lens.frag`
/// с параметрами [ThemeLens]. Без Impeller или при нулевом смещении — обычный blur.
class LiquidLens extends StatefulWidget {
  const LiquidLens({
    super.key,
    required this.sigma,
    required this.radius,
    required this.intensity,
    this.lens = const ThemeLens(),
    required this.child,
  });

  final double sigma, radius, intensity;
  final ThemeLens lens;
  final Widget child;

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
    if (shader == null ||
        widget.intensity <= 0.05 ||
        lens.strength <= 0.05 ||
        lens.width <= 0.5) {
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
    required this.dpr,
    required super.child,
  });

  final ui.FragmentShader shader;
  final double sigma, radius, intensity, dpr;
  final ThemeLens lens;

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
    final values = <double>[
      origin.dx,
      origin.dy,
      size.width * c.dpr,
      size.height * c.dpr,
      c.radius * c.dpr,
      l.width * c.dpr,
      l.strength * c.intensity * c.dpr,
      l.chromatic,
      prof[0],
      prof[1],
      prof[2],
      prof[3],
      prof[4],
    ];
    // Индексы 0 и 1 (uSize) заполняет движок.
    for (var i = 0; i < values.length; i++) {
      c.shader.setFloat(i + 2, values[i]);
    }
    // Размываем слабее, иначе преломление не видно.
    final filter = ui.ImageFilter.compose(
      outer: ui.ImageFilter.shader(c.shader),
      inner: ui.ImageFilter.blur(
        sigmaX: c.sigma * 0.35,
        sigmaY: c.sigma * 0.35,
        tileMode: TileMode.clamp,
      ),
    );
    final backdrop = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    backdrop.filter = filter;
    layer = backdrop;
    context.pushLayer(backdrop, super.paint, offset);
  }
}
