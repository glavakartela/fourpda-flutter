import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Система пользовательских тем оформления для клиента 4PDA (пиксельный уровень):
/// - JSON (`theme.json`) и Flutter / Dart (`theme.dart`) манифесты;
/// - 37+ семантических цветовых токенов (`ThemePalette`) на светлую и тёмную
///   тему (включая цитаты, код, спойлеры, кнопки, инпуты, чипы, бейджи, тени);
/// - геометрия каждого элемента (`ThemeGeometry`: радиусы карточек/кнопок/
///   инпутов/чипов/диалогов/шторок/дока/AppBar/аватаров/цитат/кода/спойлеров,
///   отступы, высоты, толщины рамок);
/// - типографика (`ThemeTypography`: основной и моноширинный шрифты, веса,
///   межбуквенные интервалы, межстрочный интервал, размеры текста и CAPS-метки);
/// - хром, тени, узоры и анимации (`ThemeChrome`: эффекты Liquid Glass /
///   Neo-Brutalism / Neomorphic / AMOLED / Retro, паттерны холста, тени,
///   стиль индикатора дока, плавающий AppBar, переходы экранов и кривые);
/// - стандартная тема по умолчанию — Material You (`default_indigo`);
/// - чистый Dart-распаковщик `.zip` (Store/Deflate + Central Directory) и
///   резолвер ссылок на GitHub-репозитории, `.zip`, `theme.dart` и `theme.json`.

enum ThemeEffect {
  none,
  liquidGlass,
  amoled,
  minimal,
  brutalist,
  neomorphic,
  retro,
}

enum ThemePatternType { none, dots, grid, diagonal, crosshatch, scanlines }

enum ThemeGradientType { linear, radial, sweep }

enum ThemeDockIndicator { pill, line, dot, glow, none }

enum ThemePageTransition { system, fade, slide, zoom, none }

enum ThemeMotionCurve { standard, spring, snappy, linear }

enum ThemeButtonFeedback { scale, bounce, glow, lift, wiggle, ripple, none }

enum ThemeNeighborReaction { none, repel, magnetic, dim, wave }

enum ThemeDockMorph { slide, stretch, fade, pop }

enum ThemeListEntrance { none, fade, slideUp, scale, staggerWave }

enum ThemeTabTransition { none, fade, slide, scaleFade }

enum ThemeHapticStyle { none, light, medium, heavy, selection }

/// Полная цветовая палитра (все значения опциональны; ARGB int или `#RRGGBB`/`#AARRGGBB`).
class ThemePalette {
  const ThemePalette({
    this.seedColor,
    this.background,
    this.surface,
    this.surfaceVariant,
    this.cardColor,
    this.appBarColor,
    this.appBarTextColor,
    this.dockColor,
    this.dockActiveColor,
    this.dockInactiveColor,
    this.dockIndicatorColor,
    this.accentColor,
    this.tertiaryColor,
    this.borderColor,
    this.dividerColor,
    this.textColor,
    this.secondaryTextColor,
    this.hintColor,
    this.linkColor,
    this.errorColor,
    this.successColor,
    this.warningColor,
    this.shadowColor,
    this.buttonBackground,
    this.buttonTextColor,
    this.inputBackground,
    this.inputBorderColor,
    this.inputFocusedBorderColor,
    this.chipBackground,
    this.chipTextColor,
    this.chipBorderColor,
    this.dialogBackground,
    this.sheetBackground,
    this.snackBarBackground,
    this.snackBarTextColor,
    this.quoteBackground,
    this.quoteBorderColor,
    this.quoteTextColor,
    this.codeBackground,
    this.codeBorderColor,
    this.codeTextColor,
    this.spoilerBackground,
    this.spoilerBorderColor,
    this.spoilerHeaderColor,
    this.badgeBackground,
    this.badgeTextColor,
    this.patternColor,
    this.patternOpacity = 0.08,
    this.gradientColors = const [],
    this.gradientAngle = 135.0,
    this.gradientType = ThemeGradientType.linear,
  });

  final int? seedColor;
  final int? background;
  final int? surface;
  final int? surfaceVariant;
  final int? cardColor;
  final int? appBarColor;
  final int? appBarTextColor;
  final int? dockColor;
  final int? dockActiveColor;
  final int? dockInactiveColor;
  final int? dockIndicatorColor;
  final int? accentColor;
  final int? tertiaryColor;
  final int? borderColor;
  final int? dividerColor;
  final int? textColor;
  final int? secondaryTextColor;
  final int? hintColor;
  final int? linkColor;
  final int? errorColor;
  final int? successColor;
  final int? warningColor;
  final int? shadowColor;
  final int? buttonBackground;
  final int? buttonTextColor;
  final int? inputBackground;
  final int? inputBorderColor;
  final int? inputFocusedBorderColor;
  final int? chipBackground;
  final int? chipTextColor;
  final int? chipBorderColor;
  final int? dialogBackground;
  final int? sheetBackground;
  final int? snackBarBackground;
  final int? snackBarTextColor;
  final int? quoteBackground;
  final int? quoteBorderColor;
  final int? quoteTextColor;
  final int? codeBackground;
  final int? codeBorderColor;
  final int? codeTextColor;
  final int? spoilerBackground;
  final int? spoilerBorderColor;
  final int? spoilerHeaderColor;
  final int? badgeBackground;
  final int? badgeTextColor;
  final int? patternColor;
  final double patternOpacity;
  final List<int> gradientColors;
  final double gradientAngle;
  final ThemeGradientType gradientType;

  ThemePalette copyWith({
    int? seedColor,
    int? background,
    int? surface,
    int? surfaceVariant,
    int? cardColor,
    int? appBarColor,
    int? appBarTextColor,
    int? dockColor,
    int? dockActiveColor,
    int? dockInactiveColor,
    int? dockIndicatorColor,
    int? accentColor,
    int? tertiaryColor,
    int? borderColor,
    int? dividerColor,
    int? textColor,
    int? secondaryTextColor,
    int? hintColor,
    int? linkColor,
    int? errorColor,
    int? successColor,
    int? warningColor,
    int? shadowColor,
    int? buttonBackground,
    int? buttonTextColor,
    int? inputBackground,
    int? inputBorderColor,
    int? inputFocusedBorderColor,
    int? chipBackground,
    int? chipTextColor,
    int? chipBorderColor,
    int? dialogBackground,
    int? sheetBackground,
    int? snackBarBackground,
    int? snackBarTextColor,
    int? quoteBackground,
    int? quoteBorderColor,
    int? quoteTextColor,
    int? codeBackground,
    int? codeBorderColor,
    int? codeTextColor,
    int? spoilerBackground,
    int? spoilerBorderColor,
    int? spoilerHeaderColor,
    int? badgeBackground,
    int? badgeTextColor,
    int? patternColor,
    double? patternOpacity,
    List<int>? gradientColors,
    double? gradientAngle,
    ThemeGradientType? gradientType,
  }) => ThemePalette(
    seedColor: seedColor ?? this.seedColor,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceVariant: surfaceVariant ?? this.surfaceVariant,
    cardColor: cardColor ?? this.cardColor,
    appBarColor: appBarColor ?? this.appBarColor,
    appBarTextColor: appBarTextColor ?? this.appBarTextColor,
    dockColor: dockColor ?? this.dockColor,
    dockActiveColor: dockActiveColor ?? this.dockActiveColor,
    dockInactiveColor: dockInactiveColor ?? this.dockInactiveColor,
    dockIndicatorColor: dockIndicatorColor ?? this.dockIndicatorColor,
    accentColor: accentColor ?? this.accentColor,
    tertiaryColor: tertiaryColor ?? this.tertiaryColor,
    borderColor: borderColor ?? this.borderColor,
    dividerColor: dividerColor ?? this.dividerColor,
    textColor: textColor ?? this.textColor,
    secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
    hintColor: hintColor ?? this.hintColor,
    linkColor: linkColor ?? this.linkColor,
    errorColor: errorColor ?? this.errorColor,
    successColor: successColor ?? this.successColor,
    warningColor: warningColor ?? this.warningColor,
    shadowColor: shadowColor ?? this.shadowColor,
    buttonBackground: buttonBackground ?? this.buttonBackground,
    buttonTextColor: buttonTextColor ?? this.buttonTextColor,
    inputBackground: inputBackground ?? this.inputBackground,
    inputBorderColor: inputBorderColor ?? this.inputBorderColor,
    inputFocusedBorderColor:
        inputFocusedBorderColor ?? this.inputFocusedBorderColor,
    chipBackground: chipBackground ?? this.chipBackground,
    chipTextColor: chipTextColor ?? this.chipTextColor,
    chipBorderColor: chipBorderColor ?? this.chipBorderColor,
    dialogBackground: dialogBackground ?? this.dialogBackground,
    sheetBackground: sheetBackground ?? this.sheetBackground,
    snackBarBackground: snackBarBackground ?? this.snackBarBackground,
    snackBarTextColor: snackBarTextColor ?? this.snackBarTextColor,
    quoteBackground: quoteBackground ?? this.quoteBackground,
    quoteBorderColor: quoteBorderColor ?? this.quoteBorderColor,
    quoteTextColor: quoteTextColor ?? this.quoteTextColor,
    codeBackground: codeBackground ?? this.codeBackground,
    codeBorderColor: codeBorderColor ?? this.codeBorderColor,
    codeTextColor: codeTextColor ?? this.codeTextColor,
    spoilerBackground: spoilerBackground ?? this.spoilerBackground,
    spoilerBorderColor: spoilerBorderColor ?? this.spoilerBorderColor,
    spoilerHeaderColor: spoilerHeaderColor ?? this.spoilerHeaderColor,
    badgeBackground: badgeBackground ?? this.badgeBackground,
    badgeTextColor: badgeTextColor ?? this.badgeTextColor,
    patternColor: patternColor ?? this.patternColor,
    patternOpacity: patternOpacity ?? this.patternOpacity,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
    gradientType: gradientType ?? this.gradientType,
  );

  Map<String, Object> toJson() => {
    if (seedColor != null) 'seedColor': _argbToHex(seedColor!),
    if (background != null) 'background': _argbToHex(background!),
    if (surface != null) 'surface': _argbToHex(surface!),
    if (surfaceVariant != null) 'surfaceVariant': _argbToHex(surfaceVariant!),
    if (cardColor != null) 'cardColor': _argbToHex(cardColor!),
    if (appBarColor != null) 'appBarColor': _argbToHex(appBarColor!),
    if (appBarTextColor != null)
      'appBarTextColor': _argbToHex(appBarTextColor!),
    if (dockColor != null) 'dockColor': _argbToHex(dockColor!),
    if (dockActiveColor != null)
      'dockActiveColor': _argbToHex(dockActiveColor!),
    if (dockInactiveColor != null)
      'dockInactiveColor': _argbToHex(dockInactiveColor!),
    if (dockIndicatorColor != null)
      'dockIndicatorColor': _argbToHex(dockIndicatorColor!),
    if (accentColor != null) 'accentColor': _argbToHex(accentColor!),
    if (tertiaryColor != null) 'tertiaryColor': _argbToHex(tertiaryColor!),
    if (borderColor != null) 'borderColor': _argbToHex(borderColor!),
    if (dividerColor != null) 'dividerColor': _argbToHex(dividerColor!),
    if (textColor != null) 'textColor': _argbToHex(textColor!),
    if (secondaryTextColor != null)
      'secondaryTextColor': _argbToHex(secondaryTextColor!),
    if (hintColor != null) 'hintColor': _argbToHex(hintColor!),
    if (linkColor != null) 'linkColor': _argbToHex(linkColor!),
    if (errorColor != null) 'errorColor': _argbToHex(errorColor!),
    if (successColor != null) 'successColor': _argbToHex(successColor!),
    if (warningColor != null) 'warningColor': _argbToHex(warningColor!),
    if (shadowColor != null) 'shadowColor': _argbToHex(shadowColor!),
    if (buttonBackground != null)
      'buttonBackground': _argbToHex(buttonBackground!),
    if (buttonTextColor != null)
      'buttonTextColor': _argbToHex(buttonTextColor!),
    if (inputBackground != null)
      'inputBackground': _argbToHex(inputBackground!),
    if (inputBorderColor != null)
      'inputBorderColor': _argbToHex(inputBorderColor!),
    if (inputFocusedBorderColor != null)
      'inputFocusedBorderColor': _argbToHex(inputFocusedBorderColor!),
    if (chipBackground != null) 'chipBackground': _argbToHex(chipBackground!),
    if (chipTextColor != null) 'chipTextColor': _argbToHex(chipTextColor!),
    if (chipBorderColor != null)
      'chipBorderColor': _argbToHex(chipBorderColor!),
    if (dialogBackground != null)
      'dialogBackground': _argbToHex(dialogBackground!),
    if (sheetBackground != null)
      'sheetBackground': _argbToHex(sheetBackground!),
    if (snackBarBackground != null)
      'snackBarBackground': _argbToHex(snackBarBackground!),
    if (snackBarTextColor != null)
      'snackBarTextColor': _argbToHex(snackBarTextColor!),
    if (quoteBackground != null)
      'quoteBackground': _argbToHex(quoteBackground!),
    if (quoteBorderColor != null)
      'quoteBorderColor': _argbToHex(quoteBorderColor!),
    if (quoteTextColor != null) 'quoteTextColor': _argbToHex(quoteTextColor!),
    if (codeBackground != null) 'codeBackground': _argbToHex(codeBackground!),
    if (codeBorderColor != null)
      'codeBorderColor': _argbToHex(codeBorderColor!),
    if (codeTextColor != null) 'codeTextColor': _argbToHex(codeTextColor!),
    if (spoilerBackground != null)
      'spoilerBackground': _argbToHex(spoilerBackground!),
    if (spoilerBorderColor != null)
      'spoilerBorderColor': _argbToHex(spoilerBorderColor!),
    if (spoilerHeaderColor != null)
      'spoilerHeaderColor': _argbToHex(spoilerHeaderColor!),
    if (badgeBackground != null)
      'badgeBackground': _argbToHex(badgeBackground!),
    if (badgeTextColor != null) 'badgeTextColor': _argbToHex(badgeTextColor!),
    if (patternColor != null) 'patternColor': _argbToHex(patternColor!),
    if (patternOpacity != 0.08) 'patternOpacity': patternOpacity,
    if (gradientColors.isNotEmpty)
      'gradientColors': [for (final c in gradientColors) _argbToHex(c)],
    if (gradientAngle != 135.0) 'gradientAngle': gradientAngle,
    if (gradientType != ThemeGradientType.linear)
      'gradientType': gradientType.name,
  };

