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
    this.specularIntensity = 0.0,
    this.ambientMotion = false,
    this.glassTintColor = Colors.transparent,
    this.dockTintColor = Colors.transparent,
    this.appBarTintColor = Colors.transparent,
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
  final double specularIntensity;
  final bool ambientMotion;
  final Color glassTintColor;
  final Color dockTintColor;
  final Color appBarTintColor;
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
    double? specularIntensity,
    bool? ambientMotion,
    Color? glassTintColor,
    Color? dockTintColor,
    Color? appBarTintColor,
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
    specularIntensity: specularIntensity ?? this.specularIntensity,
    ambientMotion: ambientMotion ?? this.ambientMotion,
    glassTintColor: glassTintColor ?? this.glassTintColor,
    dockTintColor: dockTintColor ?? this.dockTintColor,
    appBarTintColor: appBarTintColor ?? this.appBarTintColor,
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
    this.specularIntensity,
    this.ambientMotion,
    this.floatingDock,
    this.postDensity,
    this.customSeedArgb,
  });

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

  bool get isEmpty =>
      liquidGlass == null &&
      blurSigma == null &&
      surfaceOpacity == null &&
      borderRadius == null &&
      borderWidth == null &&
      specularIntensity == null &&
      ambientMotion == null &&
      floatingDock == null &&
      postDensity == null &&
      customSeedArgb == null;

  ThemeOverrides copyWith({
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
    bool clearSeed = false,
  }) => ThemeOverrides(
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
  );

  Map<String, Object> toJson() => {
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
      specularIntensity: d(j['specularIntensity']),
      ambientMotion:
          j['ambientMotion'] is bool ? j['ambientMotion'] as bool : null,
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

/// Менеджер тем оформления: стандартная тема Material You, импорт кастомных тем
/// из `.zip` и по URL/GitHub, динамическая загрузка шрифтов и живые переопределения.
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
      specularIntensity:
          o.specularIntensity ??
          (isGlass
              ? (base.specularIntensity > 0 ? base.specularIntensity : 0.75)
              : 0.0),
      ambientMotion: o.ambientMotion ?? (isGlass ? base.ambientMotion : false),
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
      // Если сохранённый идентификатор темы больше не установлен — откатываемся
      // к стандартной теме Material You.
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

  /// Импортирует тему из локального `.zip`, `.dart` (Flutter) или `.json` файла.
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

  /// Импортирует тему, написанную на Flutter / Dart (`theme.dart`).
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

  /// Импортирует текстовую тему с автоопределением формата (`theme.json` или
  /// Flutter/Dart `theme.dart`).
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

  /// Скачивает и импортирует тему по ссылке (GitHub-репозиторий, прямой `.zip`,
  /// `theme.dart` на Flutter/Dart или `theme.json`).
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

  /// Ищет `.zip`, `.dart` и `.json` файлы тем в стандартных папках Загрузки / Документы.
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
      specularIntensity: isGlass ? pack.specularIntensity : 0.0,
      ambientMotion: isGlass && pack.ambientMotion,
      glassTintColor: baseCard,
      dockTintColor: dockBase,
      appBarTintColor: appBarBase,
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

/// Подложка-холст приложения: рисует градиент Liquid Glass, мягкие живые
/// световые пятна (отключаемые при reduced motion) и/или обои из `.zip` архива.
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
          ColoredBox(color: cs.surface),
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
        widget.child,
      ],
    );
  }
}

/// Мягкие радиальные световые сферы под стеклом (ориентир: Open UI 1579871032
/// Mirror и 1883681828 Wabi), создающие живое преломление цвета в BackdropFilter.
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

/// Рисует оптическую грань Liquid Glass: яркий верхне-левый блик преломления,
/// мягкое затухание по бокам и деликатное отражение снизу (ориентир: Open UI
/// 1648729689 Netflix и 1883681828 Wabi).
class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.radius,
    required this.borderWidth,
    required this.borderColor,
    required this.specularIntensity,
    required this.dark,
  });

  final BorderRadius radius;
  final double borderWidth;
  final Color borderColor;
  final double specularIntensity;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final strokeW = borderWidth.clamp(0.6, 2.5);
    final rrect = radius.toRRect(rect).deflate(strokeW * 0.5);

    final spec = specularIntensity.clamp(0.0, 1.0);
    final topBright =
        dark
            ? Colors.white.withValues(
              alpha: (0.18 + 0.44 * spec).clamp(0, 0.72),
            )
            : Colors.white.withValues(
              alpha: (0.45 + 0.45 * spec).clamp(0, 0.95),
            );
    final sideSoft = borderColor.withValues(
      alpha: (borderColor.a * (0.35 + 0.35 * spec)).clamp(0.04, 0.45),
    );
    final bottomCatch =
        dark
            ? borderColor.withValues(alpha: (0.12 + 0.24 * spec).clamp(0, 0.42))
            : Colors.white.withValues(
              alpha: (0.20 + 0.30 * spec).clamp(0, 0.65),
            );

    final rimPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [topBright, sideSoft, bottomCatch],
            stops: const [0.0, 0.48, 1.0],
          ).createShader(rect);
    canvas.drawRRect(rrect, rimPaint);

    // Внутренний тонкий верхний световой блик («фаска» стекла).
    if (spec > 0.08) {
      final innerRect = rrect.deflate(strokeW * 0.9);
      final innerPaint =
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.7
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: (dark ? 0.20 : 0.42) * spec),
                Colors.transparent,
              ],
              stops: const [0.0, 0.35],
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
      old.dark != dark;
}

