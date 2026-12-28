import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Система пользовательских тем оформления для клиента 4PDA:
/// - JSON-манифест `theme.json` (палитры для светлой/тёмной темы, радиусы,
///   эффект Liquid Glass / размытие, прозрачность, плавающий док, шрифт, обои);
/// - встроенные пресеты (включая Liquid Glass, AMOLED Black, Sakura Glass и др.);
/// - чистый Dart-распаковщик `.zip`-архивов (поддержка Store и Deflate + Central
///   Directory, работает с GitHub-архивами и архивами из Rust/CLI без внешних библиотек);
/// - резолвер ссылок на GitHub-репозитории, прямые `.zip` и `theme.json`.

enum ThemeEffect { none, liquidGlass, amoled, minimal }

/// Палитра цветов (все значения опциональны; ARGB int, либо `#RRGGBB`/`#AARRGGBB` в JSON).
class ThemePalette {
  const ThemePalette({
    this.seedColor,
    this.background,
    this.surface,
    this.cardColor,
    this.appBarColor,
    this.dockColor,
    this.accentColor,
    this.borderColor,
    this.textColor,
    this.secondaryTextColor,
    this.gradientColors = const [],
    this.gradientAngle = 135.0,
  });

  final int? seedColor;
  final int? background;
  final int? surface;
  final int? cardColor;
  final int? appBarColor;
  final int? dockColor;
  final int? accentColor;
  final int? borderColor;
  final int? textColor;
  final int? secondaryTextColor;
  final List<int> gradientColors;
  final double gradientAngle;

  ThemePalette copyWith({
    int? seedColor,
    int? background,
    int? surface,
    int? cardColor,
    int? appBarColor,
    int? dockColor,
    int? accentColor,
    int? borderColor,
    int? textColor,
    int? secondaryTextColor,
    List<int>? gradientColors,
    double? gradientAngle,
  }) => ThemePalette(
    seedColor: seedColor ?? this.seedColor,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    cardColor: cardColor ?? this.cardColor,
    appBarColor: appBarColor ?? this.appBarColor,
    dockColor: dockColor ?? this.dockColor,
    accentColor: accentColor ?? this.accentColor,
    borderColor: borderColor ?? this.borderColor,
    textColor: textColor ?? this.textColor,
    secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
    gradientColors: gradientColors ?? this.gradientColors,
    gradientAngle: gradientAngle ?? this.gradientAngle,
  );

  Map<String, Object> toJson() => {
    if (seedColor != null) 'seedColor': _argbToHex(seedColor!),
    if (background != null) 'background': _argbToHex(background!),
    if (surface != null) 'surface': _argbToHex(surface!),
    if (cardColor != null) 'cardColor': _argbToHex(cardColor!),
    if (appBarColor != null) 'appBarColor': _argbToHex(appBarColor!),
    if (dockColor != null) 'dockColor': _argbToHex(dockColor!),
    if (accentColor != null) 'accentColor': _argbToHex(accentColor!),
    if (borderColor != null) 'borderColor': _argbToHex(borderColor!),
    if (textColor != null) 'textColor': _argbToHex(textColor!),
    if (secondaryTextColor != null)
      'secondaryTextColor': _argbToHex(secondaryTextColor!),
    if (gradientColors.isNotEmpty)
      'gradientColors': [for (final c in gradientColors) _argbToHex(c)],
    if (gradientAngle != 135.0) 'gradientAngle': gradientAngle,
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
      cardColor: parseThemeColor(j['cardColor'] ?? j['card']),
      appBarColor: parseThemeColor(j['appBarColor'] ?? j['appBar']),
      dockColor: parseThemeColor(j['dockColor'] ?? j['dock']),
      accentColor: parseThemeColor(j['accentColor'] ?? j['accent']),
      borderColor: parseThemeColor(j['borderColor'] ?? j['border']),
      textColor: parseThemeColor(j['textColor'] ?? j['text']),
      secondaryTextColor: parseThemeColor(
        j['secondaryTextColor'] ?? j['secondaryText'],
      ),
      gradientColors: grads,
      gradientAngle: _dbl(j['gradientAngle'], 135.0, 0, 360),
    );
  }
}