  static ThemePalette fromJson(Object? j) {
    if (j is! Map) return const ThemePalette();
    final grads = <int>[];
    final rawGrads = j['gradientColors'] ?? j['gradient'];
    if (rawGrads is List) {
      for (final g in rawGrads) {
        final c = parseThemeColor(g);
        if (c != null) grads.add(c);
      }
    }
    return ThemePalette(
      seedColor: parseThemeColor(j['seedColor'] ?? j['primary']),
      background: parseThemeColor(j['background']),
      surface: parseThemeColor(j['surface']),
      surfaceVariant: parseThemeColor(j['surfaceVariant']),
      cardColor: parseThemeColor(j['cardColor'] ?? j['card']),
      appBarColor: parseThemeColor(j['appBarColor'] ?? j['appBar']),
      appBarTextColor: parseThemeColor(j['appBarTextColor']),
      dockColor: parseThemeColor(j['dockColor'] ?? j['dock']),
      dockActiveColor: parseThemeColor(j['dockActiveColor']),
      dockInactiveColor: parseThemeColor(j['dockInactiveColor']),
      dockIndicatorColor: parseThemeColor(j['dockIndicatorColor']),
      accentColor: parseThemeColor(j['accentColor'] ?? j['accent']),
      tertiaryColor: parseThemeColor(j['tertiaryColor'] ?? j['tertiary']),
      borderColor: parseThemeColor(j['borderColor'] ?? j['border']),
      dividerColor: parseThemeColor(j['dividerColor'] ?? j['divider']),
      textColor: parseThemeColor(j['textColor'] ?? j['text']),
      secondaryTextColor: parseThemeColor(
        j['secondaryTextColor'] ?? j['secondaryText'],
      ),
      hintColor: parseThemeColor(j['hintColor'] ?? j['hint']),
      linkColor: parseThemeColor(j['linkColor'] ?? j['link']),
      errorColor: parseThemeColor(j['errorColor'] ?? j['error']),
      successColor: parseThemeColor(j['successColor'] ?? j['success']),
      warningColor: parseThemeColor(j['warningColor'] ?? j['warning']),
      shadowColor: parseThemeColor(j['shadowColor'] ?? j['shadow']),
      buttonBackground: parseThemeColor(j['buttonBackground']),
      buttonTextColor: parseThemeColor(j['buttonTextColor']),
      inputBackground: parseThemeColor(j['inputBackground']),
      inputBorderColor: parseThemeColor(j['inputBorderColor']),
      inputFocusedBorderColor: parseThemeColor(j['inputFocusedBorderColor']),
      chipBackground: parseThemeColor(j['chipBackground']),
      chipTextColor: parseThemeColor(j['chipTextColor']),
      chipBorderColor: parseThemeColor(j['chipBorderColor']),
      dialogBackground: parseThemeColor(j['dialogBackground']),
      sheetBackground: parseThemeColor(j['sheetBackground']),
      snackBarBackground: parseThemeColor(j['snackBarBackground']),
      snackBarTextColor: parseThemeColor(j['snackBarTextColor']),
      quoteBackground: parseThemeColor(j['quoteBackground']),
      quoteBorderColor: parseThemeColor(j['quoteBorderColor']),
      quoteTextColor: parseThemeColor(j['quoteTextColor']),
      codeBackground: parseThemeColor(j['codeBackground']),
      codeBorderColor: parseThemeColor(j['codeBorderColor']),
      codeTextColor: parseThemeColor(j['codeTextColor']),
      spoilerBackground: parseThemeColor(j['spoilerBackground']),
      spoilerBorderColor: parseThemeColor(j['spoilerBorderColor']),
      spoilerHeaderColor: parseThemeColor(j['spoilerHeaderColor']),
      badgeBackground: parseThemeColor(j['badgeBackground']),
      badgeTextColor: parseThemeColor(j['badgeTextColor']),
      patternColor: parseThemeColor(j['patternColor']),
      patternOpacity: _dbl(j['patternOpacity'], 0.08, 0.0, 1.0),
      gradientColors: grads,
      gradientAngle: _dbl(j['gradientAngle'], 135.0, 0, 360),
      gradientType: _parseGradientType(_str(j['gradientType'])),
    );
  }
}

/// Пиксельная геометрия каждого элемента интерфейса (радиусы, отступы, высоты,
/// толщины обводок). Все значения опциональны — `null` означает наследовать
/// базовый `borderRadius` или системный дефолт Material 3.
class ThemeGeometry {
  const ThemeGeometry({
    this.cardRadius,
    this.buttonRadius,
    this.inputRadius,
    this.chipRadius,
    this.dialogRadius,
    this.sheetRadius,
    this.dockRadius,
    this.appBarRadius,
    this.avatarRadius,
    this.quoteRadius,
    this.codeRadius,
    this.spoilerRadius,
    this.badgeRadius,
    this.cardMarginH,
    this.cardMarginV,
    this.cardPaddingH,
    this.cardPaddingV,
    this.appBarHeight,
    this.dockHeight,
    this.dockMarginH,
    this.dockMarginBottom,
    this.dockMaxWidth,
    this.dividerThickness,
    this.buttonBorderWidth,
    this.inputBorderWidth,
    this.quoteBorderWidth,
    this.avatarBorderWidth,
  });

  final double? cardRadius;
  final double? buttonRadius;
  final double? inputRadius;
  final double? chipRadius;
  final double? dialogRadius;
  final double? sheetRadius;
  final double? dockRadius;
  final double? appBarRadius;
  final double? avatarRadius;
  final double? quoteRadius;
  final double? codeRadius;
  final double? spoilerRadius;
  final double? badgeRadius;
  final double? cardMarginH;
  final double? cardMarginV;
  final double? cardPaddingH;
  final double? cardPaddingV;
  final double? appBarHeight;
  final double? dockHeight;
  final double? dockMarginH;
  final double? dockMarginBottom;
  final double? dockMaxWidth;
  final double? dividerThickness;
  final double? buttonBorderWidth;
  final double? inputBorderWidth;
  final double? quoteBorderWidth;
  final double? avatarBorderWidth;

  bool get isEmpty => toJson().isEmpty;

  ThemeGeometry copyWith({
    double? cardRadius,
    double? buttonRadius,
    double? inputRadius,
    double? chipRadius,
    double? dialogRadius,
    double? sheetRadius,
    double? dockRadius,
    double? appBarRadius,
    double? avatarRadius,
    double? quoteRadius,
    double? codeRadius,
    double? spoilerRadius,
    double? badgeRadius,
    double? cardMarginH,
    double? cardMarginV,
    double? cardPaddingH,
    double? cardPaddingV,
    double? appBarHeight,
    double? dockHeight,
    double? dockMarginH,
    double? dockMarginBottom,
    double? dockMaxWidth,
    double? dividerThickness,
    double? buttonBorderWidth,
    double? inputBorderWidth,
    double? quoteBorderWidth,
    double? avatarBorderWidth,
  }) => ThemeGeometry(
    cardRadius: cardRadius ?? this.cardRadius,
    buttonRadius: buttonRadius ?? this.buttonRadius,
    inputRadius: inputRadius ?? this.inputRadius,
    chipRadius: chipRadius ?? this.chipRadius,
    dialogRadius: dialogRadius ?? this.dialogRadius,
    sheetRadius: sheetRadius ?? this.sheetRadius,
    dockRadius: dockRadius ?? this.dockRadius,
    appBarRadius: appBarRadius ?? this.appBarRadius,
    avatarRadius: avatarRadius ?? this.avatarRadius,
    quoteRadius: quoteRadius ?? this.quoteRadius,
    codeRadius: codeRadius ?? this.codeRadius,
    spoilerRadius: spoilerRadius ?? this.spoilerRadius,
    badgeRadius: badgeRadius ?? this.badgeRadius,
    cardMarginH: cardMarginH ?? this.cardMarginH,
    cardMarginV: cardMarginV ?? this.cardMarginV,
    cardPaddingH: cardPaddingH ?? this.cardPaddingH,
    cardPaddingV: cardPaddingV ?? this.cardPaddingV,
    appBarHeight: appBarHeight ?? this.appBarHeight,
    dockHeight: dockHeight ?? this.dockHeight,
    dockMarginH: dockMarginH ?? this.dockMarginH,
    dockMarginBottom: dockMarginBottom ?? this.dockMarginBottom,
    dockMaxWidth: dockMaxWidth ?? this.dockMaxWidth,
    dividerThickness: dividerThickness ?? this.dividerThickness,
    buttonBorderWidth: buttonBorderWidth ?? this.buttonBorderWidth,
    inputBorderWidth: inputBorderWidth ?? this.inputBorderWidth,
    quoteBorderWidth: quoteBorderWidth ?? this.quoteBorderWidth,
    avatarBorderWidth: avatarBorderWidth ?? this.avatarBorderWidth,
  );

  Map<String, Object> toJson() => {
    if (cardRadius != null) 'cardRadius': cardRadius!,
    if (buttonRadius != null) 'buttonRadius': buttonRadius!,
    if (inputRadius != null) 'inputRadius': inputRadius!,
    if (chipRadius != null) 'chipRadius': chipRadius!,
    if (dialogRadius != null) 'dialogRadius': dialogRadius!,
    if (sheetRadius != null) 'sheetRadius': sheetRadius!,
    if (dockRadius != null) 'dockRadius': dockRadius!,
    if (appBarRadius != null) 'appBarRadius': appBarRadius!,
    if (avatarRadius != null) 'avatarRadius': avatarRadius!,
    if (quoteRadius != null) 'quoteRadius': quoteRadius!,
    if (codeRadius != null) 'codeRadius': codeRadius!,
    if (spoilerRadius != null) 'spoilerRadius': spoilerRadius!,
    if (badgeRadius != null) 'badgeRadius': badgeRadius!,
    if (cardMarginH != null) 'cardMarginH': cardMarginH!,
    if (cardMarginV != null) 'cardMarginV': cardMarginV!,
    if (cardPaddingH != null) 'cardPaddingH': cardPaddingH!,
    if (cardPaddingV != null) 'cardPaddingV': cardPaddingV!,
    if (appBarHeight != null) 'appBarHeight': appBarHeight!,
    if (dockHeight != null) 'dockHeight': dockHeight!,
    if (dockMarginH != null) 'dockMarginH': dockMarginH!,
    if (dockMarginBottom != null) 'dockMarginBottom': dockMarginBottom!,
    if (dockMaxWidth != null) 'dockMaxWidth': dockMaxWidth!,
    if (dividerThickness != null) 'dividerThickness': dividerThickness!,
    if (buttonBorderWidth != null) 'buttonBorderWidth': buttonBorderWidth!,
    if (inputBorderWidth != null) 'inputBorderWidth': inputBorderWidth!,
    if (quoteBorderWidth != null) 'quoteBorderWidth': quoteBorderWidth!,
    if (avatarBorderWidth != null) 'avatarBorderWidth': avatarBorderWidth!,
  };

  static ThemeGeometry fromJson(Object? j) {
    if (j is! Map) return const ThemeGeometry();
    return ThemeGeometry(
      cardRadius: _optDbl(j['cardRadius'], 0, 48),
      buttonRadius: _optDbl(j['buttonRadius'], 0, 999),
      inputRadius: _optDbl(j['inputRadius'], 0, 48),
      chipRadius: _optDbl(j['chipRadius'], 0, 999),
      dialogRadius: _optDbl(j['dialogRadius'], 0, 48),
      sheetRadius: _optDbl(j['sheetRadius'], 0, 48),
      dockRadius: _optDbl(j['dockRadius'], 0, 999),
      appBarRadius: _optDbl(j['appBarRadius'], 0, 48),
      avatarRadius: _optDbl(j['avatarRadius'], 0, 999),
      quoteRadius: _optDbl(j['quoteRadius'], 0, 32),
      codeRadius: _optDbl(j['codeRadius'], 0, 32),
      spoilerRadius: _optDbl(j['spoilerRadius'], 0, 32),
      badgeRadius: _optDbl(j['badgeRadius'], 0, 999),
      cardMarginH: _optDbl(j['cardMarginH'], 0, 32),
      cardMarginV: _optDbl(j['cardMarginV'], 0, 24),
      cardPaddingH: _optDbl(j['cardPaddingH'], 4, 32),
      cardPaddingV: _optDbl(j['cardPaddingV'], 4, 32),
      appBarHeight: _optDbl(j['appBarHeight'], 44, 88),
      dockHeight: _optDbl(j['dockHeight'], 48, 84),
      dockMarginH: _optDbl(j['dockMarginH'], 0, 48),
      dockMarginBottom: _optDbl(j['dockMarginBottom'], 0, 36),
      dockMaxWidth: _optDbl(j['dockMaxWidth'], 240, 1200),
      dividerThickness: _optDbl(j['dividerThickness'], 0, 4),
      buttonBorderWidth: _optDbl(j['buttonBorderWidth'], 0, 4),
      inputBorderWidth: _optDbl(j['inputBorderWidth'], 0, 4),
      quoteBorderWidth: _optDbl(j['quoteBorderWidth'], 0, 10),
      avatarBorderWidth: _optDbl(j['avatarBorderWidth'], 0, 4),
    );
  }
}