/// Многослойная стеклянная поверхность Liquid Glass:
/// - мягкая внешняя тень для глубины (если `elevated`);
/// - настоящее размытие фона `BackdropFilter` (если `enableBlur`);
/// - полупрозрачная заливка с деликатным вертикальным световым переливом;
/// - направленный блик грани `_LiquidGlassRimPainter`.
/// Когда Liquid Glass выключен, возвращает лёгкий контейнер без накладных расходов.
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

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final radius = borderRadius ?? BorderRadius.circular(ext.borderRadius);

    if (!ext.isGlass) {
      Widget content = child;
      if (padding != null) content = Padding(padding: padding!, child: content);
      if (margin != null) content = Padding(padding: margin!, child: content);
      return content;
    }

    final sigma = (blurSigma ?? ext.blurSigma).clamp(0.0, 32.0);
    final baseTint =
        tintColor ??
        (ext.glassTintColor.a > 0
            ? ext.glassTintColor
            : t.colorScheme.surfaceContainerLow);
    final alpha = (opacity ?? ext.surfaceOpacity).clamp(0.12, 0.92);
    final topAlpha = (alpha + (dark ? 0.08 : 0.14)).clamp(0.14, 0.94);
    final botAlpha = (alpha - 0.04).clamp(0.10, 0.88);
    final spec = ext.specularIntensity.clamp(0.0, 1.0);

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
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );

    if (enableBlur && sigma > 0.5) {
      inner = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
        child: inner,
      );
    }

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
                  dark: dark,
                )
                : null,
        child: inner,
      ),
    );

    if (elevated) {
      inner = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.42 : 0.12),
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
          ],
        ),
        child: inner,
      );
    }

    if (margin != null) {
      return Padding(padding: margin!, child: inner);
    }
    return inner;
  }
}