/// Полное описание темы оформления (`theme.json` внутри `.zip` или по URL).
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
    this.backgroundImage,
    this.backgroundOpacity = 0.35,
    this.light = const ThemePalette(),
    this.dark = const ThemePalette(),
  });

  static const int schemaVersion = 1;

  final String id, name, author, version, description, sourceUrl;
  final bool builtIn;
  final ThemeEffect effect;

  /// `'system'`, `'light'` или `'dark'`.
  final String preferredBrightness;

  /// Сила размытия (BackdropFilter) для Liquid Glass, `0..32`.
  final double blurSigma;

  /// Прозрачность карточек и поверхностей (`0.12..1.0`).
  final double surfaceOpacity;

  /// Скругление углов карточек и панелей (`0..28`).
  final double borderRadius;

  /// Толщина обводки карточек (`0..3`).
  final double borderWidth;

  /// Непрозрачность обводки (`0..1`).
  final double borderOpacity;

  /// Интенсивность направленного блика граней Liquid Glass (`0..1`).
  final double specularIntensity;

  /// Мягкое движение световых пятен под матовым стеклом (отключается при
  /// reduced motion).
  final bool ambientMotion;

  /// Тень карточек (`0..12`).
  final double cardElevation;

  /// Плотность интерфейса (`0.75..1.35`).
  final double postDensity;

  /// Плавающая закруглённая панель навигации (особенно эффектна с Liquid Glass).
  final bool floatingDock;

  final String? fontFamily;
  final String? fontFile;
  final String? backgroundImage;
  final double backgroundOpacity;
  final ThemePalette light;
  final ThemePalette dark;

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
    String? backgroundImage,
    double? backgroundOpacity,
    ThemePalette? light,
    ThemePalette? dark,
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
    backgroundImage: backgroundImage ?? this.backgroundImage,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    light: light ?? this.light,
    dark: dark ?? this.dark,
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
    if (backgroundImage != null && backgroundImage!.isNotEmpty)
      'backgroundImage': backgroundImage!,
    'backgroundOpacity': backgroundOpacity,
    'light': light.toJson(),
    'dark': dark.toJson(),
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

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

    final effectRaw = _str(raw['effect']).toLowerCase().replaceAll('_', '');
    final effect = switch (effectRaw) {
      'liquidglass' || 'glass' || 'glassmorphism' => ThemeEffect.liquidGlass,
      'amoled' || 'oled' => ThemeEffect.amoled,
      'minimal' || 'flat' => ThemeEffect.minimal,
      _ => ThemeEffect.none,
    };

    // Если автор указал цвета прямо в корне (без разделения на light/dark),
    // подхватываем их как базу для обеих палитр.
    final rootPalette = ThemePalette.fromJson(raw);
    final light =
        raw['light'] is Map ? ThemePalette.fromJson(raw['light']) : rootPalette;
    final dark =
        raw['dark'] is Map ? ThemePalette.fromJson(raw['dark']) : rootPalette;

    final isGlass = effect == ThemeEffect.liquidGlass;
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
        isGlass ? 20.0 : 14.0,
        0,
        28,
      ),
      borderWidth: _dbl(raw['borderWidth'], isGlass ? 1.1 : 0.0, 0, 3),
      borderOpacity: _dbl(raw['borderOpacity'], isGlass ? 0.35 : 0.25, 0, 1),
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
        isGlass ? 0.0 : 1.0,
        0,
        12,
      ),
      postDensity: _dbl(raw['postDensity'] ?? raw['density'], 1.0, 0.75, 1.35),
      floatingDock:
          raw['floatingDock'] is bool ? raw['floatingDock'] as bool : isGlass,
      fontFamily: _nonEmpty(raw['fontFamily']),
      fontFile: _nonEmpty(raw['fontFile']),
      backgroundImage: _nonEmpty(raw['backgroundImage'] ?? raw['wallpaper']),
      backgroundOpacity: _dbl(raw['backgroundOpacity'], 0.35, 0.05, 1.0),
      light: light,
      dark: dark,
    );
  }
}

