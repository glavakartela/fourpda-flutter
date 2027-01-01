import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'liquid_lens.dart';
import 'liquid_thumb.dart';
import 'local_store.dart';

/// Полное расширение Material [ThemeData] с пиксельными токенами темы:
/// эффекты (Liquid Glass, Neo-Brutalism, Neomorphic, AMOLED, Retro), цвета
/// BBCode/виджетов, геометрия, типографика, тени, текстуры холста, док и анимации.
class FourpdaThemeExt extends ThemeExtension<FourpdaThemeExt> {
  const FourpdaThemeExt({
    required this.effect,
    required this.blurSigma,
    required this.surfaceOpacity,
    required this.borderRadius,
    required this.borderWidth,
    required this.borderColor,
    required this.gradientColors,
    required this.gradientAngle,
    required this.backgroundOpacity,
    required this.floatingDock,
    required this.postDensity,
    this.specularIntensity = 0.0,
    this.ambientMotion = false,
    this.glassTintColor = Colors.transparent,
    this.dockTintColor = Colors.transparent,
    this.appBarTintColor = Colors.transparent,
    this.backgroundImagePath,
    this.backgroundImageUrl,
    this.monoFontFamily,
    this.palette = const ThemePalette(),
    this.geometry = const ThemeGeometry(),
    this.typography = const ThemeTypography(),
    this.chrome = const ThemeChrome(),
    this.lens = const ThemeLens(),
    this.interaction = const ThemeInteraction(),
  });

  final ThemeEffect effect;
  final double blurSigma;
  final double surfaceOpacity;
  final double borderRadius;
  final double borderWidth;
  final Color borderColor;
  final List<Color> gradientColors;
  final double gradientAngle;
  final double backgroundOpacity;
  final bool floatingDock;
  final double postDensity;
  final double specularIntensity;
  final bool ambientMotion;
  final Color glassTintColor;
  final Color dockTintColor;
  final Color appBarTintColor;
  final String? backgroundImagePath;
  final String? backgroundImageUrl;
  final String? monoFontFamily;
  final ThemePalette palette;
  final ThemeGeometry geometry;
  final ThemeTypography typography;
  final ThemeChrome chrome;
  final ThemeLens lens;
  final ThemeInteraction interaction;

  bool get isGlass => effect == ThemeEffect.liquidGlass && blurSigma > 0.5;
  bool get isBrutalist => effect == ThemeEffect.brutalist;
  bool get isNeomorphic => effect == ThemeEffect.neomorphic;
  bool get isRetro => effect == ThemeEffect.retro;
  bool get hasCustomSurface =>
      isGlass ||
      isBrutalist ||
      isNeomorphic ||
      isRetro ||
      chrome.shadowOpacity != null ||
      chrome.shadowOffsetX != null ||
      chrome.shadowOffsetY != null ||
      chrome.shadowBlur != null;

  bool get hasCustomCanvas =>
      gradientColors.length >= 2 ||
      chrome.pattern != ThemePatternType.none ||
      (backgroundImagePath != null && backgroundImagePath!.isNotEmpty) ||
      (backgroundImageUrl != null && backgroundImageUrl!.isNotEmpty);

  double get resolvedCardRadius => geometry.cardRadius ?? borderRadius;
  double get resolvedButtonRadius =>
      geometry.buttonRadius ?? (borderRadius * 0.85).clamp(0, 999);
  double get resolvedInputRadius =>
      geometry.inputRadius ?? (borderRadius * 0.7).clamp(0, 32);
  double get resolvedChipRadius =>
      geometry.chipRadius ?? (borderRadius * 0.65).clamp(0, 999);
  double get resolvedDialogRadius =>
      geometry.dialogRadius ?? (borderRadius + 4).clamp(0, 36);
  double get resolvedSheetRadius =>
      geometry.sheetRadius ?? (borderRadius + 4).clamp(0, 36);
  double get resolvedDockHeight => geometry.dockHeight ?? 62.0;
  double get resolvedAppBarHeight => geometry.appBarHeight ?? kToolbarHeight;
  double get resolvedAvatarRadius => geometry.avatarRadius ?? 999.0;
  double get resolvedQuoteRadius => geometry.quoteRadius ?? 6.0;
  double get resolvedCodeRadius => geometry.codeRadius ?? 6.0;
  double get resolvedSpoilerRadius => geometry.spoilerRadius ?? 8.0;
  double get resolvedQuoteBorderWidth => geometry.quoteBorderWidth ?? 3.0;
  double get resolvedAvatarBorderWidth => geometry.avatarBorderWidth ?? 0.0;

  Curve get resolvedCurve => switch (chrome.motionCurve) {
    ThemeMotionCurve.standard => Curves.easeOutCubic,
    ThemeMotionCurve.spring => Curves.easeOutBack,
    ThemeMotionCurve.snappy => Curves.fastOutSlowIn,
    ThemeMotionCurve.linear => Curves.linear,
  };

  Duration scaleDuration(Duration base, {bool reducedMotion = false}) {
    if (reducedMotion || chrome.durationScale <= 0.01) return Duration.zero;
    return Duration(
      milliseconds: (base.inMilliseconds * chrome.durationScale).round().clamp(
        0,
        2000,
      ),
    );
  }

  Color quoteBg(ColorScheme cs) =>
      palette.quoteBackground != null
          ? Color(palette.quoteBackground!)
          : cs.surfaceContainerHighest.withValues(alpha: 0.6);

  Color quoteBorder(ColorScheme cs) =>
      palette.quoteBorderColor != null
          ? Color(palette.quoteBorderColor!)
          : cs.primary;

  Color? quoteText(ColorScheme cs) =>
      palette.quoteTextColor != null ? Color(palette.quoteTextColor!) : null;

  Color codeBg(ColorScheme cs) =>
      palette.codeBackground != null
          ? Color(palette.codeBackground!)
          : cs.surfaceContainerHighest;

  Color? codeBorder(ColorScheme cs) =>
      palette.codeBorderColor != null ? Color(palette.codeBorderColor!) : null;

  Color? codeText(ColorScheme cs) =>
      palette.codeTextColor != null ? Color(palette.codeTextColor!) : null;

  Color? spoilerBg(ColorScheme cs) =>
      palette.spoilerBackground != null
          ? Color(palette.spoilerBackground!)
          : null;

  Color spoilerBorder(ColorScheme cs) =>
      palette.spoilerBorderColor != null
          ? Color(palette.spoilerBorderColor!)
          : cs.outlineVariant;

  Color? spoilerHeader(ColorScheme cs) =>
      palette.spoilerHeaderColor != null
          ? Color(palette.spoilerHeaderColor!)
          : null;

  Color linkColor(ColorScheme cs) =>
      palette.linkColor != null ? Color(palette.linkColor!) : cs.primary;

  String formatLabel(String text) =>
      typography.uppercaseLabels ? text.toUpperCase() : text;

  static FourpdaThemeExt of(BuildContext context) =>
      Theme.of(context).extension<FourpdaThemeExt>() ??
      const FourpdaThemeExt(
        effect: ThemeEffect.none,
        blurSigma: 0,
        surfaceOpacity: 1,
        borderRadius: 14,
        borderWidth: 0,
        borderColor: Colors.transparent,
        gradientColors: [],
        gradientAngle: 135,
        backgroundOpacity: 0.35,
        floatingDock: false,
        postDensity: 1.0,
      );

  @override
  FourpdaThemeExt copyWith({
    ThemeEffect? effect,
    double? blurSigma,
    double? surfaceOpacity,
    double? borderRadius,
    double? borderWidth,
    Color? borderColor,
    List<Color>? gradientColors,
    double? gradientAngle,
    double? backgroundOpacity,
    bool? floatingDock,
    double? postDensity,
    double? specularIntensity,
    bool? ambientMotion,
    Color? glassTintColor,
    Color? dockTintColor,
    Color? appBarTintColor,
    String? backgroundImagePath,
    String? backgroundImageUrl,
    String? monoFontFamily,
    ThemePalette? palette,
    ThemeGeometry? geometry,
    ThemeTypography? typography,
    ThemeChrome? chrome,
    ThemeLens? lens,
    ThemeInteraction? interaction,
  }) => FourpdaThemeExt(
    effect: effect ?? this.effect,
    blurSigma: blurSigma ?? this.blurSigma,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    borderRadius: borderRadius ?? this.borderRadius,
    borderWidth: borderWidth ?? this.borderWidth,
    borderColor: borderColor ?? this.borderColor,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    floatingDock: floatingDock ?? this.floatingDock,
    postDensity: postDensity ?? this.postDensity,
    specularIntensity: specularIntensity ?? this.specularIntensity,
    ambientMotion: ambientMotion ?? this.ambientMotion,
    glassTintColor: glassTintColor ?? this.glassTintColor,
    dockTintColor: dockTintColor ?? this.dockTintColor,
    appBarTintColor: appBarTintColor ?? this.appBarTintColor,
    backgroundImagePath: backgroundImagePath ?? this.backgroundImagePath,
    backgroundImageUrl: backgroundImageUrl ?? this.backgroundImageUrl,
    monoFontFamily: monoFontFamily ?? this.monoFontFamily,
    palette: palette ?? this.palette,
    geometry: geometry ?? this.geometry,
    typography: typography ?? this.typography,
    chrome: chrome ?? this.chrome,
    lens: lens ?? this.lens,
    interaction: interaction ?? this.interaction,
  );

  @override
  FourpdaThemeExt lerp(FourpdaThemeExt? other, double t) {
    if (other == null) return this;
    return FourpdaThemeExt(
      effect: t < 0.5 ? effect : other.effect,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t) ?? blurSigma,
      surfaceOpacity:
          lerpDouble(surfaceOpacity, other.surfaceOpacity, t) ?? surfaceOpacity,
      borderRadius:
          lerpDouble(borderRadius, other.borderRadius, t) ?? borderRadius,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t) ?? borderWidth,
      borderColor: Color.lerp(borderColor, other.borderColor, t) ?? borderColor,
      gradientColors: t < 0.5 ? gradientColors : other.gradientColors,
      gradientAngle:
          lerpDouble(gradientAngle, other.gradientAngle, t) ?? gradientAngle,
      backgroundOpacity:
          lerpDouble(backgroundOpacity, other.backgroundOpacity, t) ??
          backgroundOpacity,
      floatingDock: t < 0.5 ? floatingDock : other.floatingDock,
      postDensity: lerpDouble(postDensity, other.postDensity, t) ?? postDensity,
      specularIntensity:
          lerpDouble(specularIntensity, other.specularIntensity, t) ??
          specularIntensity,
      ambientMotion: t < 0.5 ? ambientMotion : other.ambientMotion,
      glassTintColor:
          Color.lerp(glassTintColor, other.glassTintColor, t) ?? glassTintColor,
      dockTintColor:
          Color.lerp(dockTintColor, other.dockTintColor, t) ?? dockTintColor,
      appBarTintColor:
          Color.lerp(appBarTintColor, other.appBarTintColor, t) ??
          appBarTintColor,
      backgroundImagePath:
          t < 0.5 ? backgroundImagePath : other.backgroundImagePath,
      backgroundImageUrl:
          t < 0.5 ? backgroundImageUrl : other.backgroundImageUrl,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
      palette: t < 0.5 ? palette : other.palette,
      geometry: t < 0.5 ? geometry : other.geometry,
      typography: t < 0.5 ? typography : other.typography,
      chrome: t < 0.5 ? chrome : other.chrome,
      lens: _lerpLens(lens, other.lens, t),
      interaction: t < 0.5 ? interaction : other.interaction,
    );
  }

  static ThemeLens _lerpLens(ThemeLens a, ThemeLens b, double t) {
    final ca = a.clamped();
    final cb = b.clamped();
    return ThemeLens(
      width: lerpDouble(ca.width, cb.width, t) ?? ca.width,
      strength: lerpDouble(ca.strength, cb.strength, t) ?? ca.strength,
      chromatic: lerpDouble(ca.chromatic, cb.chromatic, t) ?? ca.chromatic,
      profile: [
        for (var i = 0; i < 5; i++)
          lerpDouble(ca.profile[i], cb.profile[i], t) ?? ca.profile[i],
      ],
      highlightAngle:
          lerpDouble(ca.highlightAngle, cb.highlightAngle, t) ??
          ca.highlightAngle,
      highlightWidth:
          lerpDouble(ca.highlightWidth, cb.highlightWidth, t) ??
          ca.highlightWidth,
    );
  }
}

/// Тонкие пользовательские переопределения поверх выбранной темы.
class ThemeOverrides {
  const ThemeOverrides({
    this.effect,
    this.liquidGlass,
    this.blurSigma,
    this.surfaceOpacity,
    this.borderRadius,
    this.borderWidth,
    this.specularIntensity,
    this.ambientMotion,
    this.floatingDock,
    this.postDensity,
    this.customSeedArgb,
    this.avatarRadius,
    this.buttonRadius,
    this.quoteBorderWidth,
    this.pattern,
    this.dockIndicator,
    this.pageTransition,
    this.blurCards,
    this.centerAppBarTitle,
    this.uppercaseLabels,
    this.fontScale,
    this.lineHeight,
    this.pressScale,
    this.durationScale,
    this.lensWidth,
    this.lensStrength,
    this.lensChromatic,
    this.lensProfile,
    this.lensHighlightAngle,
    this.lensHighlightWidth,
    this.buttonFeedback,
    this.neighborReaction,
    this.neighborShiftPx,
    this.dockMorph,
    this.listEntrance,
    this.tabTransition,
    this.haptics,
    this.springStiffness,
    this.springDamping,
    this.staggerMs,
    this.dockRadius,
    this.quoteRadius,
    this.codeRadius,
    this.inputRadius,
    this.dockHeight,
    this.appBarHeight,
    this.paletteColors = const {},
  });

  final ThemeEffect? effect;
  final bool? liquidGlass;
  final double? blurSigma;
  final double? surfaceOpacity;
  final double? borderRadius;
  final double? borderWidth;
  final double? specularIntensity;
  final bool? ambientMotion;
  final bool? floatingDock;
  final double? postDensity;
  final int? customSeedArgb;
  final double? avatarRadius;
  final double? buttonRadius;
  final double? quoteBorderWidth;
  final ThemePatternType? pattern;
  final ThemeDockIndicator? dockIndicator;
  final ThemePageTransition? pageTransition;
  final bool? blurCards;
  final bool? centerAppBarTitle;
  final bool? uppercaseLabels;
  final double? fontScale;
  final double? lineHeight;
  final double? pressScale;
  final double? durationScale;
  final double? lensWidth;
  final double? lensStrength;
  final double? lensChromatic;
  final List<double>? lensProfile;
  final double? lensHighlightAngle;
  final double? lensHighlightWidth;
  final ThemeButtonFeedback? buttonFeedback;
  final ThemeNeighborReaction? neighborReaction;
  final double? neighborShiftPx;
  final ThemeDockMorph? dockMorph;
  final ThemeListEntrance? listEntrance;
  final ThemeTabTransition? tabTransition;
  final ThemeHapticStyle? haptics;
  final double? springStiffness;
  final double? springDamping;
  final int? staggerMs;
  final double? dockRadius;
  final double? quoteRadius;
  final double? codeRadius;
  final double? inputRadius;
  final double? dockHeight;
  final double? appBarHeight;

  /// Точечные переопределения цветов отдельных элементов интерфейса
  /// (`scaffoldBackground`, `appBarBackground`, `cardBackground`,
  /// `quoteBackground`, `quoteBorderColor`, `codeBackground`, `dockBackground`,
  /// `dockActiveColor`, `dockIndicatorColor`, `buttonBackground`, `gradientStart` и др.).
  final Map<String, int> paletteColors;

  bool get isEmpty => toJson().isEmpty;