/// Тонкие настройки типографики (шрифты, веса, интервалы, размеры).
class ThemeTypography {
  const ThemeTypography({
    this.monoFontFamily,
    this.fontScale = 1.0,
    this.titleWeight,
    this.bodyWeight,
    this.titleLetterSpacing,
    this.bodyLetterSpacing,
    this.lineHeight,
    this.appBarTitleSize,
    this.postFontSize,
    this.metaFontSize,
    this.uppercaseLabels = false,
  });

  final String? monoFontFamily;
  final double fontScale;
  final int? titleWeight;
  final int? bodyWeight;
  final double? titleLetterSpacing;
  final double? bodyLetterSpacing;
  final double? lineHeight;
  final double? appBarTitleSize;
  final double? postFontSize;
  final double? metaFontSize;
  final bool uppercaseLabels;

  bool get isEmpty => toJson().isEmpty;

  ThemeTypography copyWith({
    String? monoFontFamily,
    double? fontScale,
    int? titleWeight,
    int? bodyWeight,
    double? titleLetterSpacing,
    double? bodyLetterSpacing,
    double? lineHeight,
    double? appBarTitleSize,
    double? postFontSize,
    double? metaFontSize,
    bool? uppercaseLabels,
  }) => ThemeTypography(
    monoFontFamily: monoFontFamily ?? this.monoFontFamily,
    fontScale: fontScale ?? this.fontScale,
    titleWeight: titleWeight ?? this.titleWeight,
    bodyWeight: bodyWeight ?? this.bodyWeight,
    titleLetterSpacing: titleLetterSpacing ?? this.titleLetterSpacing,
    bodyLetterSpacing: bodyLetterSpacing ?? this.bodyLetterSpacing,
    lineHeight: lineHeight ?? this.lineHeight,
    appBarTitleSize: appBarTitleSize ?? this.appBarTitleSize,
    postFontSize: postFontSize ?? this.postFontSize,
    metaFontSize: metaFontSize ?? this.metaFontSize,
    uppercaseLabels: uppercaseLabels ?? this.uppercaseLabels,
  );

  Map<String, Object> toJson() => {
    if (monoFontFamily != null && monoFontFamily!.isNotEmpty)
      'monoFontFamily': monoFontFamily!,
    if (fontScale != 1.0) 'fontScale': fontScale,
    if (titleWeight != null) 'titleWeight': titleWeight!,
    if (bodyWeight != null) 'bodyWeight': bodyWeight!,
    if (titleLetterSpacing != null) 'titleLetterSpacing': titleLetterSpacing!,
    if (bodyLetterSpacing != null) 'bodyLetterSpacing': bodyLetterSpacing!,
    if (lineHeight != null) 'lineHeight': lineHeight!,
    if (appBarTitleSize != null) 'appBarTitleSize': appBarTitleSize!,
    if (postFontSize != null) 'postFontSize': postFontSize!,
    if (metaFontSize != null) 'metaFontSize': metaFontSize!,
    if (uppercaseLabels) 'uppercaseLabels': uppercaseLabels,
  };

  static ThemeTypography fromJson(Object? j) {
    if (j is! Map) return const ThemeTypography();
    int? weight(Object? v) {
      if (v is num) return (v.round() ~/ 100 * 100).clamp(100, 900);
      if (v is String) {
        final n = int.tryParse(v.replaceAll(RegExp(r'[^0-9]'), ''));
        if (n != null) return (n ~/ 100 * 100).clamp(100, 900);
      }
      return null;
    }

    return ThemeTypography(
      monoFontFamily: _nonEmpty(j['monoFontFamily']),
      fontScale: _dbl(j['fontScale'], 1.0, 0.8, 1.4),
      titleWeight: weight(j['titleWeight']),
      bodyWeight: weight(j['bodyWeight']),
      titleLetterSpacing: _optDbl(j['titleLetterSpacing'], -2.0, 6.0),
      bodyLetterSpacing: _optDbl(j['bodyLetterSpacing'], -1.0, 4.0),
      lineHeight: _optDbl(j['lineHeight'], 1.0, 2.2),
      appBarTitleSize: _optDbl(j['appBarTitleSize'], 13, 30),
      postFontSize: _optDbl(j['postFontSize'], 11, 24),
      metaFontSize: _optDbl(j['metaFontSize'], 9, 18),
      uppercaseLabels:
          j['uppercaseLabels'] is bool && j['uppercaseLabels'] as bool,
    );
  }
}

/// Текстуры фона, тени, стиль навигации, плавающий AppBar, анимации и переходы.
class ThemeChrome {
  const ThemeChrome({
    this.pattern = ThemePatternType.none,
    this.patternScale = 24.0,
    this.backgroundFit = 'cover',
    this.blurCards = false,
    this.shadowBlur,
    this.shadowSpread,
    this.shadowOffsetX,
    this.shadowOffsetY,
    this.shadowOpacity,
    this.floatingAppBar = false,
    this.centerAppBarTitle = false,
    this.dockIndicator = ThemeDockIndicator.pill,
    this.iconSize,
    this.durationScale = 1.0,
    this.motionCurve = ThemeMotionCurve.spring,
    this.pressScale = 0.94,
    this.pageTransition = ThemePageTransition.system,
  });

  final ThemePatternType pattern;
  final double patternScale;
  final String backgroundFit;
  final bool blurCards;
  final double? shadowBlur;
  final double? shadowSpread;
  final double? shadowOffsetX;
  final double? shadowOffsetY;
  final double? shadowOpacity;
  final bool floatingAppBar;
  final bool centerAppBarTitle;
  final ThemeDockIndicator dockIndicator;
  final double? iconSize;
  final double durationScale;
  final ThemeMotionCurve motionCurve;
  final double pressScale;
  final ThemePageTransition pageTransition;

  bool get isEmpty => toJson().isEmpty;

  ThemeChrome copyWith({
    ThemePatternType? pattern,
    double? patternScale,
    String? backgroundFit,
    bool? blurCards,
    double? shadowBlur,
    double? shadowSpread,
    double? shadowOffsetX,
    double? shadowOffsetY,
    double? shadowOpacity,
    bool? floatingAppBar,
    bool? centerAppBarTitle,
    ThemeDockIndicator? dockIndicator,
    double? iconSize,
    double? durationScale,
    ThemeMotionCurve? motionCurve,
    double? pressScale,
    ThemePageTransition? pageTransition,
  }) => ThemeChrome(
    pattern: pattern ?? this.pattern,
    patternScale: patternScale ?? this.patternScale,
    backgroundFit: backgroundFit ?? this.backgroundFit,
    blurCards: blurCards ?? this.blurCards,
    shadowBlur: shadowBlur ?? this.shadowBlur,
    shadowSpread: shadowSpread ?? this.shadowSpread,
    shadowOffsetX: shadowOffsetX ?? this.shadowOffsetX,
    shadowOffsetY: shadowOffsetY ?? this.shadowOffsetY,
    shadowOpacity: shadowOpacity ?? this.shadowOpacity,
    floatingAppBar: floatingAppBar ?? this.floatingAppBar,
    centerAppBarTitle: centerAppBarTitle ?? this.centerAppBarTitle,
    dockIndicator: dockIndicator ?? this.dockIndicator,
    iconSize: iconSize ?? this.iconSize,
    durationScale: durationScale ?? this.durationScale,
    motionCurve: motionCurve ?? this.motionCurve,
    pressScale: pressScale ?? this.pressScale,
    pageTransition: pageTransition ?? this.pageTransition,
  );

  Map<String, Object> toJson() => {
    if (pattern != ThemePatternType.none) 'pattern': pattern.name,
    if (patternScale != 24.0) 'patternScale': patternScale,
    if (backgroundFit != 'cover') 'backgroundFit': backgroundFit,
    if (blurCards) 'blurCards': blurCards,
    if (shadowBlur != null) 'shadowBlur': shadowBlur!,
    if (shadowSpread != null) 'shadowSpread': shadowSpread!,
    if (shadowOffsetX != null) 'shadowOffsetX': shadowOffsetX!,
    if (shadowOffsetY != null) 'shadowOffsetY': shadowOffsetY!,
    if (shadowOpacity != null) 'shadowOpacity': shadowOpacity!,
    if (floatingAppBar) 'floatingAppBar': floatingAppBar,
    if (centerAppBarTitle) 'centerAppBarTitle': centerAppBarTitle,
    if (dockIndicator != ThemeDockIndicator.pill)
      'dockIndicator': dockIndicator.name,
    if (iconSize != null) 'iconSize': iconSize!,
    if (durationScale != 1.0) 'durationScale': durationScale,
    if (motionCurve != ThemeMotionCurve.spring) 'motionCurve': motionCurve.name,
    if (pressScale != 0.94) 'pressScale': pressScale,
    if (pageTransition != ThemePageTransition.system)
      'pageTransition': pageTransition.name,
  };

  static ThemeChrome fromJson(Object? j) {
    if (j is! Map) return const ThemeChrome();
    final fitRaw = _str(j['backgroundFit']).toLowerCase();
    final fit = switch (fitRaw) {
      'contain' || 'repeat' || 'fill' => fitRaw,
      _ => 'cover',
    };
    return ThemeChrome(
      pattern: _parsePatternType(_str(j['pattern'])),
      patternScale: _dbl(j['patternScale'], 24.0, 6.0, 80.0),
      backgroundFit: fit,
      blurCards: j['blurCards'] is bool && j['blurCards'] as bool,
      shadowBlur: _optDbl(j['shadowBlur'], 0, 48),
      shadowSpread: _optDbl(j['shadowSpread'], -16, 16),
      shadowOffsetX: _optDbl(j['shadowOffsetX'], -20, 20),
      shadowOffsetY: _optDbl(j['shadowOffsetY'], -20, 28),
      shadowOpacity: _optDbl(j['shadowOpacity'], 0, 1),
      floatingAppBar:
          j['floatingAppBar'] is bool && j['floatingAppBar'] as bool,
      centerAppBarTitle:
          j['centerAppBarTitle'] is bool && j['centerAppBarTitle'] as bool,
      dockIndicator: _parseDockIndicator(_str(j['dockIndicator'])),
      iconSize: _optDbl(j['iconSize'], 16, 32),
      durationScale: _dbl(j['durationScale'], 1.0, 0.0, 2.5),
      motionCurve: _parseMotionCurve(_str(j['motionCurve'])),
      pressScale: _dbl(j['pressScale'], 0.94, 0.84, 1.0),
      pageTransition: _parsePageTransition(_str(j['pageTransition'])),
    );
  }
}

/// Оптические параметры преломления и блика кромки Liquid Glass (`liquid_lens.frag`
/// и `_LiquidGlassRimPainter`). Все значения жёстко ограничены (clamp), чтобы
/// сторонние темы не могли передать некорректные или ломающие рендер числа.
class ThemeLens {
  const ThemeLens({
    this.width = defaultWidth,
    this.strength = defaultStrength,
    this.chromatic = defaultChromatic,
    this.profile = defaultProfile,
    this.highlightAngle = defaultHighlightAngle,
    this.highlightWidth = defaultHighlightWidth,
  });

  static const double defaultWidth = 18.0;
  static const double defaultStrength = 14.0;
  static const double defaultChromatic = 0.08;
  static const List<double> defaultProfile = [0.0, 0.0625, 0.25, 0.5625, 1.0];
  static const double defaultHighlightAngle = 135.0;
  static const double defaultHighlightWidth = 0.35;

  /// Ширина преломляющей кромки в логических пикселях (`0..64`).
  final double width;

  /// Максимальное смещение преломления в логических пикселях (`0..48`).
  final double strength;

  /// Сила хроматической аберрации R/B (`0..0.5`).
  final double chromatic;

  /// Ровно 5 точек кривой профиля преломления от `0.0` (внутри) до `1.0` (край).
  final List<double> profile;

  /// Угол направления светового блика в градусах (`0..360`, CSS-конвенция:
  /// `135°` = верхний левый → нижний правый).
  final double highlightAngle;

  /// Ширина/охват светового блика фаски (`0..1`).
  final double highlightWidth;

  /// Возвращает гарантированно безопасную копию со всеми значениями в
  /// допустимых границах и профилем ровно из 5 конечных чисел в `[0, 1]`.
  ThemeLens clamped() => ThemeLens(
    width: _safeClamp(width, defaultWidth, 0.0, 64.0),
    strength: _safeClamp(strength, defaultStrength, 0.0, 48.0),
    chromatic: _safeClamp(chromatic, defaultChromatic, 0.0, 0.5),
    profile: sanitizeProfile(profile),
    highlightAngle: _normAngle(highlightAngle, defaultHighlightAngle),
    highlightWidth: _safeClamp(highlightWidth, defaultHighlightWidth, 0.0, 1.0),
  );

  static List<double> sanitizeProfile(Object? raw) {
    final out = List<double>.of(defaultProfile);
    if (raw is List) {
      final n = raw.length < 5 ? raw.length : 5;
      for (var i = 0; i < n; i++) {
        final v = raw[i];
        double? d;
        if (v is num) {
          d = v.toDouble();
        } else if (v is String) {
          d = double.tryParse(v.trim());
        }
        if (d != null && d.isFinite) {
          out[i] = d.clamp(0.0, 1.0);
        }
      }
    }
    return List<double>.unmodifiable(out);
  }

  static double _safeClamp(double v, double def, double min, double max) =>
      v.isFinite ? v.clamp(min, max) : def;