/// Встроенные темы оформления (включая Liquid Glass и AMOLED Black).
const List<AppThemePack> builtInThemePacks = [
  AppThemePack(
    id: 'default_indigo',
    name: '4PDA Indigo',
    author: 'Built-in',
    description: 'Стандартная тема Material 3 в фирменном цвете Indigo',
    builtIn: true,
    effect: ThemeEffect.none,
    borderRadius: 14,
    light: ThemePalette(seedColor: 0xFF4355B9),
    dark: ThemePalette(seedColor: 0xFF4355B9),
  ),
  AppThemePack(
    id: 'liquid_glass',
    name: 'Liquid Glass',
    author: 'Built-in',
    description:
        'Полупрозрачное жидкое стекло с размытием BackdropFilter, направленным бликом граней, живым фоном и плавающей капсулой дока',
    builtIn: true,
    effect: ThemeEffect.liquidGlass,
    blurSigma: 22,
    surfaceOpacity: 0.26,
    borderRadius: 22,
    borderWidth: 1.1,
    borderOpacity: 0.42,
    specularIntensity: 0.78,
    ambientMotion: true,
    cardElevation: 0,
    floatingDock: true,
    light: ThemePalette(
      seedColor: 0xFF3A6DF0,
      cardColor: 0xFFFFFFFF,
      appBarColor: 0xFFFFFFFF,
      dockColor: 0xFFFFFFFF,
      borderColor: 0xFFFFFFFF,
      gradientColors: [0xFFE3EEFF, 0xFFF3E7FF, 0xFFD9F3FF],
      gradientAngle: 135,
    ),
    dark: ThemePalette(
      seedColor: 0xFF6EA8FF,
      background: 0xFF0A0F1F,
      cardColor: 0xFF1A2540,
      appBarColor: 0xFF131D36,
      dockColor: 0xFF182442,
      borderColor: 0xFF9AC7FF,
      gradientColors: [0xFF090D1C, 0xFF132042, 0xFF1F163B, 0xFF0A1D2E],
      gradientAngle: 140,
    ),
  ),
  AppThemePack(
    id: 'frosted_obsidian',
    name: 'Frosted Obsidian',
    author: 'Built-in',
    description:
        'Тёмное дымчатое стекло с тонким зеркальным кантом, плавающей капсулой и контрастной читаемостью',
    builtIn: true,
    effect: ThemeEffect.liquidGlass,
    preferredBrightness: 'dark',
    blurSigma: 24,
    surfaceOpacity: 0.34,
    borderRadius: 20,
    borderWidth: 1.0,
    borderOpacity: 0.32,
    specularIntensity: 0.72,
    ambientMotion: true,
    cardElevation: 0,
    floatingDock: true,
    light: ThemePalette(
      seedColor: 0xFF334155,
      cardColor: 0xFFFFFFFF,
      appBarColor: 0xFFFFFFFF,
      dockColor: 0xFFFFFFFF,
      borderColor: 0xFFFFFFFF,
      gradientColors: [0xFFE9EDF5, 0xFFF4F6FA, 0xFFE2E8F0],
      gradientAngle: 135,
    ),
    dark: ThemePalette(
      seedColor: 0xFF93C5FD,
      background: 0xFF070709,
      cardColor: 0xFF18191D,
      appBarColor: 0xFF121317,
      dockColor: 0xFF16171C,
      borderColor: 0xFFD4D8E2,
      gradientColors: [0xFF060608, 0xFF12141C, 0xFF1B1722, 0xFF0A0C12],
      gradientAngle: 145,
    ),
  ),
  AppThemePack(
    id: 'amoled_black',
    name: 'AMOLED Black',
    author: 'Built-in',
    description:
        'Глубокий чёрный фон #000000 для OLED-экранов с контрастной тонкой обводкой',
    builtIn: true,
    effect: ThemeEffect.amoled,
    preferredBrightness: 'dark',
    borderRadius: 14,
    borderWidth: 0.8,
    borderOpacity: 0.22,
    cardElevation: 0,
    light: ThemePalette(seedColor: 0xFF536DFE),
    dark: ThemePalette(
      seedColor: 0xFF6C8CFF,
      background: 0xFF000000,
      surface: 0xFF000000,
      cardColor: 0xFF0C0E14,
      appBarColor: 0xFF000000,
      dockColor: 0xFF080A0F,
      borderColor: 0xFF3D4B70,
    ),
  ),
  AppThemePack(
    id: 'sakura_glass',
    name: 'Sakura Glass',
    author: 'Built-in',
    description: 'Тёплое розово-персиковое жидкое стекло с мягким градиентом',
    builtIn: true,
    effect: ThemeEffect.liquidGlass,
    blurSigma: 18,
    surfaceOpacity: 0.28,
    borderRadius: 24,
    borderWidth: 1.0,
    borderOpacity: 0.42,
    specularIntensity: 0.74,
    ambientMotion: true,
    cardElevation: 0,
    floatingDock: true,
    light: ThemePalette(
      seedColor: 0xFFD84B84,
      cardColor: 0xFFFFF8FA,
      appBarColor: 0xFFFFF5F8,
      dockColor: 0xFFFFF8FA,
      borderColor: 0xFFFFFFFF,
      gradientColors: [0xFFFFE5EE, 0xFFFFF0E1, 0xFFFCE2FF],
      gradientAngle: 125,
    ),
    dark: ThemePalette(
      seedColor: 0xFFFF82B2,
      background: 0xFF1A0D16,
      cardColor: 0xFF331829,
      appBarColor: 0xFF281220,
      dockColor: 0xFF301627,
      borderColor: 0xFFFFB2D0,
      gradientColors: [0xFF190B16, 0xFF321329, 0xFF23102B],
      gradientAngle: 135,
    ),
  ),
  AppThemePack(
    id: 'nord_frost',
    name: 'Nord Frost',
    author: 'Built-in',
    description:
        'Спокойная скандинавская палитра Nord с холодными синими оттенками',
    builtIn: true,
    effect: ThemeEffect.minimal,
    borderRadius: 12,
    borderWidth: 0.8,
    borderOpacity: 0.25,
    cardElevation: 0,
    light: ThemePalette(
      seedColor: 0xFF5E81AC,
      background: 0xFFECEFF4,
      surface: 0xFFE5E9F0,
      cardColor: 0xFFF8FAFC,
      appBarColor: 0xFFE5E9F0,
      borderColor: 0xFFD8DEE9,
    ),
    dark: ThemePalette(
      seedColor: 0xFF88C0D0,
      background: 0xFF2E3440,
      surface: 0xFF3B4252,
      cardColor: 0xFF3B4252,
      appBarColor: 0xFF2E3440,
      dockColor: 0xFF2E3440,
      borderColor: 0xFF4C566A,
    ),
  ),
  AppThemePack(
    id: 'emerald_terminal',
    name: 'Emerald Terminal',
    author: 'Built-in',
    description:
        'Тёмная техническая тема с изумрудными акцентами и чёткими гранями',
    builtIn: true,
    effect: ThemeEffect.minimal,
    preferredBrightness: 'dark',
    borderRadius: 8,
    borderWidth: 1.0,
    borderOpacity: 0.35,
    cardElevation: 0,
    light: ThemePalette(seedColor: 0xFF00796B),
    dark: ThemePalette(
      seedColor: 0xFF00E676,
      background: 0xFF07110D,
      surface: 0xFF0C1B15,
      cardColor: 0xFF0E2018,
      appBarColor: 0xFF07110D,
      dockColor: 0xFF091610,
      borderColor: 0xFF1F5A40,
    ),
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
  });

  final AppThemePack pack;
  final Uint8List? backgroundBytes;
  final String? backgroundExt;
  final Uint8List? fontBytes;
  final String? fontExt;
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
  // Ищем End of Central Directory (`PK\x05\x06`) с конца файла.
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

    // Пропускаем директории, скрытые метаданные macOS и пути с traversal (`../`).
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

