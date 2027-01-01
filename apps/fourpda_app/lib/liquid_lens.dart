import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Wrapper over `liquid_glass_widgets` (`GlassContainer`) mapping [ThemeLens] to [LiquidGlassSettings].
class LiquidLens extends StatelessWidget {
  const LiquidLens({
    super.key,
    required this.sigma,
    required this.radius,
    required this.intensity,
    this.lens = const ThemeLens(),
    this.tintColor = Colors.transparent,
    this.tintStrength = 0.0,
    this.adaptiveTint = true,
    this.saturation = 1.25,
    required this.child,
  });

  final double sigma, radius, intensity;
  final ThemeLens lens;
  final Color tintColor;
  final double tintStrength;
  final bool adaptiveTint;
  final double saturation;
  final Widget child;

  static LiquidGlassSettings buildSettings({
    required double sigma,
    required double intensity,
    required ThemeLens lens,
    required Color tintColor,
    required double tintStrength,
    required bool adaptiveTint,
    double saturation = 1.25,
  }) {
    final l = lens.clamped();
    final spec = intensity.clamp(0.0, 1.0);
    // Map ThemeLens (width 0..64, strength 0..48, chromatic 0..0.5, highlightAngle 0..360)
    // to crisp LiquidGlassSettings optical parameters.
    final thickness = (l.width * 1.4).clamp(16.0, 64.0);
    final refractiveIndex = (1.22 + (l.strength / 48.0) * 0.38).clamp(
      1.20,
      1.60,
    );
    final blur = (sigma * 0.28).clamp(2.0, 12.0);
    final lightAngle = l.highlightAngle * math.pi / 180.0;
    final glassColor =
        tintStrength > 0.005
            ? tintColor.withValues(alpha: tintStrength.clamp(0.0, 0.24))
            : const Color.fromARGB(0, 255, 255, 255);

    return LiquidGlassSettings(
      thickness: thickness,
      blur: blur,
      chromaticAberration: l.chromatic.clamp(0.04, 0.5),
      lightAngle: lightAngle,
      lightIntensity: (0.55 + 0.45 * spec).clamp(0.40, 1.0),
      refractiveIndex: refractiveIndex,
      saturation: saturation.clamp(1.0, 2.0),
      glassColor: glassColor,
      bodyMode: adaptiveTint ? GlassBodyMode.adaptive : GlassBodyMode.clear,
      sizeAdaptive: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = buildSettings(
      sigma: sigma,
      intensity: intensity,
      lens: lens,
      tintColor: tintColor,
      tintStrength: tintStrength,
      adaptiveTint: adaptiveTint,
      saturation: saturation,
    );
    return GlassContainer(
      useOwnLayer: true,
      quality: GlassQuality.standard,
      shape: LiquidRoundedSuperellipse(borderRadius: radius.clamp(0.0, 64.0)),
      settings: settings,
      child: child,
    );
  }
}