  ThemeOverrides withPaletteColor(String key, int? argb) {
    final next = Map<String, int>.from(paletteColors);
    if (argb == null) {
      next.remove(key);
    } else {
      next[key] = argb;
    }
    return copyWith(paletteColors: next);
  }

  ThemeOverrides copyWith({
    ThemeEffect? effect,
    bool? liquidGlass,
    double? blurSigma,
    double? surfaceOpacity,
    double? borderRadius,
    double? borderWidth,
    double? specularIntensity,
    bool? ambientMotion,
    bool? floatingDock,
    double? postDensity,
    int? customSeedArgb,
    double? avatarRadius,
    double? buttonRadius,
    double? quoteBorderWidth,
    ThemePatternType? pattern,
    ThemeDockIndicator? dockIndicator,
    ThemePageTransition? pageTransition,
    bool? blurCards,
    bool? centerAppBarTitle,
    bool? uppercaseLabels,
    double? fontScale,
    double? lineHeight,
    double? pressScale,
    double? durationScale,
    double? lensWidth,
    double? lensStrength,
    double? lensChromatic,
    List<double>? lensProfile,
    double? lensHighlightAngle,
    double? lensHighlightWidth,
    ThemeButtonFeedback? buttonFeedback,
    ThemeNeighborReaction? neighborReaction,
    double? neighborShiftPx,
    ThemeDockMorph? dockMorph,
    ThemeListEntrance? listEntrance,
    ThemeTabTransition? tabTransition,
    ThemeHapticStyle? haptics,
    double? springStiffness,
    double? springDamping,
    int? staggerMs,
    double? dockRadius,
    double? quoteRadius,
    double? codeRadius,
    double? inputRadius,
    double? dockHeight,
    double? appBarHeight,
    Map<String, int>? paletteColors,
    bool clearSeed = false,
  }) => ThemeOverrides(
    effect: effect ?? this.effect,
    liquidGlass: liquidGlass ?? this.liquidGlass,
    blurSigma: blurSigma ?? this.blurSigma,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    borderRadius: borderRadius ?? this.borderRadius,
    borderWidth: borderWidth ?? this.borderWidth,
    specularIntensity: specularIntensity ?? this.specularIntensity,
    ambientMotion: ambientMotion ?? this.ambientMotion,
    floatingDock: floatingDock ?? this.floatingDock,
    postDensity: postDensity ?? this.postDensity,
    customSeedArgb: clearSeed ? null : (customSeedArgb ?? this.customSeedArgb),
    avatarRadius: avatarRadius ?? this.avatarRadius,
    buttonRadius: buttonRadius ?? this.buttonRadius,
    quoteBorderWidth: quoteBorderWidth ?? this.quoteBorderWidth,
    pattern: pattern ?? this.pattern,
    dockIndicator: dockIndicator ?? this.dockIndicator,
    pageTransition: pageTransition ?? this.pageTransition,
    blurCards: blurCards ?? this.blurCards,
    centerAppBarTitle: centerAppBarTitle ?? this.centerAppBarTitle,
    uppercaseLabels: uppercaseLabels ?? this.uppercaseLabels,
    fontScale: fontScale ?? this.fontScale,
    lineHeight: lineHeight ?? this.lineHeight,
    pressScale: pressScale ?? this.pressScale,
    durationScale: durationScale ?? this.durationScale,
    lensWidth: lensWidth ?? this.lensWidth,
    lensStrength: lensStrength ?? this.lensStrength,
    lensChromatic: lensChromatic ?? this.lensChromatic,
    lensProfile: lensProfile ?? this.lensProfile,
    lensHighlightAngle: lensHighlightAngle ?? this.lensHighlightAngle,
    lensHighlightWidth: lensHighlightWidth ?? this.lensHighlightWidth,
    buttonFeedback: buttonFeedback ?? this.buttonFeedback,
    neighborReaction: neighborReaction ?? this.neighborReaction,
    neighborShiftPx: neighborShiftPx ?? this.neighborShiftPx,
    dockMorph: dockMorph ?? this.dockMorph,
    listEntrance: listEntrance ?? this.listEntrance,
    tabTransition: tabTransition ?? this.tabTransition,
    haptics: haptics ?? this.haptics,
    springStiffness: springStiffness ?? this.springStiffness,
    springDamping: springDamping ?? this.springDamping,
    staggerMs: staggerMs ?? this.staggerMs,
    dockRadius: dockRadius ?? this.dockRadius,
    quoteRadius: quoteRadius ?? this.quoteRadius,
    codeRadius: codeRadius ?? this.codeRadius,
    inputRadius: inputRadius ?? this.inputRadius,
    dockHeight: dockHeight ?? this.dockHeight,
    appBarHeight: appBarHeight ?? this.appBarHeight,
    paletteColors: paletteColors ?? this.paletteColors,
  );

  Map<String, Object> toJson() => {
    if (effect != null) 'effect': effect!.name,
    if (liquidGlass != null) 'liquidGlass': liquidGlass!,
    if (blurSigma != null) 'blurSigma': blurSigma!,
    if (surfaceOpacity != null) 'surfaceOpacity': surfaceOpacity!,
    if (borderRadius != null) 'borderRadius': borderRadius!,
    if (borderWidth != null) 'borderWidth': borderWidth!,
    if (specularIntensity != null) 'specularIntensity': specularIntensity!,
    if (ambientMotion != null) 'ambientMotion': ambientMotion!,
    if (floatingDock != null) 'floatingDock': floatingDock!,
    if (postDensity != null) 'postDensity': postDensity!,
    if (customSeedArgb != null) 'customSeedArgb': customSeedArgb!,
    if (avatarRadius != null) 'avatarRadius': avatarRadius!,
    if (buttonRadius != null) 'buttonRadius': buttonRadius!,
    if (quoteBorderWidth != null) 'quoteBorderWidth': quoteBorderWidth!,
    if (pattern != null) 'pattern': pattern!.name,
    if (dockIndicator != null) 'dockIndicator': dockIndicator!.name,
    if (pageTransition != null) 'pageTransition': pageTransition!.name,
    if (blurCards != null) 'blurCards': blurCards!,
    if (centerAppBarTitle != null) 'centerAppBarTitle': centerAppBarTitle!,
    if (uppercaseLabels != null) 'uppercaseLabels': uppercaseLabels!,
    if (fontScale != null) 'fontScale': fontScale!,
    if (lineHeight != null) 'lineHeight': lineHeight!,
    if (pressScale != null) 'pressScale': pressScale!,
    if (durationScale != null) 'durationScale': durationScale!,
    if (lensWidth != null) 'lensWidth': lensWidth!,
    if (lensStrength != null) 'lensStrength': lensStrength!,
    if (lensChromatic != null) 'lensChromatic': lensChromatic!,
    if (lensProfile != null) 'lensProfile': lensProfile!,
    if (lensHighlightAngle != null) 'lensHighlightAngle': lensHighlightAngle!,
    if (lensHighlightWidth != null) 'lensHighlightWidth': lensHighlightWidth!,
    if (buttonFeedback != null) 'buttonFeedback': buttonFeedback!.name,
    if (neighborReaction != null) 'neighborReaction': neighborReaction!.name,
    if (neighborShiftPx != null) 'neighborShiftPx': neighborShiftPx!,
    if (dockMorph != null) 'dockMorph': dockMorph!.name,
    if (listEntrance != null) 'listEntrance': listEntrance!.name,
    if (tabTransition != null) 'tabTransition': tabTransition!.name,
    if (haptics != null) 'haptics': haptics!.name,
    if (springStiffness != null) 'springStiffness': springStiffness!,
    if (springDamping != null) 'springDamping': springDamping!,
    if (staggerMs != null) 'staggerMs': staggerMs!,
    if (dockRadius != null) 'dockRadius': dockRadius!,
    if (quoteRadius != null) 'quoteRadius': quoteRadius!,
    if (codeRadius != null) 'codeRadius': codeRadius!,
    if (inputRadius != null) 'inputRadius': inputRadius!,
    if (dockHeight != null) 'dockHeight': dockHeight!,
    if (appBarHeight != null) 'appBarHeight': appBarHeight!,
    if (paletteColors.isNotEmpty) 'paletteColors': paletteColors,
  };

  static ThemeOverrides fromJson(Object? j) {
    if (j is! Map) return const ThemeOverrides();
    double? d(Object? v) => v is num ? v.toDouble() : null;
    bool? b(Object? v) => v is bool ? v : null;
    T? en<T extends Enum>(Object? v, List<T> values) {
      if (v is! String) return null;
      for (final x in values) {
        if (x.name == v) return x;
      }
      return null;
    }

    return ThemeOverrides(
      effect: en(j['effect'], ThemeEffect.values),
      liquidGlass: b(j['liquidGlass']),
      blurSigma: d(j['blurSigma']),
      surfaceOpacity: d(j['surfaceOpacity']),
      borderRadius: d(j['borderRadius']),
      borderWidth: d(j['borderWidth']),
      specularIntensity: d(j['specularIntensity']),
      ambientMotion: b(j['ambientMotion']),
      floatingDock: b(j['floatingDock']),
      postDensity: d(j['postDensity']),
      customSeedArgb:
          j['customSeedArgb'] is int ? j['customSeedArgb'] as int : null,
      avatarRadius: d(j['avatarRadius']),
      buttonRadius: d(j['buttonRadius']),
      quoteBorderWidth: d(j['quoteBorderWidth']),
      pattern: en(j['pattern'], ThemePatternType.values),
      dockIndicator: en(j['dockIndicator'], ThemeDockIndicator.values),
      pageTransition: en(j['pageTransition'], ThemePageTransition.values),
      blurCards: b(j['blurCards']),
      centerAppBarTitle: b(j['centerAppBarTitle']),
      uppercaseLabels: b(j['uppercaseLabels']),
      fontScale: d(j['fontScale']),
      lineHeight: d(j['lineHeight']),
      pressScale: d(j['pressScale']),
      durationScale: d(j['durationScale']),
      lensWidth: d(j['lensWidth']),
      lensStrength: d(j['lensStrength']),
      lensChromatic: d(j['lensChromatic']),
      lensProfile:
          j['lensProfile'] is List
              ? ThemeLens.sanitizeProfile(j['lensProfile'])
              : null,
      lensHighlightAngle: d(j['lensHighlightAngle']),
      lensHighlightWidth: d(j['lensHighlightWidth']),
      buttonFeedback: en(j['buttonFeedback'], ThemeButtonFeedback.values),
      neighborReaction: en(j['neighborReaction'], ThemeNeighborReaction.values),
      neighborShiftPx: d(j['neighborShiftPx']),
      dockMorph: en(j['dockMorph'], ThemeDockMorph.values),
      listEntrance: en(j['listEntrance'], ThemeListEntrance.values),
      tabTransition: en(j['tabTransition'], ThemeTabTransition.values),
      haptics: en(j['haptics'], ThemeHapticStyle.values),
      springStiffness: d(j['springStiffness']),
      springDamping: d(j['springDamping']),
      staggerMs: j['staggerMs'] is num ? (j['staggerMs'] as num).round() : null,
      dockRadius: d(j['dockRadius']),
      quoteRadius: d(j['quoteRadius']),
      codeRadius: d(j['codeRadius']),
      inputRadius: d(j['inputRadius']),
      dockHeight: d(j['dockHeight']),
      appBarHeight: d(j['appBarHeight']),
      paletteColors: _parseColorMap(j['paletteColors']),
    );
  }

  static Map<String, int> _parseColorMap(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    for (final e in raw.entries) {
      if (e.key is String && e.value is int) {
        out[e.key as String] = e.value as int;
      }
    }
    return out;
  }
}

class InstalledThemeRecord {
  const InstalledThemeRecord({
    required this.pack,
    this.bgFilePath,
    this.fontFilePath,
    this.monoFontFilePath,
  });

  final AppThemePack pack;
  final String? bgFilePath;
  final String? fontFilePath;
  final String? monoFontFilePath;
}

/// Менеджер тем оформления: стандартная тема Material You, импорт кастомных тем
/// из `.zip`, Flutter (`theme.dart`), GitHub и `theme.json`, динамическая
/// загрузка шрифтов (основного и моноширинного) и пиксельные переопределения.
class ThemeManager extends ChangeNotifier {
  ThemeManager._();
  static final ThemeManager instance = ThemeManager._();

  final List<InstalledThemeRecord> _custom = [];
  final Set<String> _loadedFontFamilies = {};
  String _activeId = 'default_indigo';
  ThemeOverrides _overrides = const ThemeOverrides();
  AppThemePack? _draftPack;

  String get activeId => _activeId;
  ThemeOverrides get overrides => _overrides;
  bool get hasDraft => _draftPack != null;
  List<InstalledThemeRecord> get customThemes => List.unmodifiable(_custom);
  List<AppThemePack> get allPacks => [
    ...builtInThemePacks,
    for (final c in _custom) c.pack,
  ];

  InstalledThemeRecord? get _activeCustom {
    for (final c in _custom) {
      if (c.pack.id == _activeId) return c;
    }
    return null;
  }

  AppThemePack get activeBasePack {
    if (_draftPack != null) return _draftPack!;
    for (final b in builtInThemePacks) {
      if (b.id == _activeId) return b;
    }
    return _activeCustom?.pack ?? builtInThemePacks.first;
  }