  static double _normAngle(double v, double def) {
    if (!v.isFinite) return def;
    final m = v % 360.0;
    return m < 0 ? m + 360.0 : m;
  }

  static bool _profileEqualsDefault(List<double> p) {
    if (p.length != 5) return false;
    for (var i = 0; i < 5; i++) {
      if ((p[i] - defaultProfile[i]).abs() > 1e-6) return false;
    }
    return true;
  }

  bool get isEmpty => toJson().isEmpty;

  ThemeLens copyWith({
    double? width,
    double? strength,
    double? chromatic,
    List<double>? profile,
    double? highlightAngle,
    double? highlightWidth,
  }) => ThemeLens(
    width: _safeClamp(width ?? this.width, defaultWidth, 0.0, 64.0),
    strength: _safeClamp(strength ?? this.strength, defaultStrength, 0.0, 48.0),
    chromatic: _safeClamp(
      chromatic ?? this.chromatic,
      defaultChromatic,
      0.0,
      0.5,
    ),
    profile: sanitizeProfile(profile ?? this.profile),
    highlightAngle: _normAngle(
      highlightAngle ?? this.highlightAngle,
      defaultHighlightAngle,
    ),
    highlightWidth: _safeClamp(
      highlightWidth ?? this.highlightWidth,
      defaultHighlightWidth,
      0.0,
      1.0,
    ),
  );

  Map<String, Object> toJson() {
    final c = clamped();
    return {
      if ((c.width - defaultWidth).abs() > 1e-6) 'width': c.width,
      if ((c.strength - defaultStrength).abs() > 1e-6) 'strength': c.strength,
      if ((c.chromatic - defaultChromatic).abs() > 1e-6)
        'chromatic': c.chromatic,
      if (!_profileEqualsDefault(c.profile)) 'profile': c.profile,
      if ((c.highlightAngle - defaultHighlightAngle).abs() > 1e-6)
        'highlightAngle': c.highlightAngle,
      if ((c.highlightWidth - defaultHighlightWidth).abs() > 1e-6)
        'highlightWidth': c.highlightWidth,
    };
  }

  static ThemeLens fromJson(Object? j) {
    if (j is! Map) return const ThemeLens();
    double? rawDbl(Object? v) {
      if (v is num) {
        final d = v.toDouble();
        return d.isFinite ? d : null;
      }
      if (v is String) {
        final d = double.tryParse(v.trim());
        return (d != null && d.isFinite) ? d : null;
      }
      return null;
    }

    final w = rawDbl(j['width']);
    final s = rawDbl(j['strength']);
    final ch = rawDbl(j['chromatic']);
    final ha = rawDbl(j['highlightAngle']);
    final hw = rawDbl(j['highlightWidth']);
    return ThemeLens(
      width: w != null ? w.clamp(0.0, 64.0) : defaultWidth,
      strength: s != null ? s.clamp(0.0, 48.0) : defaultStrength,
      chromatic: ch != null ? ch.clamp(0.0, 0.5) : defaultChromatic,
      profile: sanitizeProfile(j['profile']),
      highlightAngle:
          ha != null
              ? _normAngle(ha, defaultHighlightAngle)
              : defaultHighlightAngle,
      highlightWidth: hw != null ? hw.clamp(0.0, 1.0) : defaultHighlightWidth,
    );
  }
}

/// Настройки интеракций, физики пружин и взаимодействия между кнопками
/// (отклик нажатия, реакция соседних кнопок, морфинг дока, виброотклик,
/// анимации списков и переключения вкладок). Все числа жёстко ограничены.
class ThemeInteraction {
  const ThemeInteraction({
    this.buttonFeedback = ThemeButtonFeedback.scale,
    this.neighborReaction = ThemeNeighborReaction.none,
    this.neighborShiftPx = defaultNeighborShiftPx,
    this.dockMorph = ThemeDockMorph.slide,
    this.listEntrance = ThemeListEntrance.none,
    this.tabTransition = ThemeTabTransition.none,
    this.haptics = ThemeHapticStyle.none,
    this.springStiffness = defaultSpringStiffness,
    this.springDamping = defaultSpringDamping,
    this.staggerMs = defaultStaggerMs,
  });

  static const double defaultNeighborShiftPx = 5.0;
  static const double defaultSpringStiffness = 380.0;
  static const double defaultSpringDamping = 24.0;
  static const int defaultStaggerMs = 35;

  final ThemeButtonFeedback buttonFeedback;
  final ThemeNeighborReaction neighborReaction;
  final double neighborShiftPx;
  final ThemeDockMorph dockMorph;
  final ThemeListEntrance listEntrance;
  final ThemeTabTransition tabTransition;
  final ThemeHapticStyle haptics;
  final double springStiffness;
  final double springDamping;
  final int staggerMs;

  ThemeInteraction clamped() => ThemeInteraction(
    buttonFeedback: buttonFeedback,
    neighborReaction: neighborReaction,
    neighborShiftPx:
        neighborShiftPx.isFinite
            ? neighborShiftPx.clamp(0.0, 14.0)
            : defaultNeighborShiftPx,
    dockMorph: dockMorph,
    listEntrance: listEntrance,
    tabTransition: tabTransition,
    haptics: haptics,
    springStiffness:
        springStiffness.isFinite
            ? springStiffness.clamp(100.0, 900.0)
            : defaultSpringStiffness,
    springDamping:
        springDamping.isFinite
            ? springDamping.clamp(6.0, 40.0)
            : defaultSpringDamping,
    staggerMs: staggerMs.clamp(0, 120),
  );

  bool get isEmpty => toJson().isEmpty;

  ThemeInteraction copyWith({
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
  }) =>
      ThemeInteraction(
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
      ).clamped();

  Map<String, Object> toJson() {
    final c = clamped();
    return {
      if (c.buttonFeedback != ThemeButtonFeedback.scale)
        'buttonFeedback': c.buttonFeedback.name,
      if (c.neighborReaction != ThemeNeighborReaction.none)
        'neighborReaction': c.neighborReaction.name,
      if ((c.neighborShiftPx - defaultNeighborShiftPx).abs() > 1e-6)
        'neighborShiftPx': c.neighborShiftPx,
      if (c.dockMorph != ThemeDockMorph.slide) 'dockMorph': c.dockMorph.name,
      if (c.listEntrance != ThemeListEntrance.none)
        'listEntrance': c.listEntrance.name,
      if (c.tabTransition != ThemeTabTransition.none)
        'tabTransition': c.tabTransition.name,
      if (c.haptics != ThemeHapticStyle.none) 'haptics': c.haptics.name,
      if ((c.springStiffness - defaultSpringStiffness).abs() > 1e-6)
        'springStiffness': c.springStiffness,
      if ((c.springDamping - defaultSpringDamping).abs() > 1e-6)
        'springDamping': c.springDamping,
      if (c.staggerMs != defaultStaggerMs) 'staggerMs': c.staggerMs,
    };
  }

  static ThemeInteraction fromJson(Object? j) {
    if (j is! Map) return const ThemeInteraction();
    final stRaw = j['staggerMs'];
    final st =
        stRaw is num
            ? stRaw.round()
            : (stRaw is String ? int.tryParse(stRaw.trim()) : null);
    return ThemeInteraction(
      buttonFeedback: _parseButtonFeedback(_str(j['buttonFeedback'])),
      neighborReaction: _parseNeighborReaction(_str(j['neighborReaction'])),
      neighborShiftPx: _dbl(
        j['neighborShiftPx'],
        defaultNeighborShiftPx,
        0.0,
        14.0,
      ),
      dockMorph: _parseDockMorph(_str(j['dockMorph'])),
      listEntrance: _parseListEntrance(_str(j['listEntrance'])),
      tabTransition: _parseTabTransition(_str(j['tabTransition'])),
      haptics: _parseHapticStyle(_str(j['haptics'])),
      springStiffness: _dbl(
        j['springStiffness'],
        defaultSpringStiffness,
        100.0,
        900.0,
      ),
      springDamping: _dbl(j['springDamping'], defaultSpringDamping, 6.0, 40.0),
      staggerMs: (st ?? defaultStaggerMs).clamp(0, 120),
    );
  }
}

/// Полное описание темы оформления (`theme.json` или `theme.dart` внутри `.zip` или по URL).
class AppThemePack {
  const AppThemePack({
    required this.id,
    required this.name,
    this.author = '',
    this.version = '1.0.0',
    this.description = '',
    this.sourceUrl = '',
    this.builtIn = false,
    this.effect = ThemeEffect.none,
    this.preferredBrightness = 'system',
    this.blurSigma = 0.0,
    this.surfaceOpacity = 1.0,
    this.borderRadius = 14.0,
    this.borderWidth = 0.0,
    this.borderOpacity = 0.25,
    this.specularIntensity = 0.0,
    this.ambientMotion = false,
    this.cardElevation = 1.0,
    this.postDensity = 1.0,
    this.floatingDock = false,
    this.fontFamily,
    this.fontFile,
    this.monoFontFile,
    this.backgroundImage,
    this.backgroundOpacity = 0.35,
    this.light = const ThemePalette(),
    this.dark = const ThemePalette(),
    this.geometry = const ThemeGeometry(),
    this.typography = const ThemeTypography(),
    this.chrome = const ThemeChrome(),
    this.lens = const ThemeLens(),
    this.interaction = const ThemeInteraction(),
  });

  static const int schemaVersion = 2;

  final String id, name, author, version, description, sourceUrl;
  final bool builtIn;
  final ThemeEffect effect;

  /// `'system'`, `'light'` или `'dark'`.
  final String preferredBrightness;

  /// Сила размытия (BackdropFilter) для Liquid Glass, `0..32`.
  final double blurSigma;

  /// Прозрачность карточек и поверхностей (`0.12..1.0`).
  final double surfaceOpacity;

  /// Базовое скругление углов карточек и панелей (`0..32`).
  final double borderRadius;

  /// Толщина обводки карточек (`0..4`).
  final double borderWidth;

  /// Непрозрачность обводки (`0..1`).
  final double borderOpacity;

  /// Интенсивность направленного блика граней Liquid Glass (`0..1`).
  final double specularIntensity;

  /// Мягкое движение световых пятен под матовым стеклом.
  final bool ambientMotion;

  /// Тень карточек (`0..12`).
  final double cardElevation;

  /// Плотность интерфейса (`0.75..1.35`).
  final double postDensity;

  /// Плавающая закруглённая панель навигации.
  final bool floatingDock;

  final String? fontFamily;
  final String? fontFile;
  final String? monoFontFile;
  final String? backgroundImage;
  final double backgroundOpacity;
  final ThemePalette light;
  final ThemePalette dark;
  final ThemeGeometry geometry;
  final ThemeTypography typography;
  final ThemeChrome chrome;
  final ThemeLens lens;
  final ThemeInteraction interaction;

  AppThemePack copyWith({
    String? id,
    String? name,
    String? author,
    String? version,
    String? description,
    String? sourceUrl,
    bool? builtIn,
    ThemeEffect? effect,
    String? preferredBrightness,
    double? blurSigma,
    double? surfaceOpacity,
    double? borderRadius,
    double? borderWidth,
    double? borderOpacity,
    double? specularIntensity,
    bool? ambientMotion,
    double? cardElevation,
    double? postDensity,
    bool? floatingDock,
    String? fontFamily,
    String? fontFile,
    String? monoFontFile,
    String? backgroundImage,
    double? backgroundOpacity,
    ThemePalette? light,
    ThemePalette? dark,
    ThemeGeometry? geometry,
    ThemeTypography? typography,
    ThemeChrome? chrome,
    ThemeLens? lens,
    ThemeInteraction? interaction,
  }) => AppThemePack(
    id: id ?? this.id,
    name: name ?? this.name,
    author: author ?? this.author,
    version: version ?? this.version,
    description: description ?? this.description,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    builtIn: builtIn ?? this.builtIn,
    effect: effect ?? this.effect,
    preferredBrightness: preferredBrightness ?? this.preferredBrightness,
    blurSigma: blurSigma ?? this.blurSigma,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    borderRadius: borderRadius ?? this.borderRadius,
    borderWidth: borderWidth ?? this.borderWidth,
    borderOpacity: borderOpacity ?? this.borderOpacity,
    specularIntensity: specularIntensity ?? this.specularIntensity,
    ambientMotion: ambientMotion ?? this.ambientMotion,
    cardElevation: cardElevation ?? this.cardElevation,
    postDensity: postDensity ?? this.postDensity,
    floatingDock: floatingDock ?? this.floatingDock,
    fontFamily: fontFamily ?? this.fontFamily,
    fontFile: fontFile ?? this.fontFile,
    monoFontFile: monoFontFile ?? this.monoFontFile,
    backgroundImage: backgroundImage ?? this.backgroundImage,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    light: light ?? this.light,
    dark: dark ?? this.dark,
    geometry: geometry ?? this.geometry,
    typography: typography ?? this.typography,
    chrome: chrome ?? this.chrome,
    lens: lens ?? this.lens,
    interaction: interaction ?? this.interaction,
  );

