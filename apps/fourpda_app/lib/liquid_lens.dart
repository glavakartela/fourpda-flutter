import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Размытие + преломление кромки. Без Impeller — обычный blur.
class LiquidLens extends StatefulWidget {
  const LiquidLens({
    super.key,
    required this.sigma,
    required this.radius,
    required this.intensity,
    required this.child,
  });

  final double sigma, radius, intensity;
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
    if (shader == null || widget.intensity <= 0.05) {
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
    required this.dpr,
    required super.child,
  });

  final ui.FragmentShader shader;
  final double sigma, radius, intensity, dpr;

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
    final origin = localToGlobal(Offset.zero) * c.dpr;
    final values = [
      origin.dx,
      origin.dy,
      size.width * c.dpr,
      size.height * c.dpr,
      c.radius * c.dpr,
      18 * c.dpr,
      14 * c.intensity * c.dpr,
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