  /// Разбирает код темы (`theme.dart` или `theme.json`) и мгновенно применяет
  /// его в живой предпросмотр без перезаписи сохранённых тем.
  AppThemePack applyLiveCode(String source, {bool preferDart = true}) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Код темы пуст');
    }
    final AppThemePack parsed;
    final looksJson = trimmed.startsWith('{');
    if (looksJson && !preferDart) {
      parsed = AppThemePack.fromJson(jsonDecode(trimmed));
    } else if (!looksJson) {
      parsed = parseFlutterThemeSource(trimmed);
    } else {
      parsed = AppThemePack.fromJson(jsonDecode(trimmed));
    }
    _draftPack = parsed.copyWith(builtIn: false);
    _overrides = const ThemeOverrides();
    notifyListeners();
    return _draftPack!;
  }

  static ThemePalette _applyPaletteOverrides(
    ThemePalette base,
    ThemeOverrides o,
  ) {
    final m = o.paletteColors;
    if (o.customSeedArgb == null && m.isEmpty) return base;
    final gradStart = m['gradientStart'];
    final gradEnd = m['gradientEnd'];
    final nextGrad =
        (gradStart != null || gradEnd != null)
            ? <int>[
              gradStart ??
                  (base.gradientColors.isNotEmpty
                      ? base.gradientColors.first
                      : 0xFF1E3A5F),
              gradEnd ??
                  (base.gradientColors.length > 1
                      ? base.gradientColors.last
                      : 0xFF3D2C8D),
            ]
            : null;
    return base.copyWith(
      seedColor: o.customSeedArgb ?? m['seedColor'],
      accentColor: m['primary'] ?? m['accentColor'],
      tertiaryColor: m['tertiary'] ?? m['tertiaryColor'],
      background: m['scaffoldBackground'] ?? m['background'],
      appBarColor: m['appBarBackground'] ?? m['appBarColor'],
      appBarTextColor: m['appBarForeground'] ?? m['appBarTextColor'],
      cardColor: m['cardBackground'] ?? m['cardColor'],
      borderColor: m['cardBorderColor'] ?? m['borderColor'],
      dockColor: m['dockBackground'] ?? m['dockColor'],
      dockActiveColor: m['dockActiveColor'],
      dockInactiveColor: m['dockInactiveColor'],
      dockIndicatorColor: m['dockIndicatorColor'],
      quoteBackground: m['quoteBackground'],
      quoteBorderColor: m['quoteBorderColor'],
      quoteTextColor: m['quoteTextColor'],
      codeBackground: m['codeBackground'],
      codeBorderColor: m['codeBorderColor'],
      codeTextColor: m['codeTextColor'],
      spoilerBackground: m['spoilerBackground'],
      spoilerBorderColor: m['spoilerBorderColor'],
      spoilerHeaderColor: m['spoilerHeaderColor'],
      linkColor: m['linkColor'],
      buttonBackground: m['buttonBackground'],
      buttonTextColor: m['buttonForeground'] ?? m['buttonTextColor'],
      inputBackground: m['inputBackground'],
      inputBorderColor: m['inputBorderColor'],
      badgeBackground: m['badgeBackground'],
      shadowColor: m['shadowColor'],
      gradientColors: nextGrad,
    );
  }

  /// Итоговая тема с применёнными пользовательскими ползунками и флагами.
  AppThemePack get effectivePack {
    final base = activeBasePack;
    final o = _overrides;
    final eff =
        o.effect ??
        (o.liquidGlass == true
            ? ThemeEffect.liquidGlass
            : (o.liquidGlass == false && base.effect == ThemeEffect.liquidGlass)
            ? ThemeEffect.none
            : base.effect);
    final isGlass = eff == ThemeEffect.liquidGlass;
    final isBrutal = eff == ThemeEffect.brutalist;
    return base.copyWith(
      effect: eff,
      blurSigma:
          o.blurSigma ?? (isGlass ? math.max(base.blurSigma, 18.0) : 0.0),
      surfaceOpacity:
          o.surfaceOpacity ??
          (isGlass ? math.min(base.surfaceOpacity, 0.34) : base.surfaceOpacity),
      borderRadius: o.borderRadius ?? base.borderRadius,
      borderWidth:
          o.borderWidth ??
          (isGlass
              ? math.max(base.borderWidth, 1.0)
              : (isBrutal
                  ? math.max(base.borderWidth, 2.0)
                  : base.borderWidth)),
      specularIntensity:
          o.specularIntensity ??
          (isGlass
              ? (base.specularIntensity > 0 ? base.specularIntensity : 0.75)
              : 0.0),
      ambientMotion: o.ambientMotion ?? (isGlass ? base.ambientMotion : false),
      floatingDock: o.floatingDock ?? base.floatingDock,
      postDensity: o.postDensity ?? base.postDensity,
      light: _applyPaletteOverrides(base.light, o),
      dark: _applyPaletteOverrides(base.dark, o),
      geometry: base.geometry.copyWith(
        avatarRadius: o.avatarRadius,
        buttonRadius: o.buttonRadius,
        quoteBorderWidth: o.quoteBorderWidth,
        dockRadius: o.dockRadius,
        quoteRadius: o.quoteRadius,
        codeRadius: o.codeRadius,
        inputRadius: o.inputRadius,
        dockHeight: o.dockHeight,
        appBarHeight: o.appBarHeight,
      ),
      typography: base.typography.copyWith(
        fontScale: o.fontScale,
        lineHeight: o.lineHeight,
        uppercaseLabels: o.uppercaseLabels,
      ),
      chrome: base.chrome.copyWith(
        pattern: o.pattern,
        dockIndicator: o.dockIndicator,
        pageTransition: o.pageTransition,
        blurCards: o.blurCards,
        centerAppBarTitle: o.centerAppBarTitle,
        pressScale: o.pressScale,
        durationScale: o.durationScale,
      ),
      lens: base.lens.copyWith(
        width: o.lensWidth,
        strength: o.lensStrength,
        chromatic: o.lensChromatic,
        profile: o.lensProfile,
        highlightAngle: o.lensHighlightAngle,
        highlightWidth: o.lensHighlightWidth,
      ),
      interaction: base.interaction.copyWith(
        buttonFeedback: o.buttonFeedback,
        neighborReaction: o.neighborReaction,
        neighborShiftPx: o.neighborShiftPx,
        dockMorph: o.dockMorph,
        listEntrance: o.listEntrance,
        tabTransition: o.tabTransition,
        haptics: o.haptics,
        springStiffness: o.springStiffness,
        springDamping: o.springDamping,
        staggerMs: o.staggerMs,
      ),
    );
  }

  static const MethodChannel _filesChannel = MethodChannel(
    'com.glavakartela.fourpda/files',
  );

  /// Открывает системный проводник Android (Storage Access Framework — без
  /// запроса разрешений на доступ к памяти!) и сразу импортирует выбранный
  /// `.zip`, `.dart` или `.json` файл темы. Возвращает `null`, если пользователь
  /// отменил выбор.
  Future<AppThemePack?> pickAndImportThemeFile() async {
    final res = await _filesChannel.invokeMethod<Map<Object?, Object?>>(
      'pickThemeFile',
    );
    if (res == null) return null;
    final name = (res['name'] as String?)?.trim() ?? 'custom_theme';
    final rawBytes = res['bytes'];
    if (rawBytes is! Uint8List || rawBytes.isEmpty) {
      throw const FormatException('Выбранный файл пуст');
    }
    final baseId = name.replaceFirst(
      RegExp(r'\.(?:zip|json|dart)$', caseSensitive: false),
      '',
    );
    if (rawBytes.length >= 4 && rawBytes[0] == 0x50 && rawBytes[1] == 0x4B) {
      return importFromZipBytes(rawBytes, fallbackId: baseId);
    }
    final text = utf8.decode(rawBytes, allowMalformed: false);
    return importFromManifestText(
      text,
      fallbackId: baseId,
      preferDart: name.toLowerCase().endsWith('.dart'),
    );
  }

  /// Сохраняет текущую конфигурацию из «Движка кастомизации» как отдельную
  /// пользовательскую тему, чтобы к ней можно было возвращаться и делиться ею.
  Future<AppThemePack> saveCurrentAsCustomTheme(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Укажите название темы');
    }
    final id = trimmed
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final safeId =
        id.isEmpty ? 'custom_${DateTime.now().millisecondsSinceEpoch}' : id;
    final pack = effectivePack.copyWith(
      id: safeId,
      name: trimmed,
      author: 'Custom',
      builtIn: false,
    );
    _draftPack = null;
    return _installExtracted(ExtractedThemeArchive(pack: pack));
  }

  Directory? _themesDir() {
    final f = appConfigFile('theme_state.json');
    if (f == null) return null;
    return Directory('${f.parent.path}/themes');
  }

  Future<void> load() async {
    try {
      final stateFile = appConfigFile('theme_state.json');
      if (stateFile != null && stateFile.existsSync()) {
        final j = jsonDecode(await stateFile.readAsString());
        if (j is Map) {
          if (j['activeId'] is String && (j['activeId'] as String).isNotEmpty) {
            _activeId = j['activeId'] as String;
          }
          _overrides = ThemeOverrides.fromJson(j['overrides']);
        }
      }
      final dir = _themesDir();
      if (dir != null && dir.existsSync()) {
        _custom.clear();
        for (final ent in dir.listSync()) {
          if (ent is! Directory) continue;
          final manifest = File('${ent.path}/theme.json');
          if (!manifest.existsSync()) continue;
          try {
            final pack = AppThemePack.fromJson(
              jsonDecode(await manifest.readAsString()),
              fallbackId: ent.uri.pathSegments.where((s) => s.isNotEmpty).last,
            );
            String? findFile(String stem, List<String> exts) {
              for (final ext in exts) {
                final f = File('${ent.path}/$stem.$ext');
                if (f.existsSync()) return f.path;
              }
              return null;
            }

            _custom.add(
              InstalledThemeRecord(
                pack: pack,
                bgFilePath: findFile('bg', const [
                  'png',
                  'jpg',
                  'jpeg',
                  'webp',
                ]),
                fontFilePath: findFile('font', const ['ttf', 'otf']),
                monoFontFilePath: findFile('mono', const ['ttf', 'otf']),
              ),
            );
          } catch (_) {}
        }
      }
      final hasActive =
          builtInThemePacks.any((b) => b.id == _activeId) ||
          _custom.any((c) => c.pack.id == _activeId);
      if (!hasActive) {
        _activeId = builtInThemePacks.first.id;
      }
      await _ensureActiveFontLoaded();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveState() async {
    try {
      final f = appConfigFile('theme_state.json');
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode({'activeId': _activeId, 'overrides': _overrides.toJson()}),
      );
    } catch (_) {}
  }

  Future<void> _loadFontFile(String? path, String family) async {
    if (path == null || path.isEmpty || _loadedFontFamilies.contains(family)) {
      return;
    }
    try {
      final bytes = await File(path).readAsBytes();
      final loader = FontLoader(family);
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedFontFamilies.add(family);
    } catch (_) {}
  }

  Future<void> _ensureActiveFontLoaded() async {
    final rec = _activeCustom;
    if (rec == null) return;
    await _loadFontFile(
      rec.fontFilePath,
      rec.pack.fontFamily ?? 'theme_${rec.pack.id}',
    );
    await _loadFontFile(
      rec.monoFontFilePath,
      rec.pack.typography.monoFontFamily ?? 'theme_mono_${rec.pack.id}',
    );
  }

  Future<void> selectTheme(String id, {bool clearOverrides = true}) async {
    _activeId = id;
    _draftPack = null;
    if (clearOverrides) _overrides = const ThemeOverrides();
    await _ensureActiveFontLoaded();
    notifyListeners();
    await _saveState();
  }

  void updateOverrides(ThemeOverrides next) {
    _overrides = next;
    notifyListeners();
    _saveState();
  }

  void resetOverrides() {
    _draftPack = null;
    _overrides = const ThemeOverrides();
    notifyListeners();
    _saveState();
  }

  Future<void> deleteCustomTheme(String id) async {
    _custom.removeWhere((c) => c.pack.id == id);
    if (_activeId == id) {
      _activeId = 'default_indigo';
      _overrides = const ThemeOverrides();
    }
    try {
      final dir = _themesDir();
      if (dir != null) {
        final target = Directory('${dir.path}/$id');
        if (target.existsSync()) await target.delete(recursive: true);
      }
    } catch (_) {}
    notifyListeners();
    await _saveState();
  }

  Future<AppThemePack> importFromZipBytes(
    Uint8List bytes, {
    String? sourceUrl,
    String? fallbackId,
  }) async {
    final extracted = parseThemeZip(
      bytes,
      sourceUrl: sourceUrl,
      fallbackId: fallbackId,
    );
    return _installExtracted(extracted);
  }

  Future<AppThemePack> importFromFile(String filePath) async {
    final f = File(filePath.trim());
    if (!f.existsSync()) {
      throw const FormatException('Файл не найден');
    }
    final bytes = await f.readAsBytes();
    final name = f.uri.pathSegments.lastOrNull ?? 'custom_theme';
    final baseId = name.replaceFirst(
      RegExp(r'\.(?:zip|json|dart)$', caseSensitive: false),
      '',
    );
    if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return importFromZipBytes(bytes, fallbackId: baseId);
    }
    final str = utf8.decode(bytes, allowMalformed: false);
    return importFromManifestText(
      str,
      fallbackId: baseId,
      preferDart: name.toLowerCase().endsWith('.dart'),
    );
  }

  Future<AppThemePack> importFromJsonString(
    String jsonStr, {
    String? sourceUrl,
    String? fallbackId,
  }) async {
    final pack = AppThemePack.fromJson(
      jsonDecode(jsonStr),
      sourceUrl: sourceUrl,
      fallbackId: fallbackId,
    );
    return _installExtracted(ExtractedThemeArchive(pack: pack));
  }

  Future<AppThemePack> importFromDartString(
    String dartSource, {
    String? sourceUrl,
    String? fallbackId,
  }) async {
    final pack = parseFlutterThemeSource(
      dartSource,
      sourceUrl: sourceUrl,
      fallbackId: fallbackId,
    );
    return _installExtracted(ExtractedThemeArchive(pack: pack));
  }

  Future<AppThemePack> importFromManifestText(
    String text, {
    String? sourceUrl,
    String? fallbackId,
    bool preferDart = false,
  }) async {
    final pack = parseThemeManifestText(
      text,
      sourceUrl: sourceUrl,
      fallbackId: fallbackId,
      preferDart: preferDart,
    );
    return _installExtracted(ExtractedThemeArchive(pack: pack));
  }

  Future<AppThemePack> importFromUrl(String rawUrl) async {
    final candidates = resolveThemeDownloadCandidates(rawUrl);
    if (candidates.isEmpty) {
      throw const FormatException(
        'Укажите корректную ссылку на тему или GitHub',
      );
    }
    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 20);
    Object? lastError;
    try {
      for (final url in candidates) {
        try {
          final uri = Uri.parse(url);
          final req = await client
              .getUrl(uri)
              .timeout(const Duration(seconds: 20));
          req.headers.set(
            HttpHeaders.userAgentHeader,
            'FourPDA-Flutter-ThemeImporter/0.4',
          );
          final res = await req.close().timeout(const Duration(seconds: 25));
          if (res.statusCode != 200) {
            await res.drain<void>();
            lastError = HttpException('HTTP ${res.statusCode} ($url)');
            continue;
          }
          final b = BytesBuilder(copy: false);
          await for (final chunk in res.timeout(const Duration(seconds: 30))) {
            b.add(chunk);
            if (b.length > 25 * 1024 * 1024) {
              throw const FormatException(
                'Файл темы слишком большой (> 25 МБ)',
              );
            }
          }
          final bytes = b.takeBytes();
          if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
            return await importFromZipBytes(bytes, sourceUrl: rawUrl.trim());
          }
          final text = utf8.decode(bytes, allowMalformed: false);
          return await importFromManifestText(
            text,
            sourceUrl: rawUrl.trim(),
            preferDart: url.toLowerCase().endsWith('.dart'),
          );
        } catch (e) {
          lastError = e;
        }
      }
    } finally {
      client.close(force: true);
    }
    throw lastError ??
        const FormatException('Не удалось загрузить тему по ссылке');
  }

  Future<AppThemePack> _installExtracted(
    ExtractedThemeArchive extracted,
  ) async {
    var pack = extracted.pack;
    if (builtInThemePacks.any((b) => b.id == pack.id)) {
      pack = pack.copyWith(id: '${pack.id}_custom');
    }
    if (extracted.fontBytes != null &&
        (pack.fontFamily == null || pack.fontFamily!.isEmpty)) {
      pack = pack.copyWith(fontFamily: 'theme_${pack.id}');
    }
    if (extracted.monoFontBytes != null &&
        (pack.typography.monoFontFamily == null ||
            pack.typography.monoFontFamily!.isEmpty)) {
      pack = pack.copyWith(
        typography: pack.typography.copyWith(
          monoFontFamily: 'theme_mono_${pack.id}',
        ),
      );
    }

    String? bgPath;
    String? fontPath;
    String? monoPath;
    final dir = _themesDir();
    if (dir != null) {
      final target = Directory('${dir.path}/${pack.id}');
      await target.create(recursive: true);
      await File(
        '${target.path}/theme.json',
      ).writeAsString(pack.toPrettyJson());
      if (extracted.backgroundBytes != null) {
        final f = File('${target.path}/bg.${extracted.backgroundExt ?? 'png'}');
        await f.writeAsBytes(extracted.backgroundBytes!, flush: true);
        bgPath = f.path;
      }
      if (extracted.fontBytes != null) {
        final f = File('${target.path}/font.${extracted.fontExt ?? 'ttf'}');
        await f.writeAsBytes(extracted.fontBytes!, flush: true);
        fontPath = f.path;
      }
      if (extracted.monoFontBytes != null) {
        final f = File('${target.path}/mono.${extracted.monoFontExt ?? 'ttf'}');
        await f.writeAsBytes(extracted.monoFontBytes!, flush: true);
        monoPath = f.path;
      }
    }

    _custom.removeWhere((c) => c.pack.id == pack.id);
    _custom.insert(
      0,
      InstalledThemeRecord(
        pack: pack,
        bgFilePath: bgPath,
        fontFilePath: fontPath,
        monoFontFilePath: monoPath,
      ),
    );
    _activeId = pack.id;
    _overrides = const ThemeOverrides();
    await _ensureActiveFontLoaded();
    notifyListeners();
    await _saveState();
    return pack;
  }

  Future<List<File>> findLocalThemeFiles() async {
    final dirs = <Directory>[];
    try {
      final dl = await getDownloadsDirectory();
      if (dl != null) {
        dirs.add(dl);
        dirs.add(Directory('${dl.path}/4pda_downloads'));
      }
    } catch (_) {}
    try {
      final docs = await getApplicationDocumentsDirectory();
      dirs.add(docs);
      dirs.add(Directory('${docs.path}/4pda_downloads'));
    } catch (_) {}
    if (Platform.isAndroid) {
      dirs.add(Directory('/storage/emulated/0/Download'));
      dirs.add(Directory('/storage/emulated/0/Download/4pda_downloads'));
    }

    final found = <File>[];
    final seen = <String>{};
    for (final d in dirs) {
      try {
        if (!d.existsSync()) continue;
        for (final ent in d.listSync()) {
          if (ent is! File) continue;
          final low = ent.path.toLowerCase();
          if ((low.endsWith('.zip') ||
                  low.endsWith('.json') ||
                  low.endsWith('.dart')) &&
              seen.add(ent.path)) {
            found.add(ent);
          }
        }
      } catch (_) {}
    }
    found.sort(
      (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
    );
    return found.take(30).toList();
  }

  static FontWeight? _toWeight(int? w) => switch (w) {
    100 => FontWeight.w100,
    200 => FontWeight.w200,
    300 => FontWeight.w300,
    400 => FontWeight.w400,
    500 => FontWeight.w500,
    600 => FontWeight.w600,
    700 => FontWeight.w700,
    800 => FontWeight.w800,
    900 => FontWeight.w900,
    _ => null,
  };

  /// Строит полную Material 3 [ThemeData] + [FourpdaThemeExt], применяя все
  /// пиксельные токены (цвета, кнопки, инпуты, чипы, диалоги, шторки, типографику,
  /// тени, обводки, высоту AppBar, переходы экранов и кастомные эффекты).
  ThemeData buildTheme(Brightness brightness, AppLayout layout) {
    final pack = effectivePack;
    final palette = brightness == Brightness.dark ? pack.dark : pack.light;
    final geo = pack.geometry;
    final typo = pack.typography;
    final chrome = pack.chrome;

    final seed = Color(
      _overrides.customSeedArgb ?? palette.seedColor ?? layout.seedColorArgb,
    );
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    final isGlass =
        pack.effect == ThemeEffect.liquidGlass && pack.blurSigma > 0.5;
    final isBrutal = pack.effect == ThemeEffect.brutalist;
    final rec = _activeCustom;
    final bgPath = rec?.bgFilePath;
    final bgUrl =
        (pack.backgroundImage != null &&
                pack.backgroundImage!.startsWith('http'))
            ? pack.backgroundImage
            : null;
    final gradColors = [for (final c in palette.gradientColors) Color(c)];
    final hasCanvas =
        gradColors.length >= 2 ||
        chrome.pattern != ThemePatternType.none ||
        (bgPath != null && bgPath.isNotEmpty) ||
        (bgUrl != null && bgUrl.isNotEmpty);

    final dark = brightness == Brightness.dark;
    final effectiveGrads =
        gradColors.length >= 2
            ? gradColors
            : isGlass
            ? (dark
                ? [
                  Color.lerp(const Color(0xFF090D1A), seed, 0.16)!,
                  Color.lerp(const Color(0xFF101930), seed, 0.28)!,
                  Color.lerp(const Color(0xFF1A1230), seed, 0.20)!,
                ]
                : [
                  Color.lerp(const Color(0xFFF2F6FF), seed, 0.14)!,
                  Color.lerp(const Color(0xFFFDF4FF), seed, 0.10)!,
                  Color.lerp(const Color(0xFFEAF7FF), seed, 0.16)!,
                ])
            : const <Color>[];

    final scheme = baseScheme.copyWith(
      surface:
          palette.surface != null
              ? Color(palette.surface!)
              : baseScheme.surface,
      surfaceContainerHighest:
          palette.surfaceVariant != null
              ? Color(palette.surfaceVariant!)
              : baseScheme.surfaceContainerHighest,
      secondary:
          palette.accentColor != null
              ? Color(palette.accentColor!)
              : baseScheme.secondary,
      tertiary:
          palette.tertiaryColor != null
              ? Color(palette.tertiaryColor!)
              : baseScheme.tertiary,
      onSurface:
          palette.textColor != null
              ? Color(palette.textColor!)
              : baseScheme.onSurface,
      onSurfaceVariant:
          palette.secondaryTextColor != null
              ? Color(palette.secondaryTextColor!)
              : baseScheme.onSurfaceVariant,
      error:
          palette.errorColor != null
              ? Color(palette.errorColor!)
              : baseScheme.error,
      shadow:
          palette.shadowColor != null
              ? Color(palette.shadowColor!)
              : baseScheme.shadow,
    );

    final baseCard =
        palette.cardColor != null
            ? Color(palette.cardColor!)
            : scheme.surfaceContainerLow;
    final cardBg =
        isGlass
            ? baseCard.withValues(alpha: pack.surfaceOpacity.clamp(0.12, 0.92))
            : baseCard.withValues(alpha: pack.surfaceOpacity.clamp(0.25, 1.0));

    final borderCol = (palette.borderColor != null
            ? Color(palette.borderColor!)
            : (isGlass
                ? Colors.white
                : isBrutal
                ? scheme.onSurface
                : scheme.outlineVariant))
        .withValues(alpha: pack.borderOpacity.clamp(0.0, 1.0));

    final cardRadius = geo.cardRadius ?? pack.borderRadius;
    final btnRadius =
        geo.buttonRadius ?? (pack.borderRadius * 0.85).clamp(0, 999);
    final inputRadius =
        geo.inputRadius ?? (pack.borderRadius * 0.7).clamp(0, 32);
    final chipRadius =
        geo.chipRadius ?? (pack.borderRadius * 0.65).clamp(0, 999);
    final dialogRadius =
        geo.dialogRadius ?? (pack.borderRadius + 4).clamp(0, 36);
    final sheetRadius = geo.sheetRadius ?? (pack.borderRadius + 4).clamp(0, 36);

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(cardRadius),
      side:
          pack.borderWidth > 0.05
              ? BorderSide(color: borderCol, width: pack.borderWidth)
              : BorderSide.none,
    );

    final appBarBase =
        palette.appBarColor != null
            ? Color(palette.appBarColor!)
            : (isGlass ? baseCard : scheme.surface);
    final appBarBg =
        isGlass
            ? appBarBase.withValues(
              alpha: (pack.surfaceOpacity + 0.08).clamp(0.18, 0.85),
            )
            : appBarBase;

    final dockBase =
        palette.dockColor != null
            ? Color(palette.dockColor!)
            : (isGlass ? baseCard : scheme.surfaceContainer);
    final dockBg =
        isGlass
            ? dockBase.withValues(
              alpha: (pack.surfaceOpacity + 0.10).clamp(0.22, 0.88),
            )
            : dockBase;

    final scaffoldBg =
        (hasCanvas || isGlass)
            ? Colors.transparent
            : (palette.background != null
                ? Color(palette.background!)
                : scheme.surface);

    final monoFamily =
        typo.monoFontFamily ??
        (rec?.monoFontFilePath != null ? 'theme_mono_${pack.id}' : null);

    // Типографика
    final baseTheme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: pack.fontFamily,
    );
    TextStyle? tuneText(
      TextStyle? s, {
      bool isTitle = false,
      double? overrideSize,
    }) {
      if (s == null) return null;
      final scaledSize =
          overrideSize ??
          (s.fontSize != null ? s.fontSize! * typo.fontScale : null);
      return s.copyWith(
        fontSize: scaledSize,
        fontWeight:
            isTitle
                ? (_toWeight(typo.titleWeight) ?? s.fontWeight)
                : (_toWeight(typo.bodyWeight) ?? s.fontWeight),
        letterSpacing:
            isTitle
                ? (typo.titleLetterSpacing ?? s.letterSpacing)
                : (typo.bodyLetterSpacing ?? s.letterSpacing),
        height: typo.lineHeight ?? s.height,
      );
    }

    final tt = baseTheme.textTheme;
    final tunedTextTheme = tt.copyWith(
      headlineLarge: tuneText(tt.headlineLarge, isTitle: true),
      headlineMedium: tuneText(tt.headlineMedium, isTitle: true),
      headlineSmall: tuneText(tt.headlineSmall, isTitle: true),
      titleLarge: tuneText(tt.titleLarge, isTitle: true),
      titleMedium: tuneText(tt.titleMedium, isTitle: true),
      titleSmall: tuneText(tt.titleSmall, isTitle: true),
      bodyLarge: tuneText(tt.bodyLarge, overrideSize: typo.postFontSize),
      bodyMedium: tuneText(tt.bodyMedium, overrideSize: typo.postFontSize),
      bodySmall: tuneText(tt.bodySmall, overrideSize: typo.metaFontSize),
      labelLarge: tuneText(tt.labelLarge, isTitle: true),
      labelMedium: tuneText(tt.labelMedium, overrideSize: typo.metaFontSize),
      labelSmall: tuneText(tt.labelSmall, overrideSize: typo.metaFontSize),
    );

    final btnShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(btnRadius),
      side:
          (geo.buttonBorderWidth ?? (isBrutal ? pack.borderWidth : 0)) > 0.05
              ? BorderSide(
                color: borderCol,
                width: geo.buttonBorderWidth ?? pack.borderWidth,
              )
              : BorderSide.none,
    );

    final inputBorderW = geo.inputBorderWidth ?? (isBrutal ? 1.8 : 1.0);
    final inputBorderCol =
        palette.inputBorderColor != null
            ? Color(palette.inputBorderColor!)
            : (pack.borderWidth > 0.05 ? borderCol : scheme.outline);
    final inputFocusCol =
        palette.inputFocusedBorderColor != null
            ? Color(palette.inputFocusedBorderColor!)
            : scheme.primary;

    final ext = FourpdaThemeExt(
      effect: pack.effect,
      blurSigma: pack.blurSigma,
      surfaceOpacity: pack.surfaceOpacity,
      borderRadius: pack.borderRadius,
      borderWidth: pack.borderWidth,
      borderColor: borderCol,
      gradientColors: effectiveGrads,
      gradientAngle: palette.gradientAngle,
      backgroundOpacity: pack.backgroundOpacity,
      floatingDock: pack.floatingDock,
      postDensity: pack.postDensity,
      specularIntensity: isGlass ? pack.specularIntensity : 0.0,
      ambientMotion: isGlass && pack.ambientMotion,
      glassTintColor: baseCard,
      dockTintColor: dockBase,
      appBarTintColor: appBarBase,
      backgroundImagePath: bgPath,
      backgroundImageUrl: bgUrl,
      monoFontFamily: monoFamily,
      palette: palette,
      geometry: geo,
      typography: typo,
      chrome: chrome,
      lens: pack.lens.clamped(),
      interaction: pack.interaction.clamped(),
    );

    final dividerCol =
        palette.dividerColor != null
            ? Color(palette.dividerColor!)
            : scheme.outlineVariant;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: pack.fontFamily,
      textTheme: tunedTextTheme,
      scaffoldBackgroundColor: scaffoldBg,
      dividerColor: dividerCol,
      dividerTheme: DividerThemeData(
        color: dividerCol,
        thickness: geo.dividerThickness,
      ),
      iconTheme:
          chrome.iconSize != null
              ? IconThemeData(size: chrome.iconSize, color: scheme.onSurface)
              : null,
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: (isGlass || isBrutal) ? 0 : pack.cardElevation,
        shape: cardShape,
        surfaceTintColor: (isGlass || isBrutal) ? Colors.transparent : null,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor:
            palette.appBarTextColor != null
                ? Color(palette.appBarTextColor!)
                : null,
        centerTitle: chrome.centerAppBarTitle ? true : null,
        toolbarHeight: geo.appBarHeight,
        elevation: 0,
        scrolledUnderElevation: (isGlass || isBrutal) ? 0 : 2,
        surfaceTintColor: (isGlass || isBrutal) ? Colors.transparent : null,
        titleTextStyle:
            typo.appBarTitleSize != null ||
                    palette.appBarTextColor != null ||
                    typo.titleWeight != null
                ? tunedTextTheme.titleLarge?.copyWith(
                  fontSize: typo.appBarTitleSize,
                  color:
                      palette.appBarTextColor != null
                          ? Color(palette.appBarTextColor!)
                          : scheme.onSurface,
                )
                : null,
        shape:
            geo.appBarRadius != null
                ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(geo.appBarRadius!),
                  ),
                )
                : null,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: btnShape,
          backgroundColor:
              palette.buttonBackground != null
                  ? Color(palette.buttonBackground!)
                  : (isGlass
                      ? scheme.primary.withValues(alpha: dark ? 0.72 : 0.80)
                      : null),
          foregroundColor:
              palette.buttonTextColor != null
                  ? Color(palette.buttonTextColor!)
                  : null,
          side:
              isGlass
                  ? BorderSide(
                    color: Colors.white.withValues(alpha: dark ? 0.24 : 0.45),
                    width: 0.9,
                  )
                  : null,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor:
              isGlass
                  ? (dark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.42))
                  : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(btnRadius),
          ),
          side:
              (geo.buttonBorderWidth ??
                          (isBrutal || isGlass ? pack.borderWidth : 0)) >
                      0.05
                  ? BorderSide(
                    color:
                        isGlass
                            ? Colors.white.withValues(alpha: dark ? 0.22 : 0.55)
                            : borderCol,
                    width:
                        geo.buttonBorderWidth ??
                        math.max(pack.borderWidth, 0.9),
                  )
                  : null,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(btnRadius),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor:
            palette.chipBackground != null
                ? Color(palette.chipBackground!)
                : (isGlass
                    ? (dark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.white.withValues(alpha: 0.48))
                    : null),
        selectedColor:
            isGlass
                ? scheme.primary.withValues(alpha: dark ? 0.34 : 0.22)
                : null,
        labelStyle:
            palette.chipTextColor != null
                ? TextStyle(color: Color(palette.chipTextColor!))
                : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isGlass ? 999 : chipRadius),
        ),
        side:
            palette.chipBorderColor != null || isGlass
                ? BorderSide(
                  color:
                      palette.chipBorderColor != null
                          ? Color(palette.chipBorderColor!)
                          : Colors.white.withValues(alpha: dark ? 0.20 : 0.55),
                  width: math.max(pack.borderWidth, 0.8),
                )
                : null,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dockBg,
        height: geo.dockHeight,
        indicatorColor:
            palette.dockIndicatorColor != null
                ? Color(palette.dockIndicatorColor!)
                : null,
        surfaceTintColor: isGlass ? Colors.transparent : null,
        elevation: isGlass ? 0 : null,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dockBg,
        indicatorColor:
            palette.dockIndicatorColor != null
                ? Color(palette.dockIndicatorColor!)
                : null,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor:
            palette.dialogBackground != null
                ? Color(palette.dialogBackground!)
                : (isGlass
                    ? scheme.surface.withValues(alpha: dark ? 0.72 : 0.80)
                    : scheme.surfaceContainerHigh),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dialogRadius),
          side:
              pack.borderWidth > 0.05 || isGlass
                  ? BorderSide(
                    color:
                        isGlass
                            ? Colors.white.withValues(alpha: dark ? 0.24 : 0.60)
                            : borderCol,
                    width: math.max(pack.borderWidth, 0.9),
                  )
                  : BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor:
            palette.sheetBackground != null
                ? Color(palette.sheetBackground!)
                : (isGlass
                    ? scheme.surface.withValues(alpha: dark ? 0.74 : 0.82)
                    : scheme.surfaceContainerLow),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(sheetRadius),
          ),
          side:
              isGlass
                  ? BorderSide(
                    color: Colors.white.withValues(alpha: dark ? 0.22 : 0.55),
                    width: 0.9,
                  )
                  : BorderSide.none,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color:
            isGlass
                ? scheme.surface.withValues(alpha: dark ? 0.78 : 0.86)
                : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius.clamp(8, 22)),
          side:
              isGlass
                  ? BorderSide(
                    color: Colors.white.withValues(alpha: dark ? 0.22 : 0.55),
                    width: 0.9,
                  )
                  : BorderSide.none,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor:
            palette.snackBarBackground != null
                ? Color(palette.snackBarBackground!)
                : (isGlass
                    ? scheme.inverseSurface.withValues(alpha: 0.84)
                    : null),
        contentTextStyle:
            palette.snackBarTextColor != null
                ? TextStyle(color: Color(palette.snackBarTextColor!))
                : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius.clamp(4, 24)),
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor:
            palette.badgeBackground != null
                ? Color(palette.badgeBackground!)
                : null,
        textColor:
            palette.badgeTextColor != null
                ? Color(palette.badgeTextColor!)
                : null,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: palette.inputBackground != null || isGlass,
        fillColor:
            palette.inputBackground != null
                ? Color(palette.inputBackground!)
                : (isGlass
                    ? (dark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.white.withValues(alpha: 0.45))
                    : null),
        hintStyle:
            palette.hintColor != null
                ? TextStyle(color: Color(palette.hintColor!))
                : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(inputRadius),
          borderSide: BorderSide(color: inputBorderCol, width: inputBorderW),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(inputRadius),
          borderSide: BorderSide(color: inputBorderCol, width: inputBorderW),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(inputRadius),
          borderSide: BorderSide(
            color: inputFocusCol,
            width: math.max(inputBorderW, 1.8),
          ),
        ),
      ),
      pageTransitionsTheme:
          chrome.pageTransition == ThemePageTransition.system
              ? null
              : PageTransitionsTheme(
                builders: {
                  for (final platform in TargetPlatform.values)
                    platform: _ThemedPageTransitionsBuilder(
                      chrome.pageTransition,
                    ),
                },
              ),
      extensions: [ext],
    );
  }
}