/// Полупрозрачная матовая подложка `flexibleSpace` для AppBar с настоящим
/// `BackdropFilter` и тонким световым нижним кантом в режиме Liquid Glass.
class GlassAppBarBackdrop extends StatelessWidget {
  const GlassAppBarBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass) return const SizedBox.shrink();
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final tint =
        ext.appBarTintColor.a > 0 ? ext.appBarTintColor : t.colorScheme.surface;
    final alpha = (ext.surfaceOpacity + 0.10).clamp(0.20, 0.86);
    final spec = ext.specularIntensity.clamp(0.0, 1.0);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: (ext.blurSigma * 0.9).clamp(6, 28),
          sigmaY: (ext.blurSigma * 0.9).clamp(6, 28),
          tileMode: TileMode.clamp,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                tint.withValues(alpha: (alpha + 0.08).clamp(0.22, 0.90)),
                tint.withValues(alpha: alpha),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: (dark ? Colors.white : ext.borderColor).withValues(
                  alpha: (0.10 + 0.22 * spec).clamp(0.06, 0.40),
                ),
                width: math.max(ext.borderWidth * 0.7, 0.7),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Тактильный отклик нажатия с пружинным возвратом (ориентир: Open UI
/// 1455614462 Quartr и 1382587954 Airbnb). Автоматически отключается при
/// reduced motion.
class TactileGlassPress extends StatefulWidget {
  const TactileGlassPress({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius,
    this.scaleDown = 0.96,
    this.semanticLabel,
    this.selected,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final double scaleDown;
  final String? semanticLabel;
  final bool? selected;
  final String? tooltip;

  @override
  State<TactileGlassPress> createState() => _TactileGlassPressState();
}

class _TactileGlassPressState extends State<TactileGlassPress> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final radius = widget.borderRadius ?? BorderRadius.circular(16);
    Widget inner = AnimatedScale(
      scale: (_pressed && !reduced) ? widget.scaleDown : 1.0,
      duration:
          reduced
              ? Duration.zero
              : (_pressed
                  ? const Duration(milliseconds: 95)
                  : const Duration(milliseconds: 280)),
      curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          onTapDown: widget.onTap != null ? (_) => _setPressed(true) : null,
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      inner = Tooltip(message: widget.tooltip!, child: inner);
    }
    if (widget.semanticLabel != null || widget.selected != null) {
      inner = Semantics(
        button: true,
        selected: widget.selected,
        label: widget.semanticLabel,
        child: inner,
      );
    }
    return inner;
  }
}

/// Описание вкладки для стеклянного дока (`LiquidGlassNavBar` / `LiquidGlassNavRail`).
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

/// Плавающая капсула навигации в стиле Liquid Glass с:
/// - настоящим размытием фона `BackdropFilter` и направленным бликом граней
///   (ориентир: Open UI 1648729689 Netflix);
/// - скользящей стеклянной линзой активной вкладки с пружинной физикой
///   (ориентир: Open UI 1304148941 Apple & 1455614462 Quartr);
/// - тактильным масштабированием при нажатии (ориентир: Open UI 1382587954 Airbnb);
/// - полной поддержкой клавиатуры, семантики и reduced motion.
class LiquidGlassNavBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final dark = t.brightness == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final count = destinations.length;
    if (count == 0) return const SizedBox.shrink();

    final idx = selectedIndex.clamp(0, count - 1);
    final capsuleRadius = BorderRadius.circular(
      (floating || pillShape)
          ? (ext.isGlass ? 999 : (ext.borderRadius + 10).clamp(16, 32))
          : 0,
    );
    final pillRadius = BorderRadius.circular(999);
    final spec = ext.specularIntensity.clamp(0.0, 1.0);
    final activeAccent = destinations[idx].accentColor ?? cs.primary;

    final innerContent = SizedBox(
      height: barHeight,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotW = constraints.maxWidth / count;
            final indicatorLeft = idx * slotW;
            return Stack(
              children: [
                // Скользящая внутренняя стеклянная линза активной вкладки
                AnimatedPositioned(
                  duration:
                      reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 340),
                  curve: Curves.easeOutBack,
                  left: indicatorLeft,
                  top: 0,
                  bottom: 0,
                  width: slotW,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: pillRadius,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors:
                              dark
                                  ? [
                                    Colors.white.withValues(
                                      alpha: (0.14 + 0.08 * spec).clamp(
                                        0,
                                        0.28,
                                      ),
                                    ),
                                    activeAccent.withValues(alpha: 0.16),
                                  ]
                                  : [
                                    Colors.white.withValues(
                                      alpha: (0.68 + 0.20 * spec).clamp(
                                        0,
                                        0.92,
                                      ),
                                    ),
                                    activeAccent.withValues(alpha: 0.14),
                                  ],
                        ),
                        border: Border.all(
                          color: (dark ? Colors.white : Colors.white)
                              .withValues(
                                alpha:
                                    dark
                                        ? (0.16 + 0.18 * spec).clamp(0, 0.42)
                                        : (0.55 + 0.30 * spec).clamp(0, 0.90),
                              ),
                          width: 0.85,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: activeAccent.withValues(
                              alpha: dark ? 0.20 : 0.12,
                            ),
                            blurRadius: 12,
                            spreadRadius: -3,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Кнопки вкладок
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _LiquidNavTab(
                          dest: destinations[i],
                          selected: i == idx,
                          showLabel: showLabels || i == idx,
                          pillRadius: pillRadius,
                          onTap: () => onSelected(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );

    final surface =
        ext.isGlass
            ? LiquidGlassSurface(
              borderRadius: capsuleRadius,
              tintColor:
                  ext.dockTintColor.a > 0
                      ? ext.dockTintColor
                      : cs.surfaceContainer,
              opacity: (ext.surfaceOpacity + 0.12).clamp(0.24, 0.86),
              blurSigma: (ext.blurSigma + 2).clamp(12, 30),
              elevated: floating,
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
                    floating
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

    if (!floating) return surface;

    return SafeArea(
      top: atTop,
      bottom: !atTop,
      child: Padding(
        padding:
            atTop
                ? const EdgeInsets.fromLTRB(14, 8, 14, 6)
                : const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: surface,
          ),
        ),
      ),
    );
  }
}

class _LiquidNavTab extends StatelessWidget {
  const _LiquidNavTab({
    required this.dest,
    required this.selected,
    required this.showLabel,
    required this.pillRadius,
    required this.onTap,
  });

  final GlassNavDestination dest;
  final bool selected;
  final bool showLabel;
  final BorderRadius pillRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final fg =
        selected
            ? (dest.accentColor ?? cs.primary)
            : (dest.accentColor?.withValues(alpha: 0.72) ??
                cs.onSurfaceVariant);

    Widget iconWidget = Icon(
      selected ? dest.selectedIcon : dest.icon,
      size: selected ? 23 : 21,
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
      scaleDown: 0.92,
      semanticLabel: dest.label,
      selected: selected,
      tooltip: dest.label,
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
                duration:
                    reduced ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: iconWidget,
              ),
              if (showLabel) ...[
                const SizedBox(height: 2),
                Text(
                  dest.label,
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

/// Оборачивает боковой или произвольный док в настоящее матовое стекло
/// (`BackdropFilter` + плавающая капсула + направленный блик граней).
class GlassDockFrame extends StatelessWidget {
  const GlassDockFrame({super.key, required this.child, this.vertical = false});

  final Widget child;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    if (!ext.isGlass && !ext.floatingDock) return child;

    final radius = BorderRadius.circular(
      ext.floatingDock ? (ext.borderRadius + 6).clamp(16, 30) : 0,
    );

    Widget inner =
        ext.isGlass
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