/// Разбирает `.zip`-архив темы: находит `theme.json` (в корне или во вложенной
/// папке, как у GitHub), опциональные обои (`backgroundImage`) и шрифт (`fontFile`).
ExtractedThemeArchive parseThemeZip(
  Uint8List zipBytes, {
  String? sourceUrl,
  String? fallbackId,
}) {
  final files = extractZipEntries(zipBytes);
  if (files.isEmpty) {
    throw const FormatException('ZIP-архив пуст');
  }

  // Находим `theme.json` (или единственный `.json` манифест темы).
  String? manifestPath;
  for (final k in files.keys) {
    final base = k.split('/').last.toLowerCase();
    if (base == 'theme.json') {
      manifestPath = k;
      break;
    }
  }
  manifestPath ??=
      files.keys.where((k) => k.toLowerCase().endsWith('.json')).firstOrNull;
  if (manifestPath == null) {
    throw const FormatException('В ZIP-архиве не найден файл theme.json');
  }

  final prefix =
      manifestPath.contains('/')
          ? manifestPath.substring(0, manifestPath.lastIndexOf('/') + 1)
          : '';
  final jsonStr = utf8.decode(files[manifestPath]!, allowMalformed: false);
  final pack = AppThemePack.fromJson(
    jsonDecode(jsonStr),
    fallbackId: fallbackId,
    sourceUrl: sourceUrl,
  );

  Uint8List? findAsset(String? relPath, List<String> exts) {
    if (relPath != null && relPath.isNotEmpty && !relPath.startsWith('http')) {
      final norm = relPath
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'^/+'), '');
      for (final candidate in ['$prefix$norm', norm]) {
        if (files.containsKey(candidate)) return files[candidate];
      }
      final lowTarget = norm.toLowerCase();
      for (final e in files.entries) {
        if (e.key.toLowerCase().endsWith(lowTarget)) return e.value;
      }
    }
    for (final e in files.entries) {
      final low = e.key.toLowerCase();
      if (exts.any(low.endsWith)) return e.value;
    }
    return null;
  }

  String? findExt(String? relPath, List<String> exts) {
    if (relPath != null && relPath.contains('.')) {
      return relPath.split('.').last.toLowerCase();
    }
    for (final k in files.keys) {
      final low = k.toLowerCase();
      for (final ext in exts) {
        if (low.endsWith(ext)) return ext.substring(1);
      }
    }
    return null;
  }

  const imgExts = ['.png', '.jpg', '.jpeg', '.webp'];
  const fontExts = ['.ttf', '.otf'];
  final bgBytes =
      (pack.backgroundImage != null && pack.backgroundImage!.startsWith('http'))
          ? null
          : findAsset(pack.backgroundImage, imgExts);
  final fontBytes = findAsset(pack.fontFile, fontExts);

  return ExtractedThemeArchive(
    pack: pack,
    backgroundBytes: bgBytes,
    backgroundExt:
        bgBytes != null
            ? (findExt(pack.backgroundImage, imgExts) ?? 'png')
            : null,
    fontBytes: fontBytes,
    fontExt:
        fontBytes != null ? (findExt(pack.fontFile, fontExts) ?? 'ttf') : null,
  );
}