/// Кастомный переход между экранами, управляемый токеном `chrome.pageTransition`.
class _ThemedPageTransitionsBuilder extends PageTransitionsBuilder {
  const _ThemedPageTransitionsBuilder(this.kind);
  final ThemePageTransition kind;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (kind == ThemePageTransition.none ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return switch (kind) {
      ThemePageTransition.fade => FadeTransition(opacity: curved, child: child),
      ThemePageTransition.zoom => FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      ),
      ThemePageTransition.slide => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.18, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      ),
      _ => child,
    };
  }
}

/// Подложка-холст приложения: градиенты (`linear`/`radial`/`sweep`), живые
/// световые пятна Liquid Glass, процедурные текстуры (`dots`/`grid`/`diagonal`/
/// `crosshatch`/`scanlines`) и обои из `.zip` / URL.
class ThemeBackdropCanvas extends StatefulWidget {
  const ThemeBackdropCanvas({super.key, required this.child});
  final Widget child;

  @override
  State<ThemeBackdropCanvas> createState() => _ThemeBackdropCanvasState();
}

class _ThemeBackdropCanvasState extends State<ThemeBackdropCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _syncAnimation(bool shouldRun) {
    if (shouldRun && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!shouldRun && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final animate = ext.isGlass && ext.ambientMotion && !reducedMotion;
    _syncAnimation(animate);

    if (!ext.hasCustomCanvas && !ext.isGlass) return widget.child;

    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rad = ext.gradientAngle * math.pi / 180.0;
    final begin = Alignment(-math.cos(rad), -math.sin(rad));
    final end = Alignment(math.cos(rad), math.sin(rad));
    final hasFile =
        ext.backgroundImagePath != null &&
        File(ext.backgroundImagePath!).existsSync();
    final fit = switch (ext.chrome.backgroundFit) {
      'contain' => BoxFit.contain,
      'fill' => BoxFit.fill,
      _ => BoxFit.cover,
    };
    final repeat =
        ext.chrome.backgroundFit == 'repeat'
            ? ImageRepeat.repeat
            : ImageRepeat.noRepeat;

    Gradient? buildGradient() {
      if (ext.gradientColors.length < 2) return null;
      return switch (ext.palette.gradientType) {
        ThemeGradientType.radial => RadialGradient(
          radius: 1.15,
          colors: ext.gradientColors,
        ),
        ThemeGradientType.sweep => SweepGradient(colors: ext.gradientColors),
        ThemeGradientType.linear => LinearGradient(
          begin: begin,
          end: end,
          colors: ext.gradientColors,
        ),
      };
    }

    final grad = buildGradient();

    return Stack(
      fit: StackFit.expand,
      children: [
        if (grad != null)
          DecoratedBox(decoration: BoxDecoration(gradient: grad))
        else
          ColoredBox(
            color:
                ext.palette.background != null
                    ? Color(ext.palette.background!)
                    : cs.surface,
          ),
        if (ext.isGlass)
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder:
                  (_, _) => CustomPaint(
                    painter: _LiquidAmbientOrbsPainter(
                      phase: animate ? _ctrl.value : 0.18,
                      primary: cs.primary,
                      secondary: cs.tertiary,
                      dark: dark,
                    ),
                  ),
            ),
          ),
        if (ext.chrome.pattern != ThemePatternType.none)
          RepaintBoundary(
            child: CustomPaint(
              painter: _ThemePatternPainter(
                pattern: ext.chrome.pattern,
                scale: ext.chrome.patternScale,
                color: (ext.palette.patternColor != null
                        ? Color(ext.palette.patternColor!)
                        : cs.onSurface)
                    .withValues(
                      alpha: ext.palette.patternOpacity.clamp(0.01, 0.8),
                    ),
              ),
            ),
          ),
        if (hasFile)
          Opacity(
            opacity: ext.backgroundOpacity.clamp(0.05, 1.0),
            child: Image.file(
              File(ext.backgroundImagePath!),
              fit: repeat == ImageRepeat.repeat ? null : fit,
              repeat: repeat,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          )
        else if (ext.backgroundImageUrl != null &&
            ext.backgroundImageUrl!.startsWith('http'))
          Opacity(
            opacity: ext.backgroundOpacity.clamp(0.05, 1.0),
            child: Image.network(
              ext.backgroundImageUrl!,
              fit: repeat == ImageRepeat.repeat ? null : fit,
              repeat: repeat,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        widget.child,
      ],
    );
  }
}

/// Процедурный рисовальщик текстур фона: точки, сетка, диагонали, штриховка и
/// CRT-линии (scanlines) — пиксельная кастомизация холста без внешних ассетов.
class _ThemePatternPainter extends CustomPainter {
  const _ThemePatternPainter({
    required this.pattern,
    required this.scale,
    required this.color,
  });

