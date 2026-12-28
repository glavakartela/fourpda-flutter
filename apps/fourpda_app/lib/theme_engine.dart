import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';

import 'local_store.dart';

/// Расширение Material ThemeData для эффектов Liquid Glass, обводок,
/// градиентного/картиночного фона, плавающего дока и плотности постов.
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
    this.backgroundImagePath,
    this.backgroundImageUrl,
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
  final String? backgroundImagePath;
  final String? backgroundImageUrl;

  bool get isGlass => effect == ThemeEffect.liquidGlass && blurSigma > 0.5;
  bool get hasCustomCanvas =>
      gradientColors.length >= 2 ||
      (backgroundImagePath != null && backgroundImagePath!.isNotEmpty) ||
      (backgroundImageUrl != null && backgroundImageUrl!.isNotEmpty);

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
    String? backgroundImagePath,
    String? backgroundImageUrl,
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
    backgroundImagePath: backgroundImagePath ?? this.backgroundImagePath,
    backgroundImageUrl: backgroundImageUrl ?? this.backgroundImageUrl,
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
      backgroundImagePath:
          t < 0.5 ? backgroundImagePath : other.backgroundImagePath,
      backgroundImageUrl:
          t < 0.5 ? backgroundImageUrl : other.backgroundImageUrl,
    );
  }
}

/// Тонкие пользовательские переопределения поверх выбранной темы.
class ThemeOverrides {
  const ThemeOverrides({
    this.liquidGlass,
    this.blurSigma,
    this.surfaceOpacity,
    this.borderRadius,
    this.borderWidth,
    this.floatingDock,
    this.postDensity,
    this.customSeedArgb,
  });

  final bool? liquidGlass;
  final double? blurSigma;
  final double? surfaceOpacity;
  final double? borderRadius;
  final double? borderWidth;
  final bool? floatingDock;
  final double? postDensity;
  final int? customSeedArgb;

  bool get isEmpty =>
      liquidGlass == null &&
      blurSigma == null &&
      surfaceOpacity == null &&
      borderRadius == null &&
      borderWidth == null &&
      floatingDock == null &&
      postDensity == null &&
      customSeedArgb == null;

  ThemeOverrides copyWith({
    bool? liquidGlass,
    double? blurSigma,
    double? surfaceOpacity,
    double? borderRadius,
    double? borderWidth,
    bool? floatingDock,
    double? postDensity,
    int? customSeedArgb,
    bool clearSeed = false,
  }) => ThemeOverrides(
    liquidGlass: liquidGlass ?? this.liquidGlass,
    blurSigma: blurSigma ?? this.blurSigma,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    borderRadius: borderRadius ?? this.borderRadius,
    borderWidth: borderWidth ?? this.borderWidth,
    floatingDock: floatingDock ?? this.floatingDock,
    postDensity: postDensity ?? this.postDensity,
    customSeedArgb: clearSeed ? null : (customSeedArgb ?? this.customSeedArgb),
  );

  Map<String, Object> toJson() => {
    if (liquidGlass != null) 'liquidGlass': liquidGlass!,
    if (blurSigma != null) 'blurSigma': blurSigma!,
    if (surfaceOpacity != null) 'surfaceOpacity': surfaceOpacity!,
    if (borderRadius != null) 'borderRadius': borderRadius!,
    if (borderWidth != null) 'borderWidth': borderWidth!,
    if (floatingDock != null) 'floatingDock': floatingDock!,
    if (postDensity != null) 'postDensity': postDensity!,
    if (customSeedArgb != null) 'customSeedArgb': customSeedArgb!,
  };

  static ThemeOverrides fromJson(Object? j) {
    if (j is! Map) return const ThemeOverrides();
    double? d(Object? v) => v is num ? v.toDouble() : null;
    return ThemeOverrides(
      liquidGlass: j['liquidGlass'] is bool ? j['liquidGlass'] as bool : null,
      blurSigma: d(j['blurSigma']),
      surfaceOpacity: d(j['surfaceOpacity']),
      borderRadius: d(j['borderRadius']),
      borderWidth: d(j['borderWidth']),
      floatingDock:
          j['floatingDock'] is bool ? j['floatingDock'] as bool : null,
      postDensity: d(j['postDensity']),
      customSeedArgb:
          j['customSeedArgb'] is int ? j['customSeedArgb'] as int : null,
    );
  }
}