/// Превращает ссылку пользователя (GitHub-репозиторий, blob-файл, прямой `.zip`
/// или `theme.json`) в упорядоченный список URL-кандидатов для скачивания.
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

  // 1. GitHub blob URL: `https://github.com/user/repo/blob/branch/path/to/file`
  if (host == 'github.com' && segs.length >= 5 && segs[2] == 'blob') {
    final raw =
        'https://raw.githubusercontent.com/${segs[0]}/${segs[1]}/${segs.sublist(3).join('/')}';
    return [raw];
  }

  // 2. GitHub repo URL: `https://github.com/user/repo` (или `/tree/branch`)
  if (host == 'github.com' &&
      (segs.length == 2 || (segs.length >= 4 && segs[2] == 'tree'))) {
    final user = segs[0];
    final repo = segs[1].replaceFirst(RegExp(r'\.git$'), '');
    if (segs.length >= 4 && segs[2] == 'tree') {
      final branch = segs[3];
      return [
        'https://github.com/$user/$repo/archive/refs/heads/$branch.zip',
        'https://raw.githubusercontent.com/$user/$repo/$branch/theme.json',
      ];
    }
    return [
      'https://github.com/$user/$repo/archive/refs/heads/main.zip',
      'https://github.com/$user/$repo/archive/refs/heads/master.zip',
      'https://raw.githubusercontent.com/$user/$repo/main/theme.json',
      'https://raw.githubusercontent.com/$user/$repo/master/theme.json',
    ];
  }

  // 3. Прямая ссылка на `.zip`, `.json` или произвольный URL сайта
  return [uri.toString()];
}

// ------------------------------------------------------------------ утилиты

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

String _sanitizeThemeId(String raw) {
  final cleaned = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty
      ? 'theme_${DateTime.now().millisecondsSinceEpoch}'
      : cleaned;
}