  final ThemePatternType pattern;
  final double scale;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final step = scale.clamp(6.0, 80.0);
    final paint =
        Paint()
          ..color = color
          ..strokeWidth = 1.0
          ..style = PaintingStyle.stroke;

    switch (pattern) {
      case ThemePatternType.dots:
        paint.style = PaintingStyle.fill;
        final r = (step * 0.08).clamp(1.0, 3.0);
        for (var y = step * 0.5; y < size.height; y += step) {
          for (var x = step * 0.5; x < size.width; x += step) {
            canvas.drawCircle(Offset(x, y), r, paint);
          }
        }
      case ThemePatternType.grid:
        for (var x = 0.0; x < size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        }
        for (var y = 0.0; y < size.height; y += step) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case ThemePatternType.diagonal:
        for (var x = -size.height; x < size.width + size.height; x += step) {
          canvas.drawLine(
            Offset(x, 0),
            Offset(x + size.height, size.height),
            paint,
          );
        }
      case ThemePatternType.crosshatch:
        for (var x = -size.height; x < size.width + size.height; x += step) {
          canvas.drawLine(
            Offset(x, 0),
            Offset(x + size.height, size.height),
            paint,
          );
          canvas.drawLine(
            Offset(x + size.height, 0),
            Offset(x, size.height),
            paint,
          );
        }
      case ThemePatternType.scanlines:
        final lineStep = (step * 0.25).clamp(3.0, 10.0);
        for (var y = 0.0; y < size.height; y += lineStep) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
        }
      case ThemePatternType.none:
        break;
    }
  }

  @override
  bool shouldRepaint(_ThemePatternPainter old) =>
      old.pattern != pattern || old.scale != scale || old.color != color;
}

class _LiquidAmbientOrbsPainter extends CustomPainter {
  const _LiquidAmbientOrbsPainter({
    required this.phase,
    required this.primary,
    required this.secondary,
    required this.dark,
  });

  final double phase;
  final Color primary;
  final Color secondary;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * 2 * math.pi;
    final shortest = math.min(size.width, size.height);
    final alpha1 = dark ? 0.24 : 0.18;
    final alpha2 = dark ? 0.20 : 0.14;
    final alpha3 = dark ? 0.16 : 0.12;

    void orb(Offset center, double radius, Color color) {
      final paint =
          Paint()
            ..shader = RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
              stops: const [0.0, 1.0],
            ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    orb(
      Offset(
        size.width * (0.20 + 0.08 * math.sin(t)),
        size.height * (0.16 + 0.06 * math.cos(t)),
      ),
      shortest * 0.56,
      primary.withValues(alpha: alpha1),
    );
    orb(
      Offset(
        size.width * (0.82 + 0.07 * math.cos(t + 1.4)),
        size.height * (0.48 + 0.08 * math.sin(t + 0.9)),
      ),
      shortest * 0.52,
      secondary.withValues(alpha: alpha2),
    );
    orb(
      Offset(
        size.width * (0.44 + 0.09 * math.sin(t + 2.7)),
        size.height * (0.86 + 0.05 * math.cos(t + 2.1)),
      ),
      shortest * 0.48,
      Color.lerp(primary, secondary, 0.5)!.withValues(alpha: alpha3),
    );
  }

  @override
  bool shouldRepaint(_LiquidAmbientOrbsPainter old) =>
      old.phase != phase ||
      old.primary != primary ||
      old.secondary != secondary ||
      old.dark != dark;
}

class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.radius,
    required this.borderWidth,
    required this.borderColor,
    required this.specularIntensity,
    required this.highlightAngle,
    required this.highlightWidth,
    required this.dark,
  });

  final BorderRadius radius;
  final double borderWidth;
  final Color borderColor;
  final double specularIntensity;
  final double highlightAngle;
  final double highlightWidth;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final strokeW = borderWidth.clamp(0.6, 3.0);
    final rrect = radius.toRRect(rect).deflate(strokeW * 0.5);

    final spec = specularIntensity.clamp(0.0, 1.0);
    final hw = highlightWidth.clamp(0.0, 1.0);
    // CSS-конвенция угла: 135° = верхний левый -> нижний правый, 180° = верх -> низ.
    final theta = highlightAngle * math.pi / 180.0;
    final dx = math.sin(theta);
    final dy = -math.cos(theta);
    final begin = Alignment(-dx, -dy);
    final end = Alignment(dx, dy);

    // Двойной блик по оптике `IconRecolorLiquid/engine.rs`:
    // 1) мягкий верхний глянец (top sheen),
    // 2) яркая освещённая грань + прозрачная середина + противоположная каустика,
    // 3) внутренняя тонкая световая линия (hairline).
    if (spec > 0.08) {
      final sheenPaint =
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: (dark ? 0.08 : 0.20) * spec),
                Colors.transparent,
              ],
              stops: const [0.0, 0.58],
            ).createShader(rect);
      canvas.drawRRect(rrect, sheenPaint);
    }

    final topBright =
        dark
            ? Colors.white.withValues(
              alpha: (0.22 + 0.48 * spec).clamp(0, 0.78),
            )
            : Colors.white.withValues(
              alpha: (0.50 + 0.45 * spec).clamp(0, 0.96),
            );
    final sideSoft = borderColor.withValues(
      alpha: (borderColor.a * (0.20 + 0.25 * spec)).clamp(0.03, 0.36),
    );
    final oppositeCaustic =
        dark
            ? Colors.white.withValues(
              alpha: (0.14 + 0.28 * spec).clamp(0, 0.46),
            )
            : Colors.white.withValues(
              alpha: (0.26 + 0.38 * spec).clamp(0, 0.74),
            );

    final midStop = (0.14 + 0.68 * hw).clamp(0.14, 0.86);
    final rimPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..shader = LinearGradient(
            begin: begin,
            end: end,
            colors: [topBright, sideSoft, oppositeCaustic],
            stops: [0.0, midStop, 1.0],
          ).createShader(rect);
    canvas.drawRRect(rrect, rimPaint);

    if (spec > 0.08 && hw > 0.01) {
      final innerRect = rrect.deflate(strokeW * 0.95);
      final innerStop = (0.08 + 0.82 * hw).clamp(0.08, 0.92);
      final innerPaint =
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.75
            ..shader = LinearGradient(
              begin: begin,
              end: end,
              colors: [
                Colors.white.withValues(alpha: (dark ? 0.24 : 0.46) * spec),
                Colors.transparent,
                Colors.white.withValues(alpha: (dark ? 0.08 : 0.18) * spec),
              ],
              stops: [0.0, innerStop, 1.0],
            ).createShader(rect);
      canvas.drawRRect(innerRect, innerPaint);
    }
  }

  @override
  bool shouldRepaint(_LiquidGlassRimPainter old) =>
      old.radius != radius ||
      old.borderWidth != borderWidth ||
      old.borderColor != borderColor ||
      old.specularIntensity != specularIntensity ||
      old.highlightAngle != highlightAngle ||
      old.highlightWidth != highlightWidth ||
      old.dark != dark;
}