  Map<String, Object> toJson() => {
    'schemaVersion': schemaVersion,
    'id': id,
    'name': name,
    if (author.isNotEmpty) 'author': author,
    'version': version,
    if (description.isNotEmpty) 'description': description,
    if (sourceUrl.isNotEmpty) 'sourceUrl': sourceUrl,
    'effect': effect.name,
    'preferredBrightness': preferredBrightness,
    'blurSigma': blurSigma,
    'surfaceOpacity': surfaceOpacity,
    'borderRadius': borderRadius,
    'borderWidth': borderWidth,
    'borderOpacity': borderOpacity,
    'specularIntensity': specularIntensity,
    'ambientMotion': ambientMotion,
    'cardElevation': cardElevation,
    'postDensity': postDensity,
    'floatingDock': floatingDock,
    if (fontFamily != null && fontFamily!.isNotEmpty) 'fontFamily': fontFamily!,
    if (fontFile != null && fontFile!.isNotEmpty) 'fontFile': fontFile!,
    if (monoFontFile != null && monoFontFile!.isNotEmpty)
      'monoFontFile': monoFontFile!,
    if (backgroundImage != null && backgroundImage!.isNotEmpty)
      'backgroundImage': backgroundImage!,
    'backgroundOpacity': backgroundOpacity,
    'light': light.toJson(),
    'dark': dark.toJson(),
    if (!geometry.isEmpty) 'geometry': geometry.toJson(),
    if (!typography.isEmpty) 'typography': typography.toJson(),
    if (!chrome.isEmpty) 'chrome': chrome.toJson(),
    if (!lens.isEmpty) 'lens': lens.toJson(),
    if (!interaction.isEmpty) 'interaction': interaction.toJson(),
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Экспортирует тему в виде читаемого Flutter/Dart-файла (`theme.dart`).
  String toFlutterDart() {
    String q(String s) =>
        "'${s.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll('\n', '\\n')}'";
    String c(int argb) =>
        'Color(0x${(argb & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')})';

    String fmtPalette(ThemePalette p) {
      final map = p.toJson();
      if (map.isEmpty) return 'ThemePalette()';
      final lines = <String>[];
      for (final e in map.entries) {
        if (e.key == 'gradientColors' && e.value is List) {
          final cols = [
            for (final v in e.value as List)
              if (parseThemeColor(v) != null) c(parseThemeColor(v)!),
          ];
          lines.add('    gradientColors: [${cols.join(', ')}],');
        } else if (e.key == 'gradientType') {
          lines.add('    gradientType: ThemeGradientType.${e.value},');
        } else if (e.value is String && (e.value as String).startsWith('#')) {
          final col = parseThemeColor(e.value);
          if (col != null) lines.add('    ${e.key}: ${c(col)},');
        } else {
          lines.add('    ${e.key}: ${e.value},');
        }
      }
      return 'ThemePalette(\n${lines.join('\n')}\n  )';
    }

    String fmtObj(String typeName, Map<String, Object> m) {
      final lines = <String>[];
      for (final e in m.entries) {
        final v = e.value;
        if (e.key == 'pattern') {
          lines.add('    pattern: ThemePatternType.$v,');
        } else if (e.key == 'dockIndicator') {
          lines.add('    dockIndicator: ThemeDockIndicator.$v,');
        } else if (e.key == 'motionCurve') {
          lines.add('    motionCurve: ThemeMotionCurve.$v,');
        } else if (e.key == 'pageTransition') {
          lines.add('    pageTransition: ThemePageTransition.$v,');
        } else if (e.key == 'buttonFeedback') {
          lines.add('    buttonFeedback: ThemeButtonFeedback.$v,');
        } else if (e.key == 'neighborReaction') {
          lines.add('    neighborReaction: ThemeNeighborReaction.$v,');
        } else if (e.key == 'dockMorph') {
          lines.add('    dockMorph: ThemeDockMorph.$v,');
        } else if (e.key == 'listEntrance') {
          lines.add('    listEntrance: ThemeListEntrance.$v,');
        } else if (e.key == 'tabTransition') {
          lines.add('    tabTransition: ThemeTabTransition.$v,');
        } else if (e.key == 'haptics') {
          lines.add('    haptics: ThemeHapticStyle.$v,');
        } else if (v is List) {
          lines.add('    ${e.key}: [${v.join(', ')}],');
        } else if (v is String) {
          lines.add('    ${e.key}: ${q(v)},');
        } else {
          lines.add('    ${e.key}: $v,');
        }
      }
      return '$typeName(\n${lines.join('\n')}\n  )';
    }

    final b =
        StringBuffer()
          ..writeln('// 4PDA Flutter Theme (theme.dart)')
          ..writeln('// Import directly in Settings -> Themes & Customization')
          ..writeln('final theme = FourpdaTheme(')
          ..writeln('  id: ${q(id)},')
          ..writeln('  name: ${q(name)},');
    if (author.isNotEmpty) b.writeln('  author: ${q(author)},');
    b.writeln('  version: ${q(version)},');
    if (description.isNotEmpty) b.writeln('  description: ${q(description)},');
    b
      ..writeln('  effect: ThemeEffect.${effect.name},')
      ..writeln('  preferredBrightness: ${q(preferredBrightness)},')
      ..writeln('  blurSigma: $blurSigma,')
      ..writeln('  surfaceOpacity: $surfaceOpacity,')
      ..writeln('  borderRadius: BorderRadius.circular($borderRadius),')
      ..writeln('  borderWidth: $borderWidth,')
      ..writeln('  borderOpacity: $borderOpacity,')
      ..writeln('  specularIntensity: $specularIntensity,')
      ..writeln('  ambientMotion: $ambientMotion,')
      ..writeln('  cardElevation: $cardElevation,')
      ..writeln('  postDensity: $postDensity,')
      ..writeln('  floatingDock: $floatingDock,');
    if (fontFamily != null && fontFamily!.isNotEmpty) {
      b.writeln('  fontFamily: ${q(fontFamily!)},');
    }
    if (fontFile != null && fontFile!.isNotEmpty) {
      b.writeln('  fontFile: ${q(fontFile!)},');
    }
    if (monoFontFile != null && monoFontFile!.isNotEmpty) {
      b.writeln('  monoFontFile: ${q(monoFontFile!)},');
    }
    if (backgroundImage != null && backgroundImage!.isNotEmpty) {
      b.writeln('  backgroundImage: ${q(backgroundImage!)},');
      b.writeln('  backgroundOpacity: $backgroundOpacity,');
    }
    b
      ..writeln('  light: ${fmtPalette(light)},')
      ..writeln('  dark: ${fmtPalette(dark)},');
    if (!geometry.isEmpty) {
      b.writeln('  geometry: ${fmtObj('ThemeGeometry', geometry.toJson())},');
    }
    if (!typography.isEmpty) {
      b.writeln(
        '  typography: ${fmtObj('ThemeTypography', typography.toJson())},',
      );
    }
    if (!chrome.isEmpty) {
      b.writeln('  chrome: ${fmtObj('ThemeChrome', chrome.toJson())},');
    }
    if (!lens.isEmpty) {
      b.writeln('  lens: ${fmtObj('ThemeLens', lens.toJson())},');
    }
    if (!interaction.isEmpty) {
      b.writeln(
        '  interaction: ${fmtObj('ThemeInteraction', interaction.toJson())},',
      );
    }
    b.writeln(');');
    return b.toString();
  }

  static AppThemePack fromJson(
    Object? raw, {
    String? fallbackId,
    String? sourceUrl,
    bool builtIn = false,
  }) {
    if (raw is! Map) {
      throw const FormatException('theme.json должен быть JSON-объектом');
    }
    final name = _str(raw['name']).trim();
    if (name.isEmpty) {
      throw const FormatException('В theme.json отсутствует поле "name"');
    }
    final rawId = _str(raw['id']).trim();
    final safeId = _sanitizeThemeId(
      rawId.isNotEmpty ? rawId : (fallbackId ?? name),
    );

    final effect = _parseEffect(_str(raw['effect']));

    // Если автор указал цвета прямо в корне (без разделения на light/dark),
    // подхватываем их как базу для обеих палитр.
    final rootPalette = ThemePalette.fromJson(raw);
    final light =
        raw['light'] is Map ? ThemePalette.fromJson(raw['light']) : rootPalette;
    final dark =
        raw['dark'] is Map ? ThemePalette.fromJson(raw['dark']) : rootPalette;

    final geoMap = <Object?, Object?>{
      ...raw,
      if (raw['geometry'] is Map) ...(raw['geometry'] as Map),
      if (raw['shapes'] is Map) ...(raw['shapes'] as Map),
    };
    final typoMap = <Object?, Object?>{
      ...raw,
      if (raw['typography'] is Map) ...(raw['typography'] as Map),
    };
    final chromeMap = <Object?, Object?>{
      ...raw,
      if (raw['chrome'] is Map) ...(raw['chrome'] as Map),
      if (raw['effects'] is Map) ...(raw['effects'] as Map),
      if (raw['motion'] is Map) ...(raw['motion'] as Map),
    };

    final isGlass = effect == ThemeEffect.liquidGlass;
    final isBrutal = effect == ThemeEffect.brutalist;
    return AppThemePack(
      id: safeId,
      name: name,
      author: _str(raw['author']).trim(),
      version:
          _str(raw['version']).trim().isEmpty
              ? '1.0.0'
              : _str(raw['version']).trim(),
      description: _str(raw['description']).trim(),
      sourceUrl:
          (sourceUrl != null && sourceUrl.isNotEmpty)
              ? sourceUrl
              : _str(raw['sourceUrl']).trim(),
      builtIn: builtIn,
      effect: effect,
      preferredBrightness: switch (_str(raw['preferredBrightness'])) {
        'light' => 'light',
        'dark' => 'dark',
        _ => 'system',
      },
      blurSigma: _dbl(
        raw['blurSigma'] ?? raw['blur'],
        isGlass ? 18.0 : 0.0,
        0,
        32,
      ),
      surfaceOpacity: _dbl(
        raw['surfaceOpacity'] ?? raw['opacity'],
        isGlass ? 0.28 : 1.0,
        0.12,
        1.0,
      ),
      borderRadius: _dbl(
        raw['borderRadius'] ?? raw['radius'],
        isGlass ? 20.0 : (isBrutal ? 2.0 : 14.0),
        0,
        36,
      ),
      borderWidth: _dbl(
        raw['borderWidth'],
        isGlass ? 1.1 : (isBrutal ? 2.2 : 0.0),
        0,
        4,
      ),
      borderOpacity: _dbl(
        raw['borderOpacity'],
        isGlass ? 0.35 : (isBrutal ? 1.0 : 0.25),
        0,
        1,
      ),
      specularIntensity: _dbl(
        raw['specularIntensity'] ?? raw['specular'],
        isGlass ? 0.72 : 0.0,
        0,
        1,
      ),
      ambientMotion:
          raw['ambientMotion'] is bool ? raw['ambientMotion'] as bool : isGlass,
      cardElevation: _dbl(
        raw['cardElevation'] ?? raw['elevation'],
        (isGlass || isBrutal) ? 0.0 : 1.0,
        0,
        12,
      ),
      postDensity: _dbl(raw['postDensity'] ?? raw['density'], 1.0, 0.75, 1.35),
      floatingDock:
          raw['floatingDock'] is bool ? raw['floatingDock'] as bool : isGlass,
      fontFamily: _nonEmpty(raw['fontFamily']),
      fontFile: _nonEmpty(raw['fontFile']),
      monoFontFile: _nonEmpty(raw['monoFontFile']),
      backgroundImage: _nonEmpty(raw['backgroundImage'] ?? raw['wallpaper']),
      backgroundOpacity: _dbl(raw['backgroundOpacity'], 0.35, 0.05, 1.0),
      light: light,
      dark: dark,
      geometry: ThemeGeometry.fromJson(geoMap),
      typography: ThemeTypography.fromJson(typoMap),
      chrome: ThemeChrome.fromJson(chromeMap),
      lens: ThemeLens.fromJson(raw['lens']),
      interaction: ThemeInteraction.fromJson(raw['interaction']),
    );
  }
}

/// Базовая тема по умолчанию (стандартный Material You из первых версий).
/// Все остальные темы (Liquid Glass, Neo-Brutalism, AMOLED и т.д.) являются
/// пользовательскими и импортируются из `.zip`, `theme.dart`, GitHub или `theme.json`.
const List<AppThemePack> builtInThemePacks = [
  AppThemePack(
    id: 'default_indigo',
    name: 'Material You (по умолчанию)',
    author: 'Default',
    description: 'Стандартная тема Material 3 с первых версий клиента',
    builtIn: true,
    effect: ThemeEffect.none,
    borderRadius: 14,
  ),
];

// --------------------------------------------------- распаковка .zip архивов

class ExtractedThemeArchive {
  const ExtractedThemeArchive({
    required this.pack,
    this.backgroundBytes,
    this.backgroundExt,
    this.fontBytes,
    this.fontExt,
    this.monoFontBytes,
    this.monoFontExt,
  });

  final AppThemePack pack;
  final Uint8List? backgroundBytes;
  final String? backgroundExt;
  final Uint8List? fontBytes;
  final String? fontExt;
  final Uint8List? monoFontBytes;
  final String? monoFontExt;
}

