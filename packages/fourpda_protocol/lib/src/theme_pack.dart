import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Система пользовательских тем оформления для клиента 4PDA:
/// - JSON-манифест `theme.json` (палитры для светлой/тёмной темы, радиусы,
///   эффект Liquid Glass / размытие, прозрачность, плавающий док, шрифт, обои);
/// - стандартная тема по умолчанию Material You (`default_indigo`); все
///   остальные темы (включая Liquid Glass) импортируются пользователем;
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

  /// Экспортирует тему в виде читаемого Flutter/Dart-файла (`theme.dart`),
  /// который можно редактировать как обычный Flutter-код и импортировать обратно
  /// в клиент напрямую, через `.zip` или по ссылке на GitHub.
  String toFlutterDart() {
    String q(String s) =>
        "'${s.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll('\n', '\\n')}'";
    String c(int argb) =>
        'Color(0x${(argb & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0')})';

    String fmtPalette(ThemePalette p) {
      final lines = <String>[
        if (p.seedColor != null) '    seedColor: ${c(p.seedColor!)},',
        if (p.background != null) '    background: ${c(p.background!)},',
        if (p.surface != null) '    surface: ${c(p.surface!)},',
        if (p.cardColor != null) '    cardColor: ${c(p.cardColor!)},',
        if (p.appBarColor != null) '    appBarColor: ${c(p.appBarColor!)},',
        if (p.dockColor != null) '    dockColor: ${c(p.dockColor!)},',
        if (p.accentColor != null) '    accentColor: ${c(p.accentColor!)},',
        if (p.borderColor != null) '    borderColor: ${c(p.borderColor!)},',
        if (p.textColor != null) '    textColor: ${c(p.textColor!)},',
        if (p.secondaryTextColor != null)
          '    secondaryTextColor: ${c(p.secondaryTextColor!)},',
        if (p.gradientColors.isNotEmpty)
          '    gradientColors: [${p.gradientColors.map(c).join(', ')}],',
        if (p.gradientAngle != 135.0) '    gradientAngle: ${p.gradientAngle},',
      ];
      if (lines.isEmpty) return 'ThemePalette()';
      return 'ThemePalette(\n${lines.join('\n')}\n  )';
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
    if (backgroundImage != null && backgroundImage!.isNotEmpty) {
      b.writeln('  backgroundImage: ${q(backgroundImage!)},');
      b.writeln('  backgroundOpacity: $backgroundOpacity,');
    }
    b
      ..writeln('  light: ${fmtPalette(light)},')
      ..writeln('  dark: ${fmtPalette(dark)},')
      ..writeln(');');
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

/// Базовая тема по умолчанию (стандартный Material You из первых версий).
/// Все остальные темы (Liquid Glass, AMOLED и т.д.) являются пользовательскими
/// и импортируются из `.zip`, GitHub или `theme.json`.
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

  // Находим `theme.json` или `theme.dart` (либо любой `.json` / `.dart` манифест темы).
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

  // 3. Прямая ссылка на `.zip`, `.json` или произвольный URL сайта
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

/// Разбирает тему, написанную на Flutter / Dart (`theme.dart`):
/// поддерживает `FourpdaTheme(...)`, `AppThemePack(...)`, `ThemeData(...)`,
/// `ColorScheme(...)`, `CardThemeData(...)`, `AppBarTheme(...)`,
/// `NavigationBarThemeData(...)`, `Color(0xFF...)`, `Color.fromARGB(...)`,
/// `Color.fromRGBO(...)`, `Colors.*`, `LinearGradient(colors: [...])`,
/// `BorderRadius.circular(...)` и `ThemeEffect.*`.
AppThemePack parseFlutterThemeSource(
  String source, {
  String? fallbackId,
  String? sourceUrl,
}) {
  final clean = _stripDartComments(source);
  final looksLikeDart = RegExp(
    r'\b(?:FourpdaTheme|AppThemePack|ThemeData|ColorScheme|ThemePalette|Color\s*\(|Colors\.)',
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

  // Корневой фрагмент без вложенных `light:`/`dark:`, чтобы не путать общие поля.
  var rootOnly = clean;
  if (lightBlock != null) rootOnly = rootOnly.replaceFirst(lightBlock, '');
  if (darkBlock != null) rootOnly = rootOnly.replaceFirst(darkBlock, '');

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
        r'(?:(?:const\s+)?BorderRadius\.circular\s*\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)|'
        r'([0-9]+(?:\.[0-9]+)?))',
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

  // Эффект: `effect: ThemeEffect.liquidGlass` или `effect: 'liquidGlass'`
  final effectEnum =
      RegExp(
        r'\beffect\s*:\s*ThemeEffect\.([A-Za-z_][A-Za-z0-9_]*)',
      ).firstMatch(rootOnly)?.group(1) ??
      strProp(rootOnly, ['effect']) ??
      '';

  // Яркость: `preferredBrightness: 'dark'` или `brightness: Brightness.dark`
  final brightRaw =
      strProp(rootOnly, ['preferredBrightness']) ??
      RegExp(
        r'\bbrightness\s*:\s*Brightness\.(light|dark)\b',
      ).firstMatch(rootOnly)?.group(1) ??
      'system';

  final rootPal = _parseDartPalette(rootOnly);
  final lightPal = lightBlock != null ? _parseDartPalette(lightBlock) : rootPal;
  final darkPal = darkBlock != null ? _parseDartPalette(darkBlock) : rootPal;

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
    if (backgroundImage != null && backgroundImage.isNotEmpty)
      'backgroundImage': backgroundImage,
    if (backgroundOpacity != null) 'backgroundOpacity': backgroundOpacity,
    'light': lightPal.toJson(),
    'dark': darkPal.toJson(),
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

  // Градиент из `gradientColors: [...]` или `LinearGradient(colors: [...])`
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
    cardColor:
        colorProp(src, ['cardColor']) ??
        (cardBlock != null ? colorProp(cardBlock, ['color']) : null),
    appBarColor:
        colorProp(src, ['appBarColor']) ??
        (appBarBlock != null
            ? colorProp(appBarBlock, ['backgroundColor'])
            : null),
    dockColor:
        colorProp(src, ['dockColor']) ??
        (navBlock != null ? colorProp(navBlock, ['backgroundColor']) : null),
    accentColor:
        colorProp(src, ['accentColor', 'secondary']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['secondary']) : null),
    borderColor: colorProp(src, ['borderColor']),
    textColor:
        colorProp(src, ['textColor', 'onSurface']) ??
        (schemeBlock != null ? colorProp(schemeBlock, ['onSurface']) : null),
    secondaryTextColor:
        colorProp(src, ['secondaryTextColor', 'onSurfaceVariant']) ??
        (schemeBlock != null
            ? colorProp(schemeBlock, ['onSurfaceVariant'])
            : null),
    gradientColors: grads,
    gradientAngle: angle,
  );
}

int? _parseDartColorExpr(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;

  // `const Color(0xFF1A2540)` / `Color(0xff1a2540)`
  final hexCall = RegExp(
    r'Color\s*\(\s*0[xX]([0-9A-Fa-f]{6,8})\s*\)',
  ).firstMatch(s);
  if (hexCall != null) {
    return parseThemeColor(hexCall.group(1));
  }

  // `Color.fromARGB(255, 26, 37, 64)`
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

  // `Color.fromRGBO(26, 37, 64, 0.8)`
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

  // `Colors.indigo`, `Colors.black`, `Colors.white` и т.д.
  final named = RegExp(r'Colors\.([a-zA-Z0-9_]+)').firstMatch(s);
  if (named != null) {
    final c = _flutterNamedColors[named.group(1)!];
    if (c != null) return c;
  }

  // Строковый `#RRGGBB` / `0xAARRGGBB`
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
      if (depth == 0) {
        return src.substring(openIdx, i + 1);
      }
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