/// Универсальная тематическая поверхность:
/// - в `liquidGlass`: настоящее размытие `BackdropFilter` + перелив + фаска;
/// - в `brutalist`: жёсткая смещённая 0-blur тень и контрастная обводка;
/// - в `neomorphic`: мягкая двойная объёмная тень (свет + тень);
/// - в `retro`: чёткая пиксельная рамка;
/// - в любой теме: поддерживает кастомные тени (`chrome.shadow*`).
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.blurSigma,
    this.tintColor,
    this.opacity,
    this.padding,
    this.margin,
    this.enableBlur = true,
    this.elevated = false,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final double? blurSigma;
  final Color? tintColor;
  final double? opacity;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool enableBlur;
  final bool elevated;

  List<BoxShadow>? _buildShadows(FourpdaThemeExt ext, ThemeData t, bool dark) {
    final c = ext.chrome;
    final shadowBase =
        ext.palette.shadowColor != null
            ? Color(ext.palette.shadowColor!)
            : Colors.black;

    if (ext.isBrutalist) {
      return [
        BoxShadow(
          color: shadowBase.withValues(alpha: c.shadowOpacity ?? 0.92),
          blurRadius: c.shadowBlur ?? 0,
          spreadRadius: c.shadowSpread ?? 0,
          offset: Offset(c.shadowOffsetX ?? 4, c.shadowOffsetY ?? 4),
        ),
      ];
    }
    if (ext.isNeomorphic) {
      final blur = c.shadowBlur ?? 14;
      final d = c.shadowOffsetY ?? 5;
      return [
        BoxShadow(
          color: Colors.white.withValues(alpha: dark ? 0.08 : 0.85),
          blurRadius: blur,
          offset: Offset(-d, -d),
        ),
        BoxShadow(
          color: shadowBase.withValues(alpha: dark ? 0.55 : 0.16),
          blurRadius: blur,
          offset: Offset(d, d),
        ),
      ];
    }
    if (c.shadowOpacity != null ||
        c.shadowBlur != null ||
        c.shadowOffsetX != null ||
        c.shadowOffsetY != null) {
      return [
        BoxShadow(
          color: shadowBase.withValues(
            alpha: (c.shadowOpacity ?? (dark ? 0.42 : 0.14)).clamp(0, 1),
          ),
          blurRadius: c.shadowBlur ?? 16,
          spreadRadius: c.shadowSpread ?? -2,
          offset: Offset(c.shadowOffsetX ?? 0, c.shadowOffsetY ?? 6),
        ),
      ];
    }
    if (ext.isGlass && elevated) {
      final spec = ext.specularIntensity.clamp(0.0, 1.0);
      return [
        BoxShadow(
          color: shadowBase.withValues(alpha: dark ? 0.42 : 0.12),
          blurRadius: dark ? 26 : 20,
          offset: const Offset(0, 10),
          spreadRadius: -4,
        ),
        if (spec > 0.2)
          BoxShadow(
            color: t.colorScheme.primary.withValues(
              alpha: (dark ? 0.12 : 0.06) * spec,
            ),
            blurRadius: 18,
            offset: const Offset(0, 4),
            spreadRadius: -6,
          ),
      ];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final radius =
        borderRadius ?? BorderRadius.circular(ext.resolvedCardRadius);

    if (!ext.hasCustomSurface) {
      Widget content = child;
      if (padding != null) content = Padding(padding: padding!, child: content);
      if (margin != null) content = Padding(padding: margin!, child: content);
      return content;
    }

    final baseTint =
        tintColor ??
        (ext.glassTintColor.a > 0
            ? ext.glassTintColor
            : t.colorScheme.surfaceContainerLow);
    final shadows = _buildShadows(ext, t, dark);

    // Не-стеклянные кастомные эффекты (Neo-Brutalism, Neomorphic, Retro, кастомные тени)
    if (!ext.isGlass) {
      final bw =
          ext.borderWidth > 0.05
              ? ext.borderWidth
              : (ext.isBrutalist ? 2.0 : (ext.isRetro ? 1.5 : 0.0));
      Widget box = Container(
        decoration: BoxDecoration(
          color: baseTint.withValues(alpha: ext.surfaceOpacity.clamp(0.25, 1)),
          borderRadius: radius,
          border:
              bw > 0.05
                  ? Border.all(
                    color:
                        ext.borderColor.a > 0
                            ? ext.borderColor
                            : t.colorScheme.onSurface,
                    width: bw,
                  )
                  : null,
          boxShadow: shadows,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child:
                padding != null
                    ? Padding(padding: padding!, child: child)
                    : child,
          ),
        ),
      );
      if (margin != null) box = Padding(padding: margin!, child: box);
      return box;
    }

    final sigma = (blurSigma ?? ext.blurSigma).clamp(0.0, 32.0);
    final alpha = (opacity ?? ext.surfaceOpacity).clamp(0.08, 0.92);
    final spec = ext.specularIntensity.clamp(0.0, 1.0);
    final shouldBlur = (enableBlur || ext.chrome.blurCards) && sigma > 0.5;
    final hasCustomTint = tintColor != null || ext.glassTintColor.a > 0.01;

    if (shouldBlur) {
      final settings = LiquidLens.buildSettings(
        sigma: sigma,
        intensity: spec,
        lens: ext.lens,
        tintColor: hasCustomTint ? baseTint : Colors.transparent,
        tintStrength:
            hasCustomTint
                ? (alpha * 0.45).clamp(0.0, 0.45)
                : (elevated ? 0.08 : 0.0),
        adaptiveTint: true,
      );
      return GlassContainer(
        useOwnLayer: true,
        shape: LiquidRoundedSuperellipse(
          borderRadius: radius.topLeft.x.clamp(0.0, 48.0),
        ),
        settings: settings,
        allowElevation: elevated,
        padding: padding,
        margin: margin,
        child: Material(type: MaterialType.transparency, child: child),
      );
    }

    final topAlpha = (alpha + (dark ? 0.08 : 0.14)).clamp(0.12, 0.94);
    final botAlpha = (alpha - 0.04).clamp(0.08, 0.88);
    Widget inner = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              baseTint,
              Colors.white,
              dark ? 0.09 * spec : 0.24 * spec,
            )!.withValues(alpha: topAlpha),
            baseTint.withValues(alpha: alpha),
            Color.lerp(
              baseTint,
              t.colorScheme.primary,
              0.06 * spec,
            )!.withValues(alpha: botAlpha),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child:
            padding != null ? Padding(padding: padding!, child: child) : child,
      ),
    );

    inner = ClipRRect(
      borderRadius: radius,
      child: CustomPaint(
        foregroundPainter:
            (ext.borderWidth > 0.05 || spec > 0.05)
                ? _LiquidGlassRimPainter(
                  radius: radius,
                  borderWidth: math.max(ext.borderWidth, 0.9),
                  borderColor: ext.borderColor,
                  specularIntensity: spec,
                  highlightAngle: ext.lens.highlightAngle,
                  highlightWidth: ext.lens.highlightWidth,
                  dark: dark,
                )
                : null,
        child: inner,
      ),
    );

    if (shadows != null && shadows.isNotEmpty) {
      inner = DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
        child: inner,
      );
    }

    if (margin != null) return Padding(padding: margin!, child: inner);
    return inner;
  }
}

/// Стеклянная подложка `flexibleSpace` для AppBar в режиме Liquid Glass.
class GlassAppBarBackdrop extends StatelessWidget {
  const GlassAppBarBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass) return const SizedBox.shrink();
    final t = Theme.of(context);
    final hasTint = ext.appBarTintColor.a > 0;
    final tint = hasTint ? ext.appBarTintColor : t.colorScheme.surface;
    final alpha = (ext.surfaceOpacity + 0.06).clamp(0.14, 0.55);
    final spec = ext.specularIntensity.clamp(0.0, 1.0);
    final r = (ext.geometry.appBarRadius ?? 0.0).clamp(0.0, 32.0);
    final settings = LiquidLens.buildSettings(
      sigma: (ext.blurSigma * 0.9).clamp(6, 28),
      intensity: spec,
      lens: ext.lens,
      tintColor: hasTint ? tint : Colors.transparent,
      tintStrength: hasTint ? alpha : 0.0,
      adaptiveTint: true,
    );

    return GlassContainer(
      useOwnLayer: true,
      shape: LiquidRoundedRectangle(borderRadius: r),
      settings: settings,
      child: const SizedBox.expand(),
    );
  }
}

/// Выполняет тактильный виброотклик согласно `ThemeHapticStyle`.
void triggerThemeHaptic(ThemeHapticStyle style) {
  switch (style) {
    case ThemeHapticStyle.none:
      return;
    case ThemeHapticStyle.light:
      HapticFeedback.lightImpact();
    case ThemeHapticStyle.medium:
      HapticFeedback.mediumImpact();
    case ThemeHapticStyle.heavy:
      HapticFeedback.heavyImpact();
    case ThemeHapticStyle.selection:
      HapticFeedback.selectionClick();
  }
}

/// Тактильный отклик нажатия с полноценной физикой пружины (`SpringSimulation`),
/// 7 режимами отклика (`scale`, `bounce`, `glow`, `lift`, `wiggle`, `ripple`,
/// `none`), виброоткликом (`haptics`) и оповещением соседей (`onPressStateChanged`).
class TactileGlassPress extends StatefulWidget {
  const TactileGlassPress({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius,
    this.scaleDown,
    this.semanticLabel,
    this.selected,
    this.tooltip,
    this.onPressStateChanged,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final double? scaleDown;
  final String? semanticLabel;
  final bool? selected;
  final String? tooltip;
  final ValueChanged<bool>? onPressStateChanged;

  @override
  State<TactileGlassPress> createState() => _TactileGlassPressState();
}

class _TactileGlassPressState extends State<TactileGlassPress>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _springCtrl;

  @override
  void initState() {
    super.initState();
    _springCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _springCtrl.dispose();
    super.dispose();
  }

  void _setPressed(bool v, FourpdaThemeExt ext, bool reduced) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
    widget.onPressStateChanged?.call(v);
    if (v) {
      triggerThemeHaptic(ext.interaction.haptics);
    }
    if (reduced ||
        ext.interaction.buttonFeedback == ThemeButtonFeedback.none ||
        ext.chrome.durationScale <= 0.01) {
      _springCtrl.value = v ? 1.0 : 0.0;
      return;
    }
    final inter = ext.interaction.clamped();
    final desc = SpringDescription(
      mass: 1.0,
      stiffness: inter.springStiffness,
      damping:
          v
              ? math.max(inter.springDamping, 26.0)
              : (inter.buttonFeedback == ThemeButtonFeedback.bounce
                  ? (inter.springDamping * 0.62).clamp(6.0, 28.0)
                  : inter.springDamping),
    );
    _springCtrl.animateWith(
      SpringSimulation(desc, _springCtrl.value, v ? 1.0 : 0.0, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final cs = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final radius = widget.borderRadius ?? BorderRadius.circular(16);
    final targetScale = widget.scaleDown ?? ext.chrome.pressScale;
    final fb = ext.interaction.buttonFeedback;

    Widget core = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: radius,
        splashFactory:
            fb == ThemeButtonFeedback.ripple
                ? InkRipple.splashFactory
                : NoSplash.splashFactory,
        highlightColor:
            fb == ThemeButtonFeedback.ripple
                ? cs.primary.withValues(alpha: 0.12)
                : Colors.transparent,
        onTapDown:
            widget.onTap != null
                ? (_) => _setPressed(true, ext, reduced)
                : null,
        onTapUp: (_) => _setPressed(false, ext, reduced),
        onTapCancel: () => _setPressed(false, ext, reduced),
        onTap: widget.onTap,
        child: widget.child,
      ),
    );

    if (!reduced &&
        fb != ThemeButtonFeedback.none &&
        fb != ThemeButtonFeedback.ripple) {
      core = AnimatedBuilder(
        animation: _springCtrl,
        builder: (context, child) {
          final p =
              _springCtrl.value; // 0 = покой, 1 = нажато, <0 = перелёт пружины
          double sc = 1.0;
          double dy = 0.0;
          double rot = 0.0;
          switch (fb) {
            case ThemeButtonFeedback.scale:
            case ThemeButtonFeedback.bounce:
              sc = (1.0 - (1.0 - targetScale) * p).clamp(0.75, 1.12);
            case ThemeButtonFeedback.lift:
              sc = (1.0 - (1.0 - targetScale) * 0.35 * p).clamp(0.85, 1.08);
              dy = ext.isBrutalist ? (3.0 * p) : (-3.0 * p);
            case ThemeButtonFeedback.wiggle:
              sc = (1.0 - (1.0 - targetScale) * 0.6 * p).clamp(0.82, 1.08);
              rot = 0.045 * p;
            case ThemeButtonFeedback.glow:
              sc = (1.0 - (1.0 - targetScale) * 0.5 * p).clamp(0.85, 1.06);
            case ThemeButtonFeedback.ripple:
            case ThemeButtonFeedback.none:
              break;
          }
          Widget transformed = Transform(
            alignment: Alignment.center,
            transform:
                Matrix4.identity()
                  ..translateByDouble(0.0, dy, 0.0, 1.0)
                  ..rotateZ(rot)
                  ..scaleByDouble(sc, sc, 1.0, 1.0),
            child: child,
          );
          if (fb == ThemeButtonFeedback.glow && p > 0.02) {
            transformed = DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: cs.primary.withValues(
                      alpha: (0.42 * p).clamp(0, 0.5),
                    ),
                    blurRadius: 18 * p.clamp(0.0, 1.3),
                    spreadRadius: 1.5 * p.clamp(0.0, 1.3),
                  ),
                ],
              ),
              child: transformed,
            );
          }
          return transformed;
        },
        child: core,
      );
    }

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      core = Tooltip(message: widget.tooltip!, child: core);
    }
    if (widget.semanticLabel != null || widget.selected != null) {
      core = Semantics(
        button: true,
        selected: widget.selected,
        label: widget.semanticLabel,
        child: core,
      );
    }
    return core;
  }
}

/// Группа интерактивных кнопок с живым взаимодействием между соседями:
/// при нажатии на одну кнопку соседние могут отталкиваться (`repel`),
/// притягиваться (`magnetic`), приглушаться (`dim`) или пускать волну (`wave`).
class InteractiveButtonGroup extends StatefulWidget {
  const InteractiveButtonGroup({
    super.key,
    required this.items,
    this.spacing = 8.0,
  });

  final List<({IconData icon, String label, bool selected, VoidCallback onTap})>
  items;
  final double spacing;

  @override
  State<InteractiveButtonGroup> createState() => _InteractiveButtonGroupState();
}

class _InteractiveButtonGroupState extends State<InteractiveButtonGroup> {
  int? _pressedIdx;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final inter = ext.interaction.clamped();
    final radius = BorderRadius.circular(ext.resolvedButtonRadius);