/// Чистый Dart-распаковщик стандартных `.zip`-архивов (Store и Deflate),
/// использующий Central Directory (корректно читает GitHub-архивы с data
/// descriptor bit 3, а также архивы из Rust, Linux `zip` и Windows).
Map<String, Uint8List> extractZipEntries(
  Uint8List bytes, {
  int maxFiles = 64,
  int maxTotalBytes = 20 * 1024 * 1024,
}) {
  if (bytes.length < 22) {
    throw const FormatException('Файл слишком мал для ZIP-архива');
  }
  final bd = ByteData.sublistView(bytes);
  var eocd = -1;
  final minSearch = (bytes.length - 65557).clamp(0, bytes.length - 22);
  for (var i = bytes.length - 22; i >= minSearch; i--) {
    if (bytes[i] == 0x50 &&
        bytes[i + 1] == 0x4B &&
        bytes[i + 2] == 0x05 &&
        bytes[i + 3] == 0x06) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) {
    throw const FormatException('Не найдена сигнатура ZIP-архива (EOCD)');
  }

  final entryCount = bd.getUint16(eocd + 10, Endian.little);
  final cdOffset = bd.getUint32(eocd + 16, Endian.little);
  if (cdOffset >= bytes.length) {
    throw const FormatException('Повреждённый каталог ZIP-архива');
  }

  final out = <String, Uint8List>{};
  var pos = cdOffset;
  var totalUncompressed = 0;

  for (var idx = 0; idx < entryCount && idx < maxFiles; idx++) {
    if (pos + 46 > bytes.length) break;
    if (bd.getUint32(pos, Endian.little) != 0x02014b50) break;

    final method = bd.getUint16(pos + 10, Endian.little);
    final compSize = bd.getUint32(pos + 20, Endian.little);
    final uncompSize = bd.getUint32(pos + 24, Endian.little);
    final nameLen = bd.getUint16(pos + 28, Endian.little);
    final extraLen = bd.getUint16(pos + 30, Endian.little);
    final commentLen = bd.getUint16(pos + 32, Endian.little);
    final localOffset = bd.getUint32(pos + 42, Endian.little);

    if (pos + 46 + nameLen > bytes.length) break;
    final rawName = utf8.decode(
      bytes.sublist(pos + 46, pos + 46 + nameLen),
      allowMalformed: true,
    );
    pos += 46 + nameLen + extraLen + commentLen;

    final name = rawName.replaceAll('\\', '/');
    if (name.endsWith('/') ||
        name.startsWith('/') ||
        name.contains('..') ||
        name.startsWith('__MACOSX/')) {
      continue;
    }
    if (uncompSize > maxTotalBytes ||
        totalUncompressed + uncompSize > maxTotalBytes) {
      throw const FormatException('Архив темы превышает лимит размера (20 МБ)');
    }
    if (localOffset + 30 > bytes.length ||
        bd.getUint32(localOffset, Endian.little) != 0x04034b50) {
      continue;
    }
    final localNameLen = bd.getUint16(localOffset + 26, Endian.little);
    final localExtraLen = bd.getUint16(localOffset + 28, Endian.little);
    final dataStart = localOffset + 30 + localNameLen + localExtraLen;
    final dataEnd = dataStart + compSize;
    if (dataEnd > bytes.length) continue;

    final compressed = bytes.sublist(dataStart, dataEnd);
    Uint8List data;
    if (method == 0) {
      data = compressed;
    } else if (method == 8) {
      data = Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed));
    } else {
      continue;
    }
    totalUncompressed += data.length;
    if (totalUncompressed > maxTotalBytes) {
      throw const FormatException('Архив темы превышает лимит размера (20 МБ)');
    }
    out[name] = data;
  }
  return out;
}

/// Разбирает `.zip`-архив темы: находит `theme.json` или `theme.dart`,
/// опциональные обои (`backgroundImage`), основной шрифт (`fontFile`) и
/// моноширинный шрифт (`monoFontFile`).
ExtractedThemeArchive parseThemeZip(
  Uint8List zipBytes, {
  String? sourceUrl,
  String? fallbackId,
}) {
  final files = extractZipEntries(zipBytes);
  if (files.isEmpty) {
    throw const FormatException('ZIP-архив пуст');
  }

  String? manifestPath;
  for (final targetName in const ['theme.json', 'theme.dart']) {
    for (final k in files.keys) {
      if (k.split('/').last.toLowerCase() == targetName) {
        manifestPath = k;
        break;
      }
    }
    if (manifestPath != null) break;
  }
  manifestPath ??=
      files.keys.where((k) => k.toLowerCase().endsWith('.json')).firstOrNull ??
      files.keys.where((k) => k.toLowerCase().endsWith('.dart')).firstOrNull;
  if (manifestPath == null) {
    throw const FormatException(
      'В ZIP-архиве не найден файл theme.json или theme.dart',
    );
  }

  final prefix =
      manifestPath.contains('/')
          ? manifestPath.substring(0, manifestPath.lastIndexOf('/') + 1)
          : '';
  final manifestText = utf8.decode(files[manifestPath]!, allowMalformed: false);
  final pack = parseThemeManifestText(
    manifestText,
    fallbackId: fallbackId,
    sourceUrl: sourceUrl,
    preferDart: manifestPath.toLowerCase().endsWith('.dart'),
  );

  String? findAssetKey(
    String? relPath,
    List<String> exts, {
    bool fallbackFirst = true,
    String? excludeKey,
  }) {
    if (relPath != null && relPath.isNotEmpty && !relPath.startsWith('http')) {
      final norm = relPath
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'^/+'), '');
      for (final candidate in ['$prefix$norm', norm]) {
        if (files.containsKey(candidate)) return candidate;
      }
      final lowTarget = norm.toLowerCase();
      for (final k in files.keys) {
        if (k.toLowerCase().endsWith(lowTarget)) return k;
      }
    }
    if (!fallbackFirst) return null;
    for (final k in files.keys) {
      if (k == excludeKey) continue;
      final low = k.toLowerCase();
      if (exts.any(low.endsWith)) return k;
    }
    return null;
  }

  String extOf(String key, String def) =>
      key.contains('.') ? key.split('.').last.toLowerCase() : def;

  const imgExts = ['.png', '.jpg', '.jpeg', '.webp'];
  const fontExts = ['.ttf', '.otf'];
  final bgKey =
      (pack.backgroundImage != null && pack.backgroundImage!.startsWith('http'))
          ? null
          : findAssetKey(pack.backgroundImage, imgExts);
  final fontKey = findAssetKey(pack.fontFile, fontExts);
  final monoKey = findAssetKey(
    pack.monoFontFile,
    fontExts,
    fallbackFirst: false,
    excludeKey: fontKey,
  );

  return ExtractedThemeArchive(
    pack: pack,
    backgroundBytes: bgKey != null ? files[bgKey] : null,
    backgroundExt: bgKey != null ? extOf(bgKey, 'png') : null,
    fontBytes: fontKey != null ? files[fontKey] : null,
    fontExt: fontKey != null ? extOf(fontKey, 'ttf') : null,
    monoFontBytes: monoKey != null ? files[monoKey] : null,
    monoFontExt: monoKey != null ? extOf(monoKey, 'ttf') : null,
  );
}

/// Превращает ссылку пользователя (GitHub-репозиторий, blob-файл, прямой `.zip`,
/// `theme.dart` или `theme.json`) в упорядоченный список URL-кандидатов.
List<String> resolveThemeDownloadCandidates(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return const [];
  final withScheme =
      trimmed.startsWith('http://') || trimmed.startsWith('https://')
          ? trimmed
          : 'https://$trimmed';
  final uri = Uri.tryParse(withScheme);
  if (uri == null || uri.host.isEmpty) return const [];

  final host = uri.host.toLowerCase();
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();

  if (host == 'github.com' && segs.length >= 5 && segs[2] == 'blob') {
    final raw =
        'https://raw.githubusercontent.com/${segs[0]}/${segs[1]}/${segs.sublist(3).join('/')}';
    return [raw];
  }

  if (host == 'github.com' &&
      (segs.length == 2 || (segs.length >= 4 && segs[2] == 'tree'))) {
    final user = segs[0];
    final repo = segs[1].replaceFirst(RegExp(r'\.git$'), '');
    if (segs.length >= 4 && segs[2] == 'tree') {
      final branch = segs[3];
      return [
        'https://github.com/$user/$repo/archive/refs/heads/$branch.zip',
        'https://raw.githubusercontent.com/$user/$repo/$branch/theme.json',
        'https://raw.githubusercontent.com/$user/$repo/$branch/theme.dart',
      ];
    }
    return [
      'https://github.com/$user/$repo/archive/refs/heads/main.zip',
      'https://github.com/$user/$repo/archive/refs/heads/master.zip',
      'https://raw.githubusercontent.com/$user/$repo/main/theme.json',
      'https://raw.githubusercontent.com/$user/$repo/main/theme.dart',
      'https://raw.githubusercontent.com/$user/$repo/master/theme.json',
      'https://raw.githubusercontent.com/$user/$repo/master/theme.dart',
    ];
  }

  return [uri.toString()];
}

// --------------------------------------------- парсер Flutter / Dart тем

/// Автоматически определяет формат текстового манифеста (`theme.json` или
/// Flutter/Dart-файл `theme.dart`) и возвращает [AppThemePack].
AppThemePack parseThemeManifestText(
  String text, {
  String? fallbackId,
  String? sourceUrl,
  bool preferDart = false,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Файл темы пуст');
  }
  if (!preferDart && trimmed.startsWith('{')) {
    return AppThemePack.fromJson(
      jsonDecode(trimmed),
      fallbackId: fallbackId,
      sourceUrl: sourceUrl,
    );
  }
  if (trimmed.startsWith('{')) {
    try {
      return AppThemePack.fromJson(
        jsonDecode(trimmed),
        fallbackId: fallbackId,
        sourceUrl: sourceUrl,
      );
    } catch (_) {}
  }
  return parseFlutterThemeSource(
    trimmed,
    fallbackId: fallbackId,
    sourceUrl: sourceUrl,
  );
}