class InstalledThemeRecord {
  const InstalledThemeRecord({
    required this.pack,
    this.bgFilePath,
    this.fontFilePath,
  });

  final AppThemePack pack;
  final String? bgFilePath;
  final String? fontFilePath;
}

/// Менеджер тем оформления: встроенные пресеты, импорт из `.zip` и по URL/GitHub,
/// динамическая загрузка шрифтов и живые переопределения Liquid Glass.
class ThemeManager extends ChangeNotifier {
  ThemeManager._();
  static final ThemeManager instance = ThemeManager._();

  final List<InstalledThemeRecord> _custom = [];
  final Set<String> _loadedFontFamilies = {};
  String _activeId = 'default_indigo';
  ThemeOverrides _overrides = const ThemeOverrides();

  String get activeId => _activeId;
  ThemeOverrides get overrides => _overrides;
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
    for (final b in builtInThemePacks) {
      if (b.id == _activeId) return b;
    }
    return _activeCustom?.pack ?? builtInThemePacks.first;
  }

  /// Итоговая тема с применёнными пользовательскими ползунками и флагами.
  AppThemePack get effectivePack {
    final base = activeBasePack;
    final o = _overrides;
    final glass = o.liquidGlass;
    final eff =
        glass == true
            ? ThemeEffect.liquidGlass
            : (glass == false && base.effect == ThemeEffect.liquidGlass)
            ? ThemeEffect.none
            : base.effect;
    final isGlass = eff == ThemeEffect.liquidGlass;
    return base.copyWith(
      effect: eff,
      blurSigma:
          o.blurSigma ?? (isGlass ? math.max(base.blurSigma, 16.0) : 0.0),
      surfaceOpacity:
          o.surfaceOpacity ??
          (isGlass ? math.min(base.surfaceOpacity, 0.34) : base.surfaceOpacity),
      borderRadius: o.borderRadius ?? base.borderRadius,
      borderWidth:
          o.borderWidth ??
          (isGlass ? math.max(base.borderWidth, 1.0) : base.borderWidth),
      floatingDock: o.floatingDock ?? base.floatingDock,
      postDensity: o.postDensity ?? base.postDensity,
      light:
          o.customSeedArgb != null
              ? base.light.copyWith(seedColor: o.customSeedArgb)
              : base.light,
      dark:
          o.customSeedArgb != null
              ? base.dark.copyWith(seedColor: o.customSeedArgb)
              : base.dark,
    );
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
            String? bgPath;
            for (final ext in const ['png', 'jpg', 'jpeg', 'webp']) {
              final f = File('${ent.path}/bg.$ext');
              if (f.existsSync()) {
                bgPath = f.path;
                break;
              }
            }
            String? fontPath;
            for (final ext in const ['ttf', 'otf']) {
              final f = File('${ent.path}/font.$ext');
              if (f.existsSync()) {
                fontPath = f.path;
                break;
              }
            }
            _custom.add(
              InstalledThemeRecord(
                pack: pack,
                bgFilePath: bgPath,
                fontFilePath: fontPath,
              ),
            );
          } catch (_) {}
        }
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

  Future<void> _ensureActiveFontLoaded() async {
    final rec = _activeCustom;
    if (rec == null || rec.fontFilePath == null) return;
    final family = rec.pack.fontFamily ?? 'theme_${rec.pack.id}';
    if (_loadedFontFamilies.contains(family)) return;
    try {
      final bytes = await File(rec.fontFilePath!).readAsBytes();
      final loader = FontLoader(family);
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedFontFamilies.add(family);
    } catch (_) {}
  }

  Future<void> selectTheme(String id, {bool clearOverrides = true}) async {
    _activeId = id;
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

  /// Импортирует тему из байтов `.zip`-архива и сразу активирует её.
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

  /// Импортирует тему из локального `.zip` или `.json` файла.
  Future<AppThemePack> importFromFile(String filePath) async {
    final f = File(filePath.trim());
    if (!f.existsSync()) {
      throw const FormatException('Файл не найден');
    }
    final bytes = await f.readAsBytes();
    final name = f.uri.pathSegments.lastOrNull ?? 'custom_theme';
    final baseId = name.replaceFirst(
      RegExp(r'\.(?:zip|json)$', caseSensitive: false),
      '',
    );
    if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return importFromZipBytes(bytes, fallbackId: baseId);
    }
    final str = utf8.decode(bytes, allowMalformed: false);
    return importFromJsonString(str, fallbackId: baseId);
  }

  /// Импортирует тему из JSON-строки `theme.json` и сразу активирует её.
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

  /// Скачивает и импортирует тему по ссылке (GitHub-репозиторий, прямой `.zip`
  /// или `theme.json`).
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
            'FourPDA-Flutter-ThemeImporter/0.3',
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
          return await importFromJsonString(text, sourceUrl: rawUrl.trim());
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
    // Избегаем коллизии с ID встроенных тем.
    if (builtInThemePacks.any((b) => b.id == pack.id)) {
      pack = pack.copyWith(id: '${pack.id}_custom');
    }
    if (extracted.fontBytes != null &&
        (pack.fontFamily == null || pack.fontFamily!.isEmpty)) {
      pack = pack.copyWith(fontFamily: 'theme_${pack.id}');
    }

    String? bgPath;
    String? fontPath;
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
    }

    _custom.removeWhere((c) => c.pack.id == pack.id);
    _custom.insert(
      0,
      InstalledThemeRecord(
        pack: pack,
        bgFilePath: bgPath,
        fontFilePath: fontPath,
      ),
    );
    _activeId = pack.id;
    _overrides = const ThemeOverrides();
    await _ensureActiveFontLoaded();
    notifyListeners();
    await _saveState();
    return pack;
  }

  /// Ищет `.zip` и `.json` файлы тем в стандартных папках Загрузки / Документы.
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
          if ((low.endsWith('.zip') || low.endsWith('.json')) &&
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

  /// Строит полноценную Material 3 [ThemeData] + [FourpdaThemeExt] для
  /// светлой или тёмной темы с учётом Liquid Glass и кастомных настроек.
  ThemeData buildTheme(Brightness brightness, AppLayout layout) {
    final pack = effectivePack;
    final palette = brightness == Brightness.dark ? pack.dark : pack.light;
    final seed = Color(
      _overrides.customSeedArgb ?? palette.seedColor ?? layout.seedColorArgb,
    );
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    final isGlass =
        pack.effect == ThemeEffect.liquidGlass && pack.blurSigma > 0.5;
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
        (bgPath != null && bgPath.isNotEmpty) ||
        (bgUrl != null && bgUrl.isNotEmpty);

    // Если включён Liquid Glass, но у темы нет градиента — добавляем мягкий
    // градиент от seedColor, чтобы размытие BackdropFilter было наглядно видно!
    final effectiveGrads =
        gradColors.length >= 2
            ? gradColors
            : isGlass
            ? (brightness == Brightness.dark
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
      secondary:
          palette.accentColor != null
              ? Color(palette.accentColor!)
              : baseScheme.secondary,
      onSurface:
          palette.textColor != null
              ? Color(palette.textColor!)
              : baseScheme.onSurface,
      onSurfaceVariant:
          palette.secondaryTextColor != null
              ? Color(palette.secondaryTextColor!)
              : baseScheme.onSurfaceVariant,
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
            : (isGlass ? Colors.white : scheme.outlineVariant))
        .withValues(alpha: pack.borderOpacity.clamp(0.0, 1.0));

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(pack.borderRadius),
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
      backgroundImagePath: bgPath,
      backgroundImageUrl: bgUrl,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: pack.fontFamily,
      scaffoldBackgroundColor: scaffoldBg,
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: isGlass ? 0 : pack.cardElevation,
        shape: cardShape,
        surfaceTintColor: isGlass ? Colors.transparent : null,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        elevation: 0,
        scrolledUnderElevation: isGlass ? 0 : 2,
        surfaceTintColor: isGlass ? Colors.transparent : null,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dockBg,
        surfaceTintColor: isGlass ? Colors.transparent : null,
        elevation: isGlass ? 0 : null,
      ),
      navigationRailTheme: NavigationRailThemeData(backgroundColor: dockBg),
      dialogTheme: DialogThemeData(
        backgroundColor:
            isGlass
                ? scheme.surface.withValues(alpha: 0.92)
                : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            (pack.borderRadius + 4).clamp(8, 32),
          ),
          side:
              pack.borderWidth > 0.05
                  ? BorderSide(color: borderCol, width: pack.borderWidth)
                  : BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor:
            isGlass
                ? scheme.surface.withValues(alpha: 0.92)
                : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular((pack.borderRadius + 4).clamp(12, 32)),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            (pack.borderRadius * 0.7).clamp(4, 20),
          ),
        ),
      ),
      extensions: [ext],
    );
  }
}