    return Row(
      children: [
        for (var i = 0; i < widget.items.length; i++) ...[
          if (i > 0) SizedBox(width: widget.spacing),
          Expanded(
            child: _NeighborReactiveSlot(
              index: i,
              pressedIndex: _pressedIdx,
              reaction: inter.neighborReaction,
              shiftPx: inter.neighborShiftPx,
              reduced: reduced,
              ext: ext,
              child:
                  ext.isGlass
                      ? Listener(
                        onPointerDown: (_) => setState(() => _pressedIdx = i),
                        onPointerUp:
                            (_) => setState(() {
                              if (_pressedIdx == i) _pressedIdx = null;
                            }),
                        onPointerCancel:
                            (_) => setState(() {
                              if (_pressedIdx == i) _pressedIdx = null;
                            }),
                        child: GlassButton.custom(
                          useOwnLayer: true,
                          onTap: widget.items[i].onTap,
                          height: 40,
                          shape: LiquidRoundedSuperellipse(
                            borderRadius: ext.resolvedButtonRadius.clamp(
                              6.0,
                              24.0,
                            ),
                          ),
                          style:
                              widget.items[i].selected
                                  ? GlassButtonStyle.prominent
                                  : GlassButtonStyle.filled,
                          tintColor:
                              widget.items[i].selected ? cs.primary : null,
                          settings: LiquidLens.buildSettings(
                            sigma: ext.blurSigma,
                            intensity: ext.specularIntensity,
                            lens: ext.lens,
                            tintColor:
                                widget.items[i].selected
                                    ? cs.primary
                                    : Colors.transparent,
                            tintStrength: widget.items[i].selected ? 0.30 : 0.0,
                            adaptiveTint: true,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  widget.items[i].icon,
                                  size: 16,
                                  color:
                                      widget.items[i].selected
                                          ? cs.onPrimary
                                          : cs.onSurfaceVariant,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    ext.formatLabel(widget.items[i].label),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.textTheme.labelMedium?.copyWith(
                                      fontWeight:
                                          widget.items[i].selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                      color:
                                          widget.items[i].selected
                                              ? cs.onPrimary
                                              : cs.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      : TactileGlassPress(
                        borderRadius: radius,
                        selected: widget.items[i].selected,
                        semanticLabel: widget.items[i].label,
                        onPressStateChanged:
                            (down) => setState(() {
                              _pressedIdx =
                                  down
                                      ? i
                                      : (_pressedIdx == i ? null : _pressedIdx);
                            }),
                        onTap: widget.items[i].onTap,
                        child: AnimatedContainer(
                          duration: ext.scaleDuration(
                            const Duration(milliseconds: 200),
                            reducedMotion: reduced,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            color:
                                widget.items[i].selected
                                    ? cs.primaryContainer
                                    : cs.surfaceContainerHighest.withValues(
                                      alpha: 0.9,
                                    ),
                            border: Border.all(
                              color:
                                  widget.items[i].selected
                                      ? cs.primary
                                      : ext.borderColor.a > 0
                                      ? ext.borderColor
                                      : cs.outlineVariant,
                              width: widget.items[i].selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                widget.items[i].icon,
                                size: 16,
                                color:
                                    widget.items[i].selected
                                        ? cs.onPrimaryContainer
                                        : cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  ext.formatLabel(widget.items[i].label),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.textTheme.labelMedium?.copyWith(
                                    fontWeight:
                                        widget.items[i].selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                    color:
                                        widget.items[i].selected
                                            ? cs.onPrimaryContainer
                                            : cs.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
            ),
          ),
        ],
      ],
    );
  }
}

class _NeighborReactiveSlot extends StatelessWidget {
  const _NeighborReactiveSlot({
    required this.index,
    required this.pressedIndex,
    required this.reaction,
    required this.shiftPx,
    required this.reduced,
    required this.ext,
    required this.child,
  });

  final int index;
  final int? pressedIndex;
  final ThemeNeighborReaction reaction;
  final double shiftPx;
  final bool reduced;
  final FourpdaThemeExt ext;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduced || reaction == ThemeNeighborReaction.none) return child;

    var dx = 0.0;
    var scale = 1.0;
    var opacity = 1.0;
    if (pressedIndex != null && pressedIndex != index) {
      final delta = index - pressedIndex!;
      final dist = delta.abs();
      final decay = 1.0 / dist;
      switch (reaction) {
        case ThemeNeighborReaction.repel:
          dx = (delta > 0 ? 1 : -1) * shiftPx * decay;
          scale = 1.0 - 0.04 * decay;
        case ThemeNeighborReaction.magnetic:
          dx = (delta > 0 ? -1 : 1) * (shiftPx * 0.65) * decay;
          scale = 1.0 + 0.02 * decay;
        case ThemeNeighborReaction.dim:
          opacity = 0.45;
          scale = 0.97;
        case ThemeNeighborReaction.wave:
          dx = (delta > 0 ? 1 : -1) * (shiftPx * 0.5) * decay;
          scale = 1.0 + 0.04 * decay;
        case ThemeNeighborReaction.none:
          break;
      }
    }

    final dur = ext.scaleDuration(
      const Duration(milliseconds: 220),
      reducedMotion: reduced,
    );
    return AnimatedOpacity(
      opacity: opacity,
      duration: dur,
      child: AnimatedContainer(
        duration: dur,
        curve: ext.resolvedCurve,
        transformAlignment: Alignment.center,
        transform:
            Matrix4.identity()
              ..translateByDouble(dx, 0.0, 0.0, 1.0)
              ..scaleByDouble(scale, scale, 1.0, 1.0),
        child: child,
      ),
    );
  }
}

/// Анимированный переключатель вкладок в `HomeShell`, управляемый
/// `interaction.tabTransition` (`none`, `fade`, `slide`, `scaleFade`).
class ThemedTabSwitcher extends StatelessWidget {
  const ThemedTabSwitcher({
    super.key,
    required this.activeKey,
    required this.child,
  });

  final Object activeKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final mode = ext.interaction.tabTransition;
    if (reduced || mode == ThemeTabTransition.none) return child;

    final dur = ext.scaleDuration(
      const Duration(milliseconds: 220),
      reducedMotion: reduced,
    );
    return AnimatedSwitcher(
      duration: dur,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (w, anim) {
        return switch (mode) {
          ThemeTabTransition.fade => FadeTransition(opacity: anim, child: w),
          ThemeTabTransition.scaleFade => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(anim),
              child: w,
            ),
          ),
          ThemeTabTransition.slide => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.05, 0),
                end: Offset.zero,
              ).animate(anim),
              child: w,
            ),
          ),
          ThemeTabTransition.none => w,
        };
      },
      child: KeyedSubtree(key: ValueKey(activeKey), child: child),
    );
  }
}

class GlassNavDestination {
  const GlassNavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
    this.accentColor,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;
  final Color? accentColor;
}

/// Полностью кастомизируемый док (поддерживает 5 стилей индикатора: `pill`,
/// `line`, `dot`, `glow`, `none`, 4 режима морфинга `slide`/`stretch`/`fade`/`pop`,
/// взаимодействие между соседними кнопками `repel`/`magnetic`/`dim`/`wave`,
/// высоту, радиусы, цвета, Liquid Glass, Neo-Brutalism, Neomorphic и reduced motion).
class LiquidGlassNavBar extends StatefulWidget {
  const LiquidGlassNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.showLabels = true,
    this.floating = true,
    this.atTop = false,
    this.pillShape = false,
  });

  final List<GlassNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool showLabels;
  final bool floating;
  final bool atTop;
  final bool pillShape;

  static const double barHeight = 62.0;

  @override
  State<LiquidGlassNavBar> createState() => _LiquidGlassNavBarState();
}

class _LiquidGlassNavBarState extends State<LiquidGlassNavBar>
    with SingleTickerProviderStateMixin {
  int? _pressedIdx;
  late final LiquidThumbEngine _thumb;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  double _dragStartX = 0.0;
  double _dragStartCenter = 0.5;

  @override
  void initState() {
    super.initState();
    final count = math.max(1, widget.destinations.length);
    _thumb = LiquidThumbEngine(
      count: count,
      selected: widget.selectedIndex.clamp(0, count - 1),
    );
    _ticker = createTicker(_onTick);
  }

  void _wakeTicker() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt =
        _lastTick == Duration.zero
            ? 1.0 / 120.0
            : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(
              0.0,
              0.05,
            );
    _lastTick = elapsed;
    final active = _thumb.step(dt);
    if (!active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didUpdateWidget(LiquidGlassNavBar old) {
    super.didUpdateWidget(old);
    final count = math.max(1, widget.destinations.length);
    if (old.destinations.length != widget.destinations.length) {
      _thumb.configure(count: count);
    }
    if (old.selectedIndex != widget.selectedIndex && !_thumb.isDragging) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      _thumb.select(widget.selectedIndex.clamp(0, count - 1), snap: reduced);
      if (!reduced) _wakeTicker();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _thumb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final dark = t.brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final count = widget.destinations.length;
    if (count == 0) return const SizedBox.shrink();

    final idx = widget.selectedIndex.clamp(0, count - 1);
    final inter = ext.interaction.clamped();
    _thumb.configure(
      count: count,
      stiffnessScale: (inter.springStiffness / 420.0).clamp(0.45, 2.2),
      dampingScale: (inter.springDamping / 22.0).clamp(0.5, 2.0),
    );

    final height = ext.resolvedDockHeight;
    final capsuleRadius = BorderRadius.circular(
      ext.geometry.dockRadius ??
          ((widget.floating || widget.pillShape)
              ? (ext.isGlass ? 999 : (ext.resolvedCardRadius + 10).clamp(0, 36))
              : 0),
    );
    final pillRadius = BorderRadius.circular(
      ext.geometry.dockRadius?.clamp(0, 999) ?? 999,
    );
    final spec = ext.specularIntensity.clamp(0.0, 1.0);
    final activeAccent =
        widget.destinations[idx].accentColor ??
        (ext.palette.dockActiveColor != null
            ? Color(ext.palette.dockActiveColor!)
            : cs.primary);
    final indicatorBase =
        ext.palette.dockIndicatorColor != null
            ? Color(ext.palette.dockIndicatorColor!)
            : activeAccent;
    final indStyle = ext.chrome.dockIndicator;
    final morph = inter.dockMorph;

    // В режиме Liquid Glass со стандартным пилюльным индикатором используем
    // настоящий iOS 27 `GlassTabBar.bottom` из `liquid_glass_widgets` с
    // увеличивающей хрустальной линзой и плавным скраббингом пальцем.
    if (ext.isGlass &&
        indStyle == ThemeDockIndicator.pill &&
        !widget.atTop &&
        count >= 2) {
      final inactiveCol =
          ext.palette.dockInactiveColor != null
              ? Color(ext.palette.dockInactiveColor!)
              : cs.onSurfaceVariant;
      final dockSettings = LiquidLens.buildSettings(
        sigma: (ext.blurSigma + 2).clamp(10, 30),
        intensity: spec,
        lens: ext.lens,
        tintColor:
            ext.dockTintColor.a > 0 ? ext.dockTintColor : Colors.transparent,
        tintStrength:
            ext.dockTintColor.a > 0
                ? (ext.surfaceOpacity * 0.45).clamp(0.0, 0.45)
                : 0.0,
        adaptiveTint: true,
      );
      final mH = widget.floating ? (ext.geometry.dockMarginH ?? 14.0) : 0.0;
      final mB =
          widget.floating ? (ext.geometry.dockMarginBottom ?? 10.0) : 0.0;
      final maxW = ext.geometry.dockMaxWidth ?? 540.0;

      Widget iconOf(IconData data, int badge) {
        final ic = Icon(data);
        if (badge <= 0) return ic;
        return Badge(label: Text(badge > 99 ? '99+' : '$badge'), child: ic);
      }

      final bar = GlassTabBar.bottom(
        selectedIndex: idx,
        onTabSelected: (i) {
          triggerThemeHaptic(inter.haptics);
          widget.onSelected(i);
        },
        tabs: [
          for (final d in widget.destinations)
            GlassTab(
              icon: iconOf(d.icon, d.badgeCount),
              activeIcon: iconOf(d.selectedIcon, d.badgeCount),
              label: widget.showLabels ? ext.formatLabel(d.label) : null,
              semanticLabel: d.label,
              glowColor: d.accentColor ?? indicatorBase,
            ),
        ],
        barHeight: height.clamp(48.0, 84.0),
        barBorderRadius: (ext.geometry.dockRadius ?? 32.0).clamp(12.0, 48.0),
        horizontalPadding: mH,
        verticalPadding: mB,
        settings: dockSettings,
        indicatorColor:
            ext.palette.dockIndicatorColor != null ? indicatorBase : null,
        selectedIconColor: activeAccent,
        unselectedIconColor: inactiveCol,
        selectedLabelColor: activeAccent,
        unselectedLabelColor: inactiveCol,
        iconSize: ext.chrome.iconSize ?? 22.0,
        pressScale: 1.04,
      );
      if (!widget.floating) return bar;
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: bar,
        ),
      );
    }

    final innerContent = SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotW = constraints.maxWidth / count;
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (d) {
                if (reduced) return;
                _dragStartX = d.localPosition.dx;
                _dragStartCenter = 0.5 * (_thumb.left + _thumb.right);
                _thumb.drag(_dragStartCenter);
                _wakeTicker();
                triggerThemeHaptic(inter.haptics);
              },
              onHorizontalDragUpdate: (d) {
                if (reduced || slotW <= 1) return;
                final nextCenter =
                    _dragStartCenter +
                    (d.localPosition.dx - _dragStartX) / slotW;
                _thumb.drag(nextCenter);
                _wakeTicker();
              },
              onHorizontalDragEnd: (_) {
                if (reduced) return;
                final picked = _thumb.release();
                _wakeTicker();
                if (picked != idx) {
                  triggerThemeHaptic(inter.haptics);
                  widget.onSelected(picked);
                }
              },
              onHorizontalDragCancel: () {
                if (reduced) return;
                final picked = _thumb.release();
                _wakeTicker();
                if (picked != idx) widget.onSelected(picked);
              },
              child: CustomPaint(
                painter:
                    indStyle == ThemeDockIndicator.none
                        ? null
                        : _LiquidThumbPainter(
                          thumb: _thumb,
                          count: count,
                          indicatorStyle: indStyle,
                          morph: morph,
                          accent: indicatorBase,
                          specular: spec,
                          dark: dark,
                          pillRadius: pillRadius.topLeft.x,
                        ),
                child: Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _NeighborReactiveSlot(
                          index: i,
                          pressedIndex: _pressedIdx,
                          reaction: inter.neighborReaction,
                          shiftPx: inter.neighborShiftPx,
                          reduced: reduced,
                          ext: ext,
                          child: _LiquidNavTab(
                            dest: widget.destinations[i],
                            selected: i == idx,
                            showLabel: widget.showLabels || i == idx,
                            pillRadius: pillRadius,
                            onPressStateChanged: (down) {
                              setState(() {
                                _pressedIdx =
                                    down
                                        ? i
                                        : (_pressedIdx == i
                                            ? null
                                            : _pressedIdx);
                              });
                              if (!reduced) {
                                _thumb.setPressed(down);
                                _wakeTicker();
                              }
                            },
                            onTap: () {
                              if (!reduced) {
                                _thumb.select(i);
                                _wakeTicker();
                              }
                              widget.onSelected(i);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    final surface =
        ext.hasCustomSurface
            ? LiquidGlassSurface(
              borderRadius: capsuleRadius,
              tintColor:
                  ext.dockTintColor.a > 0
                      ? ext.dockTintColor
                      : cs.surfaceContainer,
              opacity: (ext.surfaceOpacity + 0.12).clamp(0.24, 0.88),
              blurSigma: (ext.blurSigma + 2).clamp(12, 30),
              elevated: widget.floating,
              child: innerContent,
            )
            : DecoratedBox(
              decoration: BoxDecoration(
                color:
                    ext.dockTintColor.a > 0
                        ? ext.dockTintColor
                        : cs.surfaceContainer,
                borderRadius: capsuleRadius,
                border:
                    ext.borderWidth > 0.05
                        ? Border.all(
                          color: ext.borderColor,
                          width: ext.borderWidth,
                        )
                        : Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.4),
                        ),
                boxShadow:
                    widget.floating
                        ? [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: dark ? 0.35 : 0.10,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                            spreadRadius: -4,
                          ),
                        ]
                        : null,
              ),
              child: ClipRRect(
                borderRadius: capsuleRadius,
                child: innerContent,
              ),
            );

    if (!widget.floating) return surface;

    final mH = ext.geometry.dockMarginH ?? 14.0;
    final mB = ext.geometry.dockMarginBottom ?? 10.0;
    final maxW = ext.geometry.dockMaxWidth ?? 540.0;

    return SafeArea(
      top: widget.atTop,
      bottom: !widget.atTop,
      child: Padding(
        padding:
            widget.atTop
                ? EdgeInsets.fromLTRB(mH, 8, mH, 6)
                : EdgeInsets.fromLTRB(mH, 0, mH, mB),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: surface,
          ),
        ),
      ),
    );
  }
}

/// Рисует «жидкую каплю» индикатора дока (порт `drawLiquidThumb` из
/// `IconRecolorLiquid/GlassUi.kt`), читая состояние [LiquidThumbEngine]
/// напрямую в `paint` без пересборки виджетов на каждом кадре.
class _LiquidThumbPainter extends CustomPainter {
  _LiquidThumbPainter({
    required this.thumb,
    required this.count,
    required this.indicatorStyle,
    required this.morph,
    required this.accent,
    required this.specular,
    required this.dark,
    required this.pillRadius,
  }) : super(repaint: thumb);

  final LiquidThumbEngine thumb;
  final int count;
  final ThemeDockIndicator indicatorStyle;
  final ThemeDockMorph morph;
  final Color accent;
  final double specular;
  final bool dark;
  final double pillRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (count <= 0 || size.width <= 1 || size.height <= 1) return;
    final slotW = size.width / count;

    double left = thumb.left * slotW;
    double right = thumb.right * slotW;
    final glow = thumb.glow.clamp(0.0, 1.0);
    double scaleY = thumb.scaleY;