/// Разбирает тему, написанную на Flutter / Dart (`theme.dart`), включая
/// вложенные блоки `ThemeGeometry`, `ThemeTypography`, `ThemeChrome`,
/// `ThemePalette`, `ThemeData`, `ColorScheme`, `CardThemeData`, `AppBarTheme`,
/// `NavigationBarThemeData`, `Color(0xFF...)`, `Colors.*`, `BorderRadius.circular`.
AppThemePack parseFlutterThemeSource(
  String source, {
  String? fallbackId,
  String? sourceUrl,
}) {
  final clean = _stripDartComments(source);
  final looksLikeDart = RegExp(
    r'\b(?:FourpdaTheme|AppThemePack|ThemeData|ColorScheme|ThemePalette|ThemeGeometry|ThemeTypography|ThemeChrome|ThemeLens|ThemeInteraction|Color\s*\(|Colors\.)',
  ).hasMatch(clean);
  if (!looksLikeDart) {
    throw const FormatException(
      'Не удалось распознать Flutter/Dart тему (ожидается FourpdaTheme, ThemeData или Color)',
    );
  }

  final lightBlock =
      _extractDartCallBlock(clean, 'light') ??
      _extractDartVarBlock(clean, 'lightTheme');
  final darkBlock =
      _extractDartCallBlock(clean, 'dark') ??
      _extractDartVarBlock(clean, 'darkTheme');
  final geoBlock =
      _extractDartCallBlock(clean, 'geometry') ??
      _extractDartCallBlock(clean, 'shapes');
  final typoBlock = _extractDartCallBlock(clean, 'typography');
  final chromeBlock =
      _extractDartCallBlock(clean, 'chrome') ??
      _extractDartCallBlock(clean, 'effects') ??
      _extractDartCallBlock(clean, 'motion');
  final lensBlock = _extractDartCallBlock(clean, 'lens');
  final interBlock = _extractDartCallBlock(clean, 'interaction');

  var rootOnly = clean;
  for (final b in [
    lightBlock,
    darkBlock,
    geoBlock,
    typoBlock,
    chromeBlock,
    lensBlock,
    interBlock,
  ]) {
    if (b != null) rootOnly = rootOnly.replaceFirst(b, '');
  }

  String? strProp(String src, List<String> names) {
    for (final n in names) {
      final m = RegExp(
        '(?:^|[^A-Za-z0-9_])$n\\s*:\\s*(?:'
        "'((?:\\\\.|[^'\\\\])*)'|"
        '"((?:\\\\.|[^"\\\\])*)")',
      ).firstMatch(src);
      if (m != null) {
        final raw = m.group(1) ?? m.group(2) ?? '';
        return raw
            .replaceAll(r'\n', '\n')
            .replaceAll(r"\'", "'")
            .replaceAll(r'\"', '"')
            .replaceAll(r'\\', '\\');
      }
    }
    return null;
  }

  double? numProp(String src, List<String> names) {
    for (final n in names) {
      final m = RegExp(
        '(?:^|[^A-Za-z0-9_])$n\\s*:\\s*'
        r'(?:(?:const\s+)?BorderRadius\.circular\s*\(\s*(-?[0-9]+(?:\.[0-9]+)?)\s*\)|'
        r'(-?[0-9]+(?:\.[0-9]+)?))',
      ).firstMatch(src);
      if (m != null) {
        final raw = m.group(1) ?? m.group(2);
        if (raw != null) return double.tryParse(raw);
      }
    }
    return null;
  }

  bool? boolProp(String src, List<String> names) {
    for (final n in names) {
      final m = RegExp(
        '(?:^|[^A-Za-z0-9_])$n\\s*:\\s*(true|false)\\b',
      ).firstMatch(src);
      if (m != null) return m.group(1) == 'true';
    }
    return null;
  }

  String? enumProp(String src, String field, String enumName) {
    final m = RegExp(
      '(?:^|[^A-Za-z0-9_])$field\\s*:\\s*$enumName\\.([A-Za-z_][A-Za-z0-9_]*)',
    ).firstMatch(src);
    return m?.group(1) ?? strProp(src, [field]);
  }

  final effectEnum = enumProp(rootOnly, 'effect', 'ThemeEffect') ?? '';
  final brightRaw =
      strProp(rootOnly, ['preferredBrightness']) ??
      RegExp(
        r'\bbrightness\s*:\s*Brightness\.(light|dark)\b',
      ).firstMatch(rootOnly)?.group(1) ??
      'system';

  final rootPal = _parseDartPalette(rootOnly);
  final lightPal = lightBlock != null ? _parseDartPalette(lightBlock) : rootPal;
  final darkPal = darkBlock != null ? _parseDartPalette(darkBlock) : rootPal;

  // Разбираем геометрию, типографику и хром (из своих блоков + fallback из корня)
  final geoSrc = geoBlock != null ? '$geoBlock\n$rootOnly' : rootOnly;
  final typoSrc = typoBlock != null ? '$typoBlock\n$rootOnly' : rootOnly;
  final chromeSrc = chromeBlock != null ? '$chromeBlock\n$rootOnly' : rootOnly;

  final geoJson = <String, Object>{};
  for (final k in const [
    'cardRadius',
    'buttonRadius',
    'inputRadius',
    'chipRadius',
    'dialogRadius',
    'sheetRadius',
    'dockRadius',
    'appBarRadius',
    'avatarRadius',
    'quoteRadius',
    'codeRadius',
    'spoilerRadius',
    'badgeRadius',
    'cardMarginH',
    'cardMarginV',
    'cardPaddingH',
    'cardPaddingV',
    'appBarHeight',
    'dockHeight',
    'dockMarginH',
    'dockMarginBottom',
    'dockMaxWidth',
    'dividerThickness',
    'buttonBorderWidth',
    'inputBorderWidth',
    'quoteBorderWidth',
    'avatarBorderWidth',
  ]) {
    final v = numProp(geoSrc, [k]);
    if (v != null) geoJson[k] = v;
  }

  final typoJson = <String, Object>{};
  final monoFam = strProp(typoSrc, ['monoFontFamily']);
  if (monoFam != null && monoFam.isNotEmpty) {
    typoJson['monoFontFamily'] = monoFam;
  }
  for (final k in const [
    'fontScale',
    'titleLetterSpacing',
    'bodyLetterSpacing',
    'lineHeight',
    'appBarTitleSize',
    'postFontSize',
    'metaFontSize',
  ]) {
    final v = numProp(typoSrc, [k]);
    if (v != null) typoJson[k] = v;
  }
  for (final wk in const ['titleWeight', 'bodyWeight']) {
    final fw = RegExp(
      '(?:^|[^A-Za-z0-9_])$wk\\s*:\\s*(?:FontWeight\\.w([1-9]00)|([1-9]00))',
    ).firstMatch(typoSrc);
    if (fw != null) {
      typoJson[wk] = int.parse(fw.group(1) ?? fw.group(2)!);
    }
  }
  final upper = boolProp(typoSrc, ['uppercaseLabels']);
  if (upper != null) typoJson['uppercaseLabels'] = upper;

  final chromeJson = <String, Object>{};
  final pat = enumProp(chromeSrc, 'pattern', 'ThemePatternType');
  if (pat != null && pat.isNotEmpty) chromeJson['pattern'] = pat;
  final ind = enumProp(chromeSrc, 'dockIndicator', 'ThemeDockIndicator');
  if (ind != null && ind.isNotEmpty) chromeJson['dockIndicator'] = ind;
  final cur = enumProp(chromeSrc, 'motionCurve', 'ThemeMotionCurve');
  if (cur != null && cur.isNotEmpty) chromeJson['motionCurve'] = cur;
  final tr = enumProp(chromeSrc, 'pageTransition', 'ThemePageTransition');
  if (tr != null && tr.isNotEmpty) chromeJson['pageTransition'] = tr;
  final bgFit = strProp(chromeSrc, ['backgroundFit']);
  if (bgFit != null && bgFit.isNotEmpty) chromeJson['backgroundFit'] = bgFit;
  for (final k in const [
    'patternScale',
    'shadowBlur',
    'shadowSpread',
    'shadowOffsetX',
    'shadowOffsetY',
    'shadowOpacity',
    'iconSize',
    'durationScale',
    'pressScale',
  ]) {
    final v = numProp(chromeSrc, [k]);
    if (v != null) chromeJson[k] = v;
  }
  for (final bk in const ['blurCards', 'floatingAppBar', 'centerAppBarTitle']) {
    final v = boolProp(chromeSrc, [bk]);
    if (v != null) chromeJson[bk] = v;
  }

  final lensJson = <String, Object>{};
  if (lensBlock != null) {
    for (final k in const [
      'width',
      'strength',
      'chromatic',
      'highlightAngle',
      'highlightWidth',
    ]) {
      final v = numProp(lensBlock, [k]);
      if (v != null) lensJson[k] = v;
    }
    final profMatch = RegExp(
      r'\bprofile\s*:\s*(?:const\s*)?\[([^\]]+)\]',
    ).firstMatch(lensBlock);
    if (profMatch != null) {
      final nums = <double>[];
      for (final part in profMatch.group(1)!.split(',')) {
        final d = double.tryParse(part.trim());
        if (d != null) nums.add(d);
      }
      if (nums.isNotEmpty) lensJson['profile'] = nums;
    }
  }

  final interJson = <String, Object>{};
  if (interBlock != null) {
    final bf = enumProp(interBlock, 'buttonFeedback', 'ThemeButtonFeedback');
    if (bf != null && bf.isNotEmpty) interJson['buttonFeedback'] = bf;
    final nr = enumProp(
      interBlock,
      'neighborReaction',
      'ThemeNeighborReaction',
    );
    if (nr != null && nr.isNotEmpty) interJson['neighborReaction'] = nr;
    final dm = enumProp(interBlock, 'dockMorph', 'ThemeDockMorph');
    if (dm != null && dm.isNotEmpty) interJson['dockMorph'] = dm;
    final le = enumProp(interBlock, 'listEntrance', 'ThemeListEntrance');
    if (le != null && le.isNotEmpty) interJson['listEntrance'] = le;
    final tt = enumProp(interBlock, 'tabTransition', 'ThemeTabTransition');
    if (tt != null && tt.isNotEmpty) interJson['tabTransition'] = tt;
    final hp = enumProp(interBlock, 'haptics', 'ThemeHapticStyle');
    if (hp != null && hp.isNotEmpty) interJson['haptics'] = hp;
    for (final k in const [
      'neighborShiftPx',
      'springStiffness',
      'springDamping',
      'staggerMs',
    ]) {
      final v = numProp(interBlock, [k]);
      if (v != null) interJson[k] = k == 'staggerMs' ? v.round() : v;
    }
  }

  final name =
      strProp(rootOnly, ['name'])?.trim() ??
      (fallbackId != null && fallbackId.trim().isNotEmpty
          ? fallbackId.trim()
          : 'Flutter Theme');
  final id = strProp(rootOnly, ['id'])?.trim();
  final author = strProp(rootOnly, ['author'])?.trim() ?? '';
  final version = strProp(rootOnly, ['version'])?.trim() ?? '1.0.0';
  final description = strProp(rootOnly, ['description'])?.trim() ?? '';
  final blurSigma = numProp(rootOnly, ['blurSigma', 'blur']);
  final surfaceOpacity = numProp(rootOnly, ['surfaceOpacity', 'opacity']);
  final borderRadius = numProp(rootOnly, ['borderRadius', 'radius']);
  final borderWidth = numProp(rootOnly, ['borderWidth']);
  final borderOpacity = numProp(rootOnly, ['borderOpacity']);
  final specularIntensity = numProp(rootOnly, [
    'specularIntensity',
    'specular',
  ]);
  final ambientMotion = boolProp(rootOnly, ['ambientMotion']);
  final cardElevation = numProp(rootOnly, ['cardElevation', 'elevation']);
  final postDensity = numProp(rootOnly, ['postDensity', 'density']);
  final floatingDock = boolProp(rootOnly, ['floatingDock']);
  final fontFamily = strProp(rootOnly, ['fontFamily']);
  final fontFile = strProp(rootOnly, ['fontFile']);
  final monoFontFile = strProp(rootOnly, ['monoFontFile']);
  final backgroundImage = strProp(rootOnly, ['backgroundImage', 'wallpaper']);
  final backgroundOpacity = numProp(rootOnly, ['backgroundOpacity']);

  final jsonMap = <String, Object>{
    if (id != null && id.isNotEmpty) 'id': id,
    'name': name,
    if (author.isNotEmpty) 'author': author,
    'version': version,
    if (description.isNotEmpty) 'description': description,
    if (effectEnum.isNotEmpty) 'effect': effectEnum,
    'preferredBrightness': brightRaw,
    if (blurSigma != null) 'blurSigma': blurSigma,
    if (surfaceOpacity != null) 'surfaceOpacity': surfaceOpacity,
    if (borderRadius != null) 'borderRadius': borderRadius,
    if (borderWidth != null) 'borderWidth': borderWidth,
    if (borderOpacity != null) 'borderOpacity': borderOpacity,
    if (specularIntensity != null) 'specularIntensity': specularIntensity,
    if (ambientMotion != null) 'ambientMotion': ambientMotion,
    if (cardElevation != null) 'cardElevation': cardElevation,
    if (postDensity != null) 'postDensity': postDensity,
    if (floatingDock != null) 'floatingDock': floatingDock,
    if (fontFamily != null && fontFamily.isNotEmpty) 'fontFamily': fontFamily,
    if (fontFile != null && fontFile.isNotEmpty) 'fontFile': fontFile,
    if (monoFontFile != null && monoFontFile.isNotEmpty)
      'monoFontFile': monoFontFile,
    if (backgroundImage != null && backgroundImage.isNotEmpty)
      'backgroundImage': backgroundImage,
    if (backgroundOpacity != null) 'backgroundOpacity': backgroundOpacity,
    'light': lightPal.toJson(),
    'dark': darkPal.toJson(),
    if (geoJson.isNotEmpty) 'geometry': geoJson,
    if (typoJson.isNotEmpty) 'typography': typoJson,
    if (chromeJson.isNotEmpty) 'chrome': chromeJson,
    if (lensJson.isNotEmpty) 'lens': lensJson,
    if (interJson.isNotEmpty) 'interaction': interJson,
  };

  return AppThemePack.fromJson(
    jsonMap,
    fallbackId: fallbackId,
    sourceUrl: sourceUrl,
  );
}

ThemePalette _parseDartPalette(String src) {
  const colorExprPattern =
      r'(?:const\s+)?Color(?:\.[A-Za-z_]+)?\s*\([^)]*\)|'
      r'Colors\.[A-Za-z0-9_]+|'
      r"""'[^']+'|"[^"]+"|"""
      r'0[xX][0-9A-Fa-f]{6,8}';

  int? colorProp(String block, List<String> names) {
    for (final n in names) {
      final m = RegExp(
        '(?:^|[^A-Za-z0-9_])$n\\s*:\\s*($colorExprPattern)',
      ).firstMatch(block);
      if (m != null) {
        final parsed = _parseDartColorExpr(m.group(1)!);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  final cardBlock = _extractDartCallBlock(src, 'cardTheme');
  final appBarBlock = _extractDartCallBlock(src, 'appBarTheme');
  final navBlock = _extractDartCallBlock(src, 'navigationBarTheme');
  final schemeBlock = _extractDartCallBlock(src, 'colorScheme');

  final grads = <int>[];
  final gradListMatch = RegExp(
    r'(?:gradientColors|colors)\s*:\s*(?:const\s*)?\[([^\]]+)\]',
  ).firstMatch(src);
  if (gradListMatch != null) {
    for (final item in RegExp(
      colorExprPattern,
    ).allMatches(gradListMatch.group(1)!)) {
      final c = _parseDartColorExpr(item.group(0)!);
      if (c != null) grads.add(c);
    }
  }
  final angleMatch = RegExp(
    r'\bgradientAngle\s*:\s*([0-9]+(?:\.[0-9]+)?)',
  ).firstMatch(src);
  final angle =
      angleMatch != null
          ? (double.tryParse(angleMatch.group(1)!) ?? 135.0).clamp(0.0, 360.0)
          : 135.0;
  final gradTypeMatch = RegExp(
    r'\bgradientType\s*:\s*(?:ThemeGradientType\.([A-Za-z_]+)|'
    "'([^']+)'|"
    '"([^"]+)")',
  ).firstMatch(src);
  final gradType = _parseGradientType(
    gradTypeMatch?.group(1) ??
        gradTypeMatch?.group(2) ??
        gradTypeMatch?.group(3) ??
        '',
  );
  final patOpMatch = RegExp(
    r'\bpatternOpacity\s*:\s*([0-9]+(?:\.[0-9]+)?)',
  ).firstMatch(src);
  final patOp =
      patOpMatch != null
          ? (double.tryParse(patOpMatch.group(1)!) ?? 0.08).clamp(0.0, 1.0)
          : 0.08;

  return ThemePalette(
    seedColor:
        colorProp(src, ['seedColor', 'primaryColor', 'primary']) ??
        (schemeBlock != null
            ? colorProp(schemeBlock, ['seedColor', 'primary'])
            : null),
    background: colorProp(src, ['background', 'scaffoldBackgroundColor']),
    surface:
        colorProp(src, ['surface']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['surface']) : null),
    surfaceVariant: colorProp(src, ['surfaceVariant']),
    cardColor:
        colorProp(src, ['cardColor']) ??
        (cardBlock != null ? colorProp(cardBlock, ['color']) : null),
    appBarColor:
        colorProp(src, ['appBarColor']) ??
        (appBarBlock != null
            ? colorProp(appBarBlock, ['backgroundColor'])
            : null),
    appBarTextColor:
        colorProp(src, ['appBarTextColor']) ??
        (appBarBlock != null
            ? colorProp(appBarBlock, ['foregroundColor'])
            : null),
    dockColor:
        colorProp(src, ['dockColor']) ??
        (navBlock != null ? colorProp(navBlock, ['backgroundColor']) : null),
    dockActiveColor: colorProp(src, ['dockActiveColor']),
    dockInactiveColor: colorProp(src, ['dockInactiveColor']),
    dockIndicatorColor:
        colorProp(src, ['dockIndicatorColor']) ??
        (navBlock != null ? colorProp(navBlock, ['indicatorColor']) : null),
    accentColor:
        colorProp(src, ['accentColor', 'secondary']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['secondary']) : null),
    tertiaryColor:
        colorProp(src, ['tertiaryColor', 'tertiary']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['tertiary']) : null),
    borderColor: colorProp(src, ['borderColor']),
    dividerColor: colorProp(src, ['dividerColor']),
    textColor:
        colorProp(src, ['textColor', 'onSurface']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['onSurface']) : null),
    secondaryTextColor:
        colorProp(src, ['secondaryTextColor', 'onSurfaceVariant']) ??
        (schemeBlock != null
            ? colorProp(schemeBlock, ['onSurfaceVariant'])
            : null),
    hintColor: colorProp(src, ['hintColor']),
    linkColor: colorProp(src, ['linkColor']),
    errorColor:
        colorProp(src, ['errorColor', 'error']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['error']) : null),
    successColor: colorProp(src, ['successColor']),
    warningColor: colorProp(src, ['warningColor']),
    shadowColor: colorProp(src, ['shadowColor']),
    buttonBackground: colorProp(src, ['buttonBackground']),
    buttonTextColor: colorProp(src, ['buttonTextColor']),
    inputBackground: colorProp(src, ['inputBackground']),
    inputBorderColor: colorProp(src, ['inputBorderColor']),
    inputFocusedBorderColor: colorProp(src, ['inputFocusedBorderColor']),
    chipBackground: colorProp(src, ['chipBackground']),
    chipTextColor: colorProp(src, ['chipTextColor']),
    chipBorderColor: colorProp(src, ['chipBorderColor']),
    dialogBackground: colorProp(src, ['dialogBackground']),
    sheetBackground: colorProp(src, ['sheetBackground']),
    snackBarBackground: colorProp(src, ['snackBarBackground']),
    snackBarTextColor: colorProp(src, ['snackBarTextColor']),
    quoteBackground: colorProp(src, ['quoteBackground']),
    quoteBorderColor: colorProp(src, ['quoteBorderColor']),
    quoteTextColor: colorProp(src, ['quoteTextColor']),
    codeBackground: colorProp(src, ['codeBackground']),
    codeBorderColor: colorProp(src, ['codeBorderColor']),
    codeTextColor: colorProp(src, ['codeTextColor']),
    spoilerBackground: colorProp(src, ['spoilerBackground']),
    spoilerBorderColor: colorProp(src, ['spoilerBorderColor']),
    spoilerHeaderColor: colorProp(src, ['spoilerHeaderColor']),
    badgeBackground: colorProp(src, ['badgeBackground']),
    badgeTextColor: colorProp(src, ['badgeTextColor']),
    patternColor: colorProp(src, ['patternColor']),
    patternOpacity: patOp,
    gradientColors: grads,
    gradientAngle: angle,
    gradientType: gradType,
  );
}