/// Подложка-холст приложения: рисует градиент Liquid Glass и/или обои из
/// импортированного `.zip` архива под прозрачным Scaffold.
class ThemeBackdropCanvas extends StatelessWidget {
  const ThemeBackdropCanvas({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.hasCustomCanvas && !ext.isGlass) return child;

    final rad = ext.gradientAngle * math.pi / 180.0;
    final begin = Alignment(-math.cos(rad), -math.sin(rad));
    final end = Alignment(math.cos(rad), math.sin(rad));
    final hasFile =
        ext.backgroundImagePath != null &&
        File(ext.backgroundImagePath!).existsSync();

    return Stack(
      fit: StackFit.expand,
      children: [
        if (ext.gradientColors.length >= 2)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: begin,
                end: end,
                colors: ext.gradientColors,
              ),
            ),
          )
        else
          ColoredBox(color: Theme.of(context).colorScheme.surface),
        if (hasFile)
          Opacity(
            opacity: ext.backgroundOpacity.clamp(0.05, 1.0),
            child: Image.file(
              File(ext.backgroundImagePath!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          )
        else if (ext.backgroundImageUrl != null &&
            ext.backgroundImageUrl!.startsWith('http'))
          Opacity(
            opacity: ext.backgroundOpacity.clamp(0.05, 1.0),
            child: Image.network(
              ext.backgroundImageUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        child,
      ],
    );
  }
}

/// Оборачивает док-панель в настоящее матовое стекло (`BackdropFilter` +
/// плавающая капсула + бликующая рамка), когда активен Liquid Glass или floatingDock.
class GlassDockFrame extends StatelessWidget {
  const GlassDockFrame({super.key, required this.child, this.vertical = false});

  final Widget child;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass && !ext.floatingDock) return child;

    final radius = BorderRadius.circular(
      ext.floatingDock ? (ext.borderRadius + 4).clamp(14, 30) : 0,
    );
    Widget inner = child;
    if (ext.isGlass) {
      inner = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: ext.blurSigma.clamp(0, 30),
          sigmaY: ext.blurSigma.clamp(0, 30),
        ),
        child: inner,
      );
    }
    inner = ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border:
              ext.borderWidth > 0.05
                  ? Border.all(color: ext.borderColor, width: ext.borderWidth)
                  : null,
        ),
        child: inner,
      ),
    );
    if (ext.floatingDock) {
      return SafeArea(
        top: false,
        child: Padding(
          padding:
              vertical
                  ? const EdgeInsets.symmetric(vertical: 10, horizontal: 6)
                  : const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: inner,
        ),
      );
    }
    return inner;
  }
}