    // Для режимов `slide` и `fade` оставляем аккуратную фиксированную ширину,
    // а для `stretch` (по умолчанию) и `pop` используем полное растяжение двух пружин.
    if (morph == ThemeDockMorph.slide || morph == ThemeDockMorph.fade) {
      final mid = 0.5 * (left + right);
      left = mid - slotW * 0.5;
      right = mid + slotW * 0.5;
      scaleY = 1.0;
    } else if (morph == ThemeDockMorph.pop) {
      scaleY = (scaleY + 0.08 * glow).clamp(0.86, 1.14);
    }

    final w = right - left;
    if (w <= 1.0) return;

    if (indicatorStyle == ThemeDockIndicator.line) {
      final barW = w * 0.56;
      final barLeft = left + (w - barW) * 0.5;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(barLeft, size.height - 4.2, barW, 3.2),
        const Radius.circular(999),
      );
      canvas.drawRRect(rrect, Paint()..color = accent);
      return;
    }

    if (indicatorStyle == ThemeDockIndicator.dot) {
      final cx = 0.5 * (left + right);
      final cy = size.height - 5.5;
      final r = 3.0 + 1.2 * glow;
      canvas.drawCircle(
        Offset(cx, cy),
        r + 2.5,
        Paint()
          ..color = accent.withValues(alpha: 0.35 + 0.25 * glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(Offset(cx, cy), r, Paint()..color = accent);
      return;
    }

    final h = (size.height * scaleY).clamp(8.0, size.height);
    final top = (size.height - h) * 0.5;
    final rect = Rect.fromLTWH(left, top, w, h);
    final rad = Radius.circular(math.min(pillRadius, h * 0.5));
    final rrect = RRect.fromRectAndRadius(rect, rad);

    if (indicatorStyle == ThemeDockIndicator.glow) {
      final paint =
          Paint()
            ..shader = RadialGradient(
              colors: [
                accent.withValues(alpha: (dark ? 0.36 : 0.26) + 0.16 * glow),
                accent.withValues(alpha: 0),
              ],
            ).createShader(rect);
      canvas.drawRRect(rrect, paint);
      return;
    }

    // ThemeDockIndicator.pill — стеклянная капля из IconRecolorLiquid
    if (!dark) {
      canvas.drawRRect(
        rrect.shift(const Offset(0, 1.5)),
        Paint()..color = Colors.black.withValues(alpha: 0.06 + 0.04 * glow),
      );
    }

    final fillAlpha =
        dark
            ? (0.14 + 0.18 * glow + 0.06 * specular).clamp(0.0, 0.42)
            : (0.48 + 0.24 * glow + 0.12 * specular).clamp(0.0, 0.88);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: fillAlpha),
            accent.withValues(alpha: (dark ? 0.20 : 0.14) + 0.10 * glow),
          ],
        ).createShader(rect),
    );

    // Верхний глянцевый блик капли (как в `drawLiquidThumb`)
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: (0.10 + 0.16 * glow + 0.08 * specular).clamp(0.0, 0.42),
            ),
            Colors.transparent,
          ],
          stops: const [0.0, 0.65],
        ).createShader(rect),
    );

    // Стеклянная фаска с диагональным бликом и противоположной каустикой
    canvas.drawRRect(
      rrect.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(
              alpha:
                  (dark ? 0.56 : 0.82) *
                  (0.6 + 0.4 * specular + 0.25 * glow).clamp(0.0, 1.0),
            ),
            Colors.white.withValues(alpha: 0.04),
            Colors.white.withValues(
              alpha:
                  (dark ? 0.34 : 0.52) *
                  (0.5 + 0.5 * specular + 0.2 * glow).clamp(0.0, 1.0),
            ),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_LiquidThumbPainter old) =>
      old.count != count ||
      old.indicatorStyle != indicatorStyle ||
      old.morph != morph ||
      old.accent != accent ||
      old.specular != specular ||
      old.dark != dark ||
      old.pillRadius != pillRadius;
}

class _LiquidNavTab extends StatelessWidget {
  const _LiquidNavTab({
    required this.dest,
    required this.selected,
    required this.showLabel,
    required this.pillRadius,
    required this.onTap,
    this.onPressStateChanged,
  });

  final GlassNavDestination dest;
  final bool selected;
  final bool showLabel;
  final BorderRadius pillRadius;
  final VoidCallback onTap;
  final ValueChanged<bool>? onPressStateChanged;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final activeCol =
        dest.accentColor ??
        (ext.palette.dockActiveColor != null
            ? Color(ext.palette.dockActiveColor!)
            : cs.primary);
    final inactiveCol =
        dest.accentColor?.withValues(alpha: 0.72) ??
        (ext.palette.dockInactiveColor != null
            ? Color(ext.palette.dockInactiveColor!)
            : cs.onSurfaceVariant);
    final fg = selected ? activeCol : inactiveCol;
    final baseIcon = ext.chrome.iconSize ?? 22.0;

    Widget iconWidget = Icon(
      selected ? dest.selectedIcon : dest.icon,
      size: selected ? (baseIcon + 1) : (baseIcon - 1),
      color: fg,
    );
    if (dest.badgeCount > 0) {
      iconWidget = Badge(
        label: Text(dest.badgeCount > 99 ? '99+' : '${dest.badgeCount}'),
        child: iconWidget,
      );
    }

    return TactileGlassPress(
      borderRadius: pillRadius,
      semanticLabel: dest.label,
      selected: selected,
      tooltip: dest.label,
      onPressStateChanged: onPressStateChanged,
      onTap: onTap,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.06 : 1.0,
                duration: ext.scaleDuration(
                  const Duration(milliseconds: 220),
                  reducedMotion: reduced,
                ),
                curve: ext.resolvedCurve,
                child: iconWidget,
              ),
              if (showLabel) ...[
                const SizedBox(height: 2),
                Text(
                  ext.formatLabel(dest.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                    height: 1.1,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class GlassDockFrame extends StatelessWidget {
  const GlassDockFrame({super.key, required this.child, this.vertical = false});

  final Widget child;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.hasCustomSurface && !ext.floatingDock) return child;

    final radius = BorderRadius.circular(
      ext.geometry.dockRadius ??
          (ext.floatingDock ? (ext.resolvedCardRadius + 6).clamp(0, 32) : 0),
    );

    Widget inner =
        ext.hasCustomSurface
            ? LiquidGlassSurface(
              borderRadius: radius,
              tintColor:
                  ext.dockTintColor.a > 0
                      ? ext.dockTintColor
                      : Theme.of(context).colorScheme.surfaceContainer,
              opacity: (ext.surfaceOpacity + 0.10).clamp(0.22, 0.88),
              elevated: ext.floatingDock,
              child: child,
            )
            : ClipRRect(
              borderRadius: radius,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border:
                      ext.borderWidth > 0.05
                          ? Border.all(
                            color: ext.borderColor,
                            width: ext.borderWidth,
                          )
                          : null,
                ),
                child: child,
              ),
            );

    if (ext.floatingDock) {
      return SafeArea(
        top: false,
        child: Padding(
          padding:
              vertical
                  ? const EdgeInsets.symmetric(vertical: 10, horizontal: 8)
                  : const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: inner,
        ),
      );
    }
    return inner;
  }
}

// =========================================================================
// Адаптивные виджеты Liquid Glass: когда активна стеклянная тема (`ext.isGlass`),
// все экраны, карточки, переключатели, ползунки, сегменты и кнопки становятся
// настоящим стеклом из `liquid_glass_widgets`; в обычной теме — чистый Material 3.
// =========================================================================

/// Адаптивный AppBar: в Liquid Glass прозрачен и рисует стеклянную подложку
/// [GlassAppBarBackdrop] поверх прокручиваемого контента.
class ThemedAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ThemedAppBar({
    super.key,
    this.title,
    this.actions,
    this.leading,
    this.bottom,
    this.centerTitle,
    this.automaticallyImplyLeading = true,
  });

  final Widget? title;
  final List<Widget>? actions;
  final Widget? leading;
  final PreferredSizeWidget? bottom;
  final bool? centerTitle;
  final bool automaticallyImplyLeading;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    return AppBar(
      title: title,
      actions: actions,
      leading: leading,
      bottom: bottom,
      centerTitle: centerTitle,
      automaticallyImplyLeading: automaticallyImplyLeading,
      backgroundColor: ext.isGlass ? Colors.transparent : null,
      surfaceTintColor: ext.isGlass ? Colors.transparent : null,
      flexibleSpace: ext.isGlass ? const GlassAppBarBackdrop() : null,
    );
  }
}

/// Адаптивная карточка:
/// - в обычной теме — стандартная `Card`;
/// - в Liquid Glass:
///   - `containsControls == false` (посты, инфо, объявления, QMS) — настоящий
///     преломляющий `LiquidGlassSurface` (`GlassContainer`);
///   - `containsControls == true` (карточка с `GlassSwitch`/`GlassSlider`/
///     `GlassSegmentedControl` внутри) — лёгкая стеклянная подложка без
///     `avoidsRefraction` и без обрезания желе-анимаций внутренних контролов.
class ThemedCard extends StatelessWidget {
  const ThemedCard({
    super.key,
    required this.child,
    this.margin,
    this.padding,
    this.containsControls = false,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final bool containsControls;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final content =
        padding != null ? Padding(padding: padding!, child: child) : child;

    if (!ext.hasCustomSurface) {
      return Card(margin: margin, clipBehavior: Clip.antiAlias, child: content);
    }
    if (ext.isGlass && containsControls) {
      final radius = BorderRadius.circular(ext.resolvedCardRadius);
      final baseTint =
          ext.glassTintColor.a > 0
              ? ext.glassTintColor
              : t.colorScheme.surfaceContainerLow;
      final alpha = (ext.surfaceOpacity * 0.65).clamp(0.14, 0.55);
      Widget box = Container(
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: radius,
          color: baseTint.withValues(alpha: alpha),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.16 : 0.45),
            width: math.max(ext.borderWidth * 0.8, 0.85),
          ),
        ),
        child: Material(type: MaterialType.transparency, child: content),
      );
      return box;
    }
    return LiquidGlassSurface(
      margin: margin,
      padding: padding,
      elevated: elevated,
      child: child,
    );
  }
}

/// Одиночный адаптивный переключатель: в Liquid Glass — `GlassSwitch`,
/// в обычной теме — `Switch`.
class ThemedSwitch extends StatelessWidget {
  const ThemedSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass) {
      return Switch(value: value, onChanged: onChanged);
    }
    final cs = Theme.of(context).colorScheme;
    final settings = LiquidLens.buildSettings(
      sigma: ext.blurSigma,
      intensity: ext.specularIntensity,
      lens: ext.lens,
      tintColor: Colors.transparent,
      tintStrength: 0.0,
      adaptiveTint: true,
    );
    return GlassSwitch(
      useOwnLayer: true,
      value: value,
      onChanged: onChanged ?? (_) {},
      activeColor: cs.primary,
      settings: settings,
    );
  }
}

/// Адаптивный переключатель: в Liquid Glass использует настоящий `GlassSwitch`
/// с пружинным «прыжком» и бликом, в обычной теме — `SwitchListTile`.
class ThemedSwitchTile extends StatelessWidget {
  const ThemedSwitchTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
    this.dense = false,
    this.contentPadding,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final bool dense;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass) {
      return SwitchListTile(
        value: value,
        onChanged: onChanged,
        title: title,
        subtitle: subtitle,
        secondary: secondary,
        dense: dense,
        contentPadding: contentPadding,
      );
    }
    final cs = Theme.of(context).colorScheme;
    final settings = LiquidLens.buildSettings(
      sigma: ext.blurSigma,
      intensity: ext.specularIntensity,
      lens: ext.lens,
      tintColor: Colors.transparent,
      tintStrength: 0.0,
      adaptiveTint: true,
    );
    return ListTile(
      dense: dense,
      contentPadding: contentPadding,
      leading: secondary,
      title: title,
      subtitle: subtitle,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: GlassSwitch(
        useOwnLayer: true,
        value: value,
        onChanged: onChanged ?? (_) {},
        activeColor: cs.primary,
        settings: settings,
      ),
    );
  }
}

/// Адаптивный ползунок: в Liquid Glass использует `GlassSlider` со стеклянным
/// треком и увеличивающейся каплей-бегунком, в обычной теме — `Slider`.
class ThemedSlider extends StatelessWidget {
  const ThemedSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass) {
      return Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        onChanged: onChanged,
      );
    }
    final cs = Theme.of(context).colorScheme;
    final settings = LiquidLens.buildSettings(
      sigma: ext.blurSigma,
      intensity: ext.specularIntensity,
      lens: ext.lens,
      tintColor: Colors.transparent,
      tintStrength: 0.0,
      adaptiveTint: true,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: GlassSlider(
        useOwnLayer: true,
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        activeColor: cs.primary,
        onChanged: onChanged,
        settings: settings,
      ),
    );
  }
}

/// Элемент для [ThemedSegmented].
class ThemedSegmentItem<T> {
  const ThemedSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });
  final T value;
  final String label;
  final IconData? icon;
}

/// Адаптивный сегментный переключатель: в Liquid Glass — настоящий
/// `GlassSegmentedControl` с перетаскиваемой хрустальной линзой, в обычной
/// теме — `SegmentedButton`.
class ThemedSegmented<T> extends StatelessWidget {
  const ThemedSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<ThemedSegmentItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass || items.length < 2) {
      return SegmentedButton<T>(
        segments: [
          for (final it in items)
            ButtonSegment<T>(
              value: it.value,
              icon: it.icon != null ? Icon(it.icon, size: 16) : null,
              label: Text(it.label),
            ),
        ],
        selected: {selected},
        onSelectionChanged: (s) => onChanged(s.first),
      );
    }
    final idx = items
        .indexWhere((it) => it.value == selected)
        .clamp(0, items.length - 1);
    final settings = LiquidLens.buildSettings(
      sigma: ext.blurSigma,
      intensity: ext.specularIntensity,
      lens: ext.lens,
      tintColor: Colors.transparent,
      tintStrength: 0.0,
      adaptiveTint: true,
    );
    return GlassSegmentedControl(
      useOwnLayer: true,
      selectedIndex: idx,
      onSegmentSelected: (i) => onChanged(items[i].value),
      settings: settings,
      segments: [
        for (final it in items)
          GlassSegment(
            icon: it.icon != null ? Icon(it.icon, size: 16) : null,
            label: ext.formatLabel(it.label),
          ),
      ],
    );
  }
}

/// Адаптивная стеклянная кнопка: в Liquid Glass рисует `GlassButton.custom`,
/// в обычной теме — `FilledButton` / `OutlinedButton`.
class ThemedButton extends StatelessWidget {
  const ThemedButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.prominent = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final cs = Theme.of(context).colorScheme;
    if (!ext.isGlass) {
      if (prominent) {
        return icon != null
            ? FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: 18),
              label: Text(label),
            )
            : FilledButton(onPressed: onPressed, child: Text(label));
      }
      return icon != null
          ? OutlinedButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
          )
          : OutlinedButton(onPressed: onPressed, child: Text(label));
    }
    final settings = LiquidLens.buildSettings(
      sigma: ext.blurSigma,
      intensity: ext.specularIntensity,
      lens: ext.lens,
      tintColor: prominent ? cs.primary : Colors.transparent,
      tintStrength: prominent ? 0.30 : 0.0,
      adaptiveTint: true,
    );
    final fg = prominent ? cs.onPrimary : cs.onSurface;
    return GlassButton.custom(
      useOwnLayer: true,
      enabled: onPressed != null,
      onTap: onPressed ?? () {},
      height: 44,
      shape: LiquidRoundedSuperellipse(
        borderRadius: ext.resolvedButtonRadius.clamp(6.0, 28.0),
      ),
      style: prominent ? GlassButtonStyle.prominent : GlassButtonStyle.filled,
      tintColor: prominent ? cs.primary : null,
      settings: settings,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                ext.formatLabel(label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