int? _parseDartColorExpr(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;

  final hexCall = RegExp(
    r'Color\s*\(\s*0[xX]([0-9A-Fa-f]{6,8})\s*\)',
  ).firstMatch(s);
  if (hexCall != null) return parseThemeColor(hexCall.group(1));

  final argb = RegExp(
    r'Color\.fromARGB\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)',
  ).firstMatch(s);
  if (argb != null) {
    final a = int.parse(argb.group(1)!).clamp(0, 255);
    final r = int.parse(argb.group(2)!).clamp(0, 255);
    final g = int.parse(argb.group(3)!).clamp(0, 255);
    final b = int.parse(argb.group(4)!).clamp(0, 255);
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  final rgbo = RegExp(
    r'Color\.fromRGBO\s*\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([0-9.]+)\s*\)',
  ).firstMatch(s);
  if (rgbo != null) {
    final r = int.parse(rgbo.group(1)!).clamp(0, 255);
    final g = int.parse(rgbo.group(2)!).clamp(0, 255);
    final b = int.parse(rgbo.group(3)!).clamp(0, 255);
    final o = (double.tryParse(rgbo.group(4)!) ?? 1.0).clamp(0.0, 1.0);
    final a = (o * 255).round().clamp(0, 255);
    return (a << 24) | (r << 16) | (g << 8) | b;
  }

  final named = RegExp(r'Colors\.([a-zA-Z0-9_]+)').firstMatch(s);
  if (named != null) {
    final c = _flutterNamedColors[named.group(1)!];
    if (c != null) return c;
  }

  final unquoted = s.replaceAll("'", '').replaceAll('"', '');
  return parseThemeColor(unquoted);
}

const Map<String, int> _flutterNamedColors = {
  'transparent': 0x00000000,
  'black': 0xFF000000,
  'black87': 0xDD000000,
  'black54': 0x8A000000,
  'white': 0xFFFFFFFF,
  'white70': 0xB3FFFFFF,
  'indigo': 0xFF3F51B5,
  'indigoAccent': 0xFF536DFE,
  'blue': 0xFF2196F3,
  'blueAccent': 0xFF448AFF,
  'lightBlue': 0xFF03A9F4,
  'cyan': 0xFF00BCD4,
  'teal': 0xFF009688,
  'green': 0xFF4CAF50,
  'lightGreen': 0xFF8BC34A,
  'lime': 0xFFCDDC39,
  'yellow': 0xFFFFEB3B,
  'amber': 0xFFFFC107,
  'orange': 0xFFFF9800,
  'deepOrange': 0xFFFF5722,
  'red': 0xFFF44336,
  'pink': 0xFFE91E63,
  'purple': 0xFF9C27B0,
  'deepPurple': 0xFF673AB7,
  'brown': 0xFF795548,
  'grey': 0xFF9E9E9E,
  'blueGrey': 0xFF607D8B,
};

String? _extractDartCallBlock(String src, String label) {
  final m = RegExp(
    '(?:^|[^A-Za-z0-9_])$label\\s*:\\s*(?:const\\s+)?[A-Za-z_][A-Za-z0-9_.]*\\s*\\(',
  ).firstMatch(src);
  if (m == null) return null;
  return _sliceBalancedParens(src, m.end - 1);
}

String? _extractDartVarBlock(String src, String varName) {
  final m = RegExp(
    '\\b$varName\\s*=\\s*(?:const\\s+)?[A-Za-z_][A-Za-z0-9_.]*\\s*\\(',
  ).firstMatch(src);
  if (m == null) return null;
  return _sliceBalancedParens(src, m.end - 1);
}

String? _sliceBalancedParens(String src, int openIdx) {
  if (openIdx < 0 || openIdx >= src.length || src[openIdx] != '(') return null;
  var depth = 0;
  String? quote;
  for (var i = openIdx; i < src.length; i++) {
    final ch = src[i];
    if (quote != null) {
      if (ch == '\\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
    } else if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      depth--;
      if (depth == 0) return src.substring(openIdx, i + 1);
    }
  }
  return null;
}

String _stripDartComments(String src) {
  final out = StringBuffer();
  String? quote;
  for (var i = 0; i < src.length; i++) {
    final ch = src[i];
    if (quote != null) {
      out.write(ch);
      if (ch == '\\' && i + 1 < src.length) {
        out.write(src[++i]);
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
      out.write(ch);
    } else if (ch == '/' && i + 1 < src.length && src[i + 1] == '/') {
      i += 2;
      while (i < src.length && src[i] != '\n') {
        i++;
      }
      if (i < src.length) out.write('\n');
    } else if (ch == '/' && i + 1 < src.length && src[i + 1] == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i++;
    } else {
      out.write(ch);
    }
  }
  return out.toString();
}

// ------------------------------------------------------------------ утилиты

ThemeEffect _parseEffect(String raw) => switch (raw
    .toLowerCase()
    .replaceAll('_', '')
    .replaceAll('-', '')) {
  'liquidglass' || 'glass' || 'glassmorphism' => ThemeEffect.liquidGlass,
  'amoled' || 'oled' => ThemeEffect.amoled,
  'minimal' || 'flat' => ThemeEffect.minimal,
  'brutalist' || 'neobrutalism' || 'neobrutalist' => ThemeEffect.brutalist,
  'neomorphic' || 'neumorphic' || 'softui' => ThemeEffect.neomorphic,
  'retro' || 'crt' || 'pixel' => ThemeEffect.retro,
  _ => ThemeEffect.none,
};

ThemePatternType _parsePatternType(String raw) => switch (raw
    .toLowerCase()
    .replaceAll('_', '')) {
  'dots' || 'dot' => ThemePatternType.dots,
  'grid' => ThemePatternType.grid,
  'diagonal' || 'stripes' => ThemePatternType.diagonal,
  'crosshatch' || 'cross' => ThemePatternType.crosshatch,
  'scanlines' || 'crt' => ThemePatternType.scanlines,
  _ => ThemePatternType.none,
};

ThemeGradientType _parseGradientType(String raw) => switch (raw.toLowerCase()) {
  'radial' => ThemeGradientType.radial,
  'sweep' || 'conic' => ThemeGradientType.sweep,
  _ => ThemeGradientType.linear,
};

ThemeDockIndicator _parseDockIndicator(String raw) => switch (raw
    .toLowerCase()) {
  'line' || 'bar' => ThemeDockIndicator.line,
  'dot' => ThemeDockIndicator.dot,
  'glow' => ThemeDockIndicator.glow,
  'none' => ThemeDockIndicator.none,
  _ => ThemeDockIndicator.pill,
};

ThemePageTransition _parsePageTransition(String raw) => switch (raw
    .toLowerCase()) {
  'fade' => ThemePageTransition.fade,
  'slide' => ThemePageTransition.slide,
  'zoom' => ThemePageTransition.zoom,
  'none' || 'instant' => ThemePageTransition.none,
  _ => ThemePageTransition.system,
};

ThemeMotionCurve _parseMotionCurve(String raw) => switch (raw.toLowerCase()) {
  'standard' || 'smooth' => ThemeMotionCurve.standard,
  'snappy' || 'fast' => ThemeMotionCurve.snappy,
  'linear' => ThemeMotionCurve.linear,
  _ => ThemeMotionCurve.spring,
};

ThemeButtonFeedback _parseButtonFeedback(String raw) => switch (raw
    .toLowerCase()) {
  'bounce' => ThemeButtonFeedback.bounce,
  'glow' => ThemeButtonFeedback.glow,
  'lift' => ThemeButtonFeedback.lift,
  'wiggle' => ThemeButtonFeedback.wiggle,
  'ripple' => ThemeButtonFeedback.ripple,
  'none' => ThemeButtonFeedback.none,
  _ => ThemeButtonFeedback.scale,
};

ThemeNeighborReaction _parseNeighborReaction(String raw) => switch (raw
    .toLowerCase()) {
  'repel' || 'push' => ThemeNeighborReaction.repel,
  'magnetic' || 'attract' => ThemeNeighborReaction.magnetic,
  'dim' || 'focus' => ThemeNeighborReaction.dim,
  'wave' => ThemeNeighborReaction.wave,
  _ => ThemeNeighborReaction.none,
};

ThemeDockMorph _parseDockMorph(String raw) => switch (raw.toLowerCase()) {
  'stretch' || 'liquid' => ThemeDockMorph.stretch,
  'fade' => ThemeDockMorph.fade,
  'pop' => ThemeDockMorph.pop,
  _ => ThemeDockMorph.slide,
};

ThemeListEntrance _parseListEntrance(String raw) => switch (raw
    .toLowerCase()
    .replaceAll('_', '')) {
  'fade' => ThemeListEntrance.fade,
  'slideup' || 'slide' => ThemeListEntrance.slideUp,
  'scale' => ThemeListEntrance.scale,
  'staggerwave' || 'wave' || 'stagger' => ThemeListEntrance.staggerWave,
  _ => ThemeListEntrance.none,
};

ThemeTabTransition _parseTabTransition(String raw) => switch (raw
    .toLowerCase()
    .replaceAll('_', '')) {
  'fade' => ThemeTabTransition.fade,
  'slide' => ThemeTabTransition.slide,
  'scalefade' || 'scale' => ThemeTabTransition.scaleFade,
  _ => ThemeTabTransition.none,
};

ThemeHapticStyle _parseHapticStyle(String raw) => switch (raw.toLowerCase()) {
  'light' => ThemeHapticStyle.light,
  'medium' => ThemeHapticStyle.medium,
  'heavy' => ThemeHapticStyle.heavy,
  'selection' => ThemeHapticStyle.selection,
  _ => ThemeHapticStyle.none,
};

/// Разбирает цвет из `int` (ARGB) или строки `#RGB` / `#RRGGBB` / `#AARRGGBB`.
int? parseThemeColor(Object? v) {
  if (v is int) {
    if (v >= 0 && v <= 0xFFFFFF) return 0xFF000000 | v;
    if (v >= 0 && v <= 0xFFFFFFFF) return v;
    return null;
  }
  if (v is! String) return null;
  var s = v.trim();
  if (s.startsWith('#')) s = s.substring(1);
  if (s.startsWith('0x') || s.startsWith('0X')) s = s.substring(2);
  if (s.length == 3) {
    s = '${s[0]}${s[0]}${s[1]}${s[1]}${s[2]}${s[2]}';
  }
  if (s.length == 6) {
    final n = int.tryParse(s, radix: 16);
    return n == null ? null : (0xFF000000 | n);
  }
  if (s.length == 8) {
    return int.tryParse(s, radix: 16);
  }
  return null;
}

String _argbToHex(int argb) =>
    '#${(argb & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')}';

String _str(Object? v) => v is String ? v : '';

String? _nonEmpty(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

double _dbl(Object? v, double def, double min, double max) {
  if (v is num) return v.toDouble().clamp(min, max);
  if (v is String) {
    final p = double.tryParse(v);
    if (p != null) return p.clamp(min, max);
  }
  return def;
}

double? _optDbl(Object? v, double min, double max) {
  if (v is num) return v.toDouble().clamp(min, max);
  if (v is String) {
    final p = double.tryParse(v);
    if (p != null) return p.clamp(min, max);
  }
  return null;
}

String _sanitizeThemeId(String raw) {
  final cleaned = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty
      ? 'theme_${DateTime.now().millisecondsSinceEpoch}'
      : cleaned;
}
