import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../l10n.dart';
import '../theme_engine.dart';

const List<int> _extendedSeeds = [
  0xFF4355B9, // 4PDA Indigo
  0xFF2962FF, // Electric Blue
  0xFF00838F, // Cyan Teal
  0xFF006A60, // Emerald
  0xFF2E7D32, // Forest Green
  0xFF7B1FA2, // Deep Purple
  0xFFD81B60, // Sakura Rose
  0xFFC62828, // Crimson
  0xFFE65100, // Sunset Orange
  0xFF8B5000, // Amber Gold
  0xFF546E7A, // Nord Slate
  0xFF37474F, // Graphite
];

/// Студия пользовательских тем и кастомизации:
/// - стандартная тема Material You по умолчанию;
/// - импорт пользовательских тем из `.zip` архива (с поиском в Загрузках)
///   или по ссылке на GitHub / сайт;
/// - импорт/экспорт `theme.json`;
/// - тонкая настройка параметров темы (включая Liquid Glass, углы, обводки,
///   плавающий док, плотность постов и произвольный HEX-цвет).
class ThemesStudioPage extends StatefulWidget {
  const ThemesStudioPage({super.key, required this.layout});
  final ValueNotifier<AppLayout> layout;

  @override
  State<ThemesStudioPage> createState() => _ThemesStudioPageState();
}

class _ThemesStudioPageState extends State<ThemesStudioPage> {
  bool _importing = false;

  Future<void> _importFromUrlDialog() async {
    final ctrl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Импорт темы по ссылке / GitHub'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Вставьте ссылку на репозиторий GitHub, прямой .zip архив темы, theme.dart (Flutter) или theme.json:',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'URL темы',
                      hintText: 'https://github.com/user/liquid-glass-theme',
                    ),
                    onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                child: const Text('Установить'),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (url == null || url.isEmpty) return;

    setState(() => _importing = true);
    try {
      final pack = await ThemeManager.instance.importFromUrl(url);
      if (mounted) snack(context, 'Тема «${pack.name}» установлена');
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importFromZipDialog() async {
    final localFiles = await ThemeManager.instance.findLocalThemeFiles();
    if (!mounted) return;
    final pathCtrl = TextEditingController();

    final pickedPath = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Импорт темы из .zip, .dart или .json',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: pathCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Путь к .zip / theme.dart / theme.json',
                            hintText: '/storage/emulated/0/Download/theme.zip',
                          ),
                          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed:
                            () => Navigator.of(ctx).pop(pathCtrl.text.trim()),
                        child: const Text('Открыть'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (localFiles.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Положите .zip, theme.dart (Flutter) или theme.json в папку Загрузки (Downloads) либо введите путь вручную.',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    )
                  else ...[
                    Text(
                      'Найденные файлы в Загрузках (${localFiles.length}):',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 6),
                    for (final File f in localFiles.take(12))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          f.path.toLowerCase().endsWith('.zip')
                              ? Icons.folder_zip_outlined
                              : f.path.toLowerCase().endsWith('.dart')
                              ? Icons.flutter_dash
                              : Icons.data_object,
                        ),
                        title: Text(
                          f.uri.pathSegments.last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          f.parent.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(ctx).textTheme.labelSmall,
                        ),
                        onTap: () => Navigator.of(ctx).pop(f.path),
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
    pathCtrl.dispose();
    if (pickedPath == null || pickedPath.isEmpty) return;

    setState(() => _importing = true);
    try {
      final pack = await ThemeManager.instance.importFromFile(pickedPath);
      if (mounted) snack(context, 'Тема «${pack.name}» установлена');
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _jsonImportExportDialog() async {
    final eff = ThemeManager.instance.effectivePack;
    var mode = 'dart';
    final ctrl = TextEditingController(text: eff.toFlutterDart());
    final action = await showDialog<String>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AlertDialog(
                  title: const Text('Код темы (Flutter / JSON)'),
                  content: SizedBox(
                    width: 500,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'dart',
                              icon: Icon(Icons.flutter_dash, size: 16),
                              label: Text('Flutter (.dart)'),
                            ),
                            ButtonSegment(
                              value: 'json',
                              icon: Icon(Icons.data_object, size: 16),
                              label: Text('JSON'),
                            ),
                          ],
                          selected: {mode},
                          onSelectionChanged: (s) {
                            final next = s.first;
                            setDialogState(() {
                              mode = next;
                              ctrl.text =
                                  next == 'dart'
                                      ? eff.toFlutterDart()
                                      : eff.toPrettyJson();
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: ctrl,
                          minLines: 8,
                          maxLines: 14,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            hintText:
                                mode == 'dart'
                                    ? 'Вставьте theme.dart (FourpdaTheme / ThemeData)'
                                    : 'Вставьте theme.json',
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(tr('cancel')),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Копировать'),
                      onPressed: () {
                        copyText(
                          ctx,
                          ctrl.text,
                          mode == 'dart'
                              ? 'theme.dart скопирован'
                              : 'theme.json скопирован',
                        );
                      },
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop('import'),
                      child: const Text('Применить'),
                    ),
                  ],
                ),
          ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (action != 'import' || text.isEmpty) return;

    setState(() => _importing = true);
    try {
      final pack = await ThemeManager.instance.importFromManifestText(
        text,
        preferDart: mode == 'dart',
      );
      if (mounted) snack(context, 'Тема «${pack.name}» применена');
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _customHexColorDialog() async {
    final cur =
        ThemeManager.instance.overrides.customSeedArgb ??
        widget.layout.value.seedColorArgb;
    final hex = (cur & 0xFFFFFF)
        .toRadixString(16)
        .toUpperCase()
        .padLeft(6, '0');
    final ctrl = TextEditingController(text: '#$hex');
    final picked = await showDialog<int>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Свой HEX-цвет'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Цвет (#RRGGBB)',
                hintText: '#4355B9',
              ),
              onSubmitted:
                  (v) => Navigator.of(ctx).pop(parseThemeColor(v.trim())),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('cancel')),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.of(
                      ctx,
                    ).pop(parseThemeColor(ctrl.text.trim())),
                child: Text(tr('save')),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (picked != null) {
      ThemeManager.instance.updateOverrides(
        ThemeManager.instance.overrides.copyWith(customSeedArgb: picked),
      );
      widget.layout.value = widget.layout.value.copyWith(seedColorArgb: picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeManager.instance,
      builder: (context, _) {
        final tm = ThemeManager.instance;
        final eff = tm.effectivePack;
        final ov = tm.overrides;
        final isGlass = eff.effect == ThemeEffect.liquidGlass;
        final t = Theme.of(context);
        final cs = t.colorScheme;

        final ext = FourpdaThemeExt.of(context);
        return Scaffold(
          appBar: AppBar(
            backgroundColor: ext.isGlass ? Colors.transparent : null,
            flexibleSpace: const GlassAppBarBackdrop(),
            title: const Text('Темы и кастомизация'),
            actions: [
              if (!ov.isEmpty)
                IconButton(
                  tooltip: 'Сбросить правки темы',
                  icon: const Icon(Icons.restore),
                  onPressed: () {
                    tm.resetOverrides();
                    snack(context, 'Правки темы сброшены');
                  },
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_importing) const LinearProgressIndicator(),
              // 1. Кнопки импорта пользовательских тем (.zip / GitHub / JSON)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _importing ? null : _importFromZipDialog,
                    icon: const Icon(Icons.folder_zip_outlined, size: 18),
                    label: const Text('Из .zip / .dart'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _importing ? null : _importFromUrlDialog,
                    icon: const Icon(Icons.link, size: 18),
                    label: const Text('GitHub / URL'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _jsonImportExportDialog,
                    icon: const Icon(Icons.code, size: 18),
                    label: const Text('Flutter / JSON'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 2. Стандартная тема Material You (по умолчанию)
              Text('Стандартная тема', style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final pack in builtInThemePacks)
                _ThemePackCard(
                  pack: pack,
                  selected: tm.activeId == pack.id,
                  onSelect: () => tm.selectTheme(pack.id),
                ),

              const SizedBox(height: 16),

              // 3. Пользовательские темы (.zip / GitHub / JSON)
              Text('Пользовательские темы', style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              if (tm.customThemes.isEmpty)
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(
                          Icons.folder_zip_outlined,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Пользовательские темы не установлены. Импортируйте .zip архив, файл theme.dart (Flutter), ссылку на GitHub или JSON выше — поддерживаются Liquid Glass, обои и свои шрифты.',
                            style: t.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final rec in tm.customThemes)
                  _ThemePackCard(
                    pack: rec.pack,
                    selected: tm.activeId == rec.pack.id,
                    onSelect: () => tm.selectTheme(rec.pack.id),
                    onDelete: () => tm.deleteCustomTheme(rec.pack.id),
                  ),

              const SizedBox(height: 20),

              // 4. Живой интерактивный предпросмотр Liquid Glass и дока
              Text('Предпросмотр', style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              const _LiquidGlassLivePreview(),
              const SizedBox(height: 20),

              // 5. Полная пиксельная настройка (эффекты, текстуры, формы, типографика, док)
              Text('Тонкая настройка', style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Стиль поверхностей', style: t.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (effOpt, label) in const [
                            (ThemeEffect.none, 'Material 3'),
                            (ThemeEffect.liquidGlass, 'Liquid Glass'),
                            (ThemeEffect.brutalist, 'Brutalist'),
                            (ThemeEffect.neomorphic, 'Neomorphic'),
                            (ThemeEffect.amoled, 'AMOLED'),
                            (ThemeEffect.retro, 'Retro'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: eff.effect == effOpt,
                              onSelected: (_) {
                                final glass = effOpt == ThemeEffect.liquidGlass;
                                final brutal = effOpt == ThemeEffect.brutalist;
                                tm.updateOverrides(
                                  ov.copyWith(
                                    effect: effOpt,
                                    liquidGlass: glass,
                                    blurSigma: glass ? 22.0 : 0.0,
                                    surfaceOpacity: glass ? 0.26 : 1.0,
                                    specularIntensity: glass ? 0.78 : 0.0,
                                    ambientMotion: glass,
                                    floatingDock: glass,
                                    borderWidth:
                                        brutal ? 2.2 : (glass ? 1.1 : 0.0),
                                    borderRadius:
                                        brutal ? 4.0 : (glass ? 22.0 : 14.0),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('Текстура холста', style: t.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (pat, label) in const [
                            (ThemePatternType.none, 'Нет'),
                            (ThemePatternType.dots, 'Точки'),
                            (ThemePatternType.grid, 'Сетка'),
                            (ThemePatternType.diagonal, 'Диагонали'),
                            (ThemePatternType.crosshatch, 'Штриховка'),
                            (ThemePatternType.scanlines, 'Scanlines'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: eff.chrome.pattern == pat,
                              onSelected:
                                  (_) => tm.updateOverrides(
                                    ov.copyWith(pattern: pat),
                                  ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('Индикатор дока', style: t.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (ind, label) in const [
                            (ThemeDockIndicator.pill, 'Линза'),
                            (ThemeDockIndicator.line, 'Линия'),
                            (ThemeDockIndicator.dot, 'Точка'),
                            (ThemeDockIndicator.glow, 'Свечение'),
                            (ThemeDockIndicator.none, 'Нет'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: eff.chrome.dockIndicator == ind,
                              onSelected:
                                  (_) => tm.updateOverrides(
                                    ov.copyWith(dockIndicator: ind),
                                  ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('Переходы экранов', style: t.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final (trOpt, label) in const [
                            (ThemePageTransition.system, 'Система'),
                            (ThemePageTransition.fade, 'Fade'),
                            (ThemePageTransition.slide, 'Slide'),
                            (ThemePageTransition.zoom, 'Zoom'),
                            (ThemePageTransition.none, 'Без анимации'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: eff.chrome.pageTransition == trOpt,
                              onSelected:
                                  (_) => tm.updateOverrides(
                                    ov.copyWith(pageTransition: trOpt),
                                  ),
                            ),
                        ],
                      ),
                      const Divider(),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.dock_outlined),
                        title: const Text('Плавающая панель навигации'),
                        subtitle: const Text(
                          'Закруглённая капсула дока поверх контента',
                        ),
                        value: eff.floatingDock,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(floatingDock: v),
                            ),
                      ),
                      if (isGlass) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.auto_awesome_outlined),
                          title: const Text('Живой световой фон'),
                          subtitle: const Text(
                            'Медленное движение световых сфер под стеклом',
                          ),
                          value: eff.ambientMotion,
                          onChanged:
                              (v) => tm.updateOverrides(
                                ov.copyWith(ambientMotion: v),
                              ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.blur_circular),
                          title: const Text('Размытие на каждой карточке'),
                          subtitle: const Text(
                            'Настоящий BackdropFilter на всех постах и новостях (выше нагрузка GPU)',
                          ),
                          value: eff.chrome.blurCards,
                          onChanged:
                              (v) =>
                                  tm.updateOverrides(ov.copyWith(blurCards: v)),
                        ),
                      ],
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.format_align_center),
                        title: const Text('Заголовок AppBar по центру'),
                        value: eff.chrome.centerAppBarTitle,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(centerAppBarTitle: v),
                            ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.text_fields),
                        title: const Text('CAPS-подписи в навигации'),
                        value: eff.typography.uppercaseLabels,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(uppercaseLabels: v),
                            ),
                      ),
                      const Divider(),
                      if (isGlass) ...[
                        _SliderRow(
                          label: 'Размытие стекла (Blur)',
                          valueLabel: '${eff.blurSigma.round()} px',
                          value: eff.blurSigma.clamp(0, 30),
                          min: 0,
                          max: 30,
                          divisions: 15,
                          onChanged:
                              (v) =>
                                  tm.updateOverrides(ov.copyWith(blurSigma: v)),
                        ),
                        _SliderRow(
                          label: 'Блик граней (Specular Rim)',
                          valueLabel:
                              '${(eff.specularIntensity * 100).round()}%',
                          value: eff.specularIntensity.clamp(0, 1),
                          min: 0,
                          max: 1,
                          divisions: 20,
                          onChanged:
                              (v) => tm.updateOverrides(
                                ov.copyWith(specularIntensity: v),
                              ),
                        ),
                      ],
                      _SliderRow(
                        label: 'Непрозрачность карточек',
                        valueLabel: '${(eff.surfaceOpacity * 100).round()}%',
                        value: eff.surfaceOpacity.clamp(0.15, 1.0),
                        min: 0.15,
                        max: 1.0,
                        divisions: 17,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(surfaceOpacity: v),
                            ),
                      ),
                      _SliderRow(
                        label: 'Скругление карточек',
                        valueLabel: '${eff.borderRadius.round()} px',
                        value: eff.borderRadius.clamp(0, 32),
                        min: 0,
                        max: 32,
                        divisions: 16,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(borderRadius: v),
                            ),
                      ),
                      _SliderRow(
                        label: 'Скругление кнопок',
                        valueLabel:
                            '${(eff.geometry.buttonRadius ?? eff.borderRadius * 0.85).round()} px',
                        value: (eff.geometry.buttonRadius ??
                                eff.borderRadius * 0.85)
                            .clamp(0, 28),
                        min: 0,
                        max: 28,
                        divisions: 14,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(buttonRadius: v),
                            ),
                      ),
                      _SliderRow(
                        label: 'Форма аватаров',
                        valueLabel:
                            (eff.geometry.avatarRadius ?? 24) >= 22
                                ? 'Круг'
                                : (eff.geometry.avatarRadius ?? 24) <= 1
                                ? 'Квадрат'
                                : '${(eff.geometry.avatarRadius ?? 24).round()} px',
                        value: (eff.geometry.avatarRadius ?? 24).clamp(0, 24),
                        min: 0,
                        max: 24,
                        divisions: 12,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(avatarRadius: v >= 23 ? 999.0 : v),
                            ),
                      ),
                      _SliderRow(
                        label: 'Толщина обводки',
                        valueLabel: eff.borderWidth.toStringAsFixed(1),
                        value: eff.borderWidth.clamp(0, 3.5),
                        min: 0,
                        max: 3.5,
                        divisions: 14,
                        onChanged:
                            (v) =>
                                tm.updateOverrides(ov.copyWith(borderWidth: v)),
                      ),
                      _SliderRow(
                        label: 'Полоска цитаты (BBCode)',
                        valueLabel:
                            '${(eff.geometry.quoteBorderWidth ?? 3.0).toStringAsFixed(1)} px',
                        value: (eff.geometry.quoteBorderWidth ?? 3.0).clamp(
                          1,
                          8,
                        ),
                        min: 1,
                        max: 8,
                        divisions: 14,
                        onChanged:
                            (v) => tm.updateOverrides(
                              ov.copyWith(quoteBorderWidth: v),
                            ),
                      ),
                      _SliderRow(
                        label: 'Масштаб шрифта темы',
                        valueLabel:
                            '${(eff.typography.fontScale * 100).round()}%',
                        value: eff.typography.fontScale.clamp(0.85, 1.3),
                        min: 0.85,
                        max: 1.3,
                        divisions: 9,
                        onChanged:
                            (v) =>
                                tm.updateOverrides(ov.copyWith(fontScale: v)),
                      ),
                      _SliderRow(
                        label: 'Плотность постов',
                        valueLabel:
                            eff.postDensity < 0.9
                                ? 'Компактно'
                                : eff.postDensity > 1.1
                                ? 'Свободно'
                                : 'Стандартно',
                        value: eff.postDensity.clamp(0.75, 1.35),
                        min: 0.75,
                        max: 1.35,
                        divisions: 6,
                        onChanged:
                            (v) =>
                                tm.updateOverrides(ov.copyWith(postDensity: v)),
                      ),
                      const Divider(),
                      Text('Акцентный цвет', style: t.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final c in _extendedSeeds)
                            GestureDetector(
                              onTap: () {
                                tm.updateOverrides(
                                  ov.copyWith(customSeedArgb: c),
                                );
                                widget.layout.value = widget.layout.value
                                    .copyWith(seedColorArgb: c);
                              },
                              child: CircleAvatar(
                                radius: 17,
                                backgroundColor: Color(c),
                                child:
                                    (ov.customSeedArgb ??
                                                eff.dark.seedColor ??
                                                widget
                                                    .layout
                                                    .value
                                                    .seedColorArgb) ==
                                            c
                                        ? const Icon(
                                          Icons.check,
                                          size: 18,
                                          color: Colors.white,
                                        )
                                        : null,
                              ),
                            ),
                          ActionChip(
                            avatar: Icon(
                              Icons.colorize,
                              size: 16,
                              color: cs.primary,
                            ),
                            label: const Text('#HEX'),
                            onPressed: _customHexColorDialog,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Формат тем: пишите темы прямо на Flutter/Dart (theme.dart с FourpdaTheme / ThemeData), в JSON (theme.json) или собирайте .zip с обоями и шрифтом на Rust/Dart — клиент импортирует напрямую из файла или по ссылке на GitHub!',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label, valueLabel;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: t.textTheme.bodyMedium)),
            Text(
              valueLabel,
              style: t.textTheme.labelMedium?.copyWith(
                color: t.colorScheme.primary,
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _ThemePackCard extends StatelessWidget {
  const _ThemePackCard({
    required this.pack,
    required this.selected,
    required this.onSelect,
    this.onDelete,
  });

  final AppThemePack pack;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final dark = t.brightness == Brightness.dark;
    final pal = dark ? pack.dark : pack.light;
    final seed = Color(pal.seedColor ?? 0xFF4355B9);
    final grad = [for (final c in pal.gradientColors) Color(c)];

    final ext = FourpdaThemeExt.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(16);

    final rowContent = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          // Мини-превью темы (градиент / стекло / цвет)
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                (pack.borderRadius * 0.6).clamp(6, 16),
              ),
              gradient:
                  grad.length >= 2
                      ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: grad,
                      )
                      : null,
              color:
                  grad.length < 2
                      ? Color(pal.background ?? pal.seedColor ?? 0xFF4355B9)
                      : null,
              border: Border.all(
                color: seed.withValues(alpha: 0.7),
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              pack.effect == ThemeEffect.liquidGlass
                  ? Icons.blur_on
                  : selected
                  ? Icons.check
                  : Icons.palette_outlined,
              color:
                  ThemeData.estimateBrightnessForColor(
                            grad.isNotEmpty ? grad.first : seed,
                          ) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black87,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        pack.name,
                        style: t.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (pack.effect == ThemeEffect.liquidGlass) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'GLASS',
                          style: t.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (pack.description.isNotEmpty)
                  Text(
                    pack.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                if (pack.author.isNotEmpty && !pack.builtIn)
                  Text(
                    '${pack.author} · v${pack.version}',
                    style: t.textTheme.labelSmall?.copyWith(color: cs.outline),
                  ),
              ],
            ),
          ),
          if (selected)
            AnimatedScale(
              scale: 1.0,
              duration:
                  reduced ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: Icon(Icons.check_circle, color: cs.primary),
            )
          else if (onDelete != null)
            IconButton(
              tooltip: 'Удалить тему',
              icon: Icon(Icons.delete_outline, color: cs.error),
              onPressed: onDelete,
            ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TactileGlassPress(
        borderRadius: radius,
        scaleDown: 0.975,
        semanticLabel: pack.name,
        selected: selected,
        onTap: onSelect,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: radius,
            color:
                ext.isGlass
                    ? cs.surfaceContainerLow.withValues(
                      alpha:
                          selected
                              ? (ext.surfaceOpacity + 0.14).clamp(0.24, 0.90)
                              : ext.surfaceOpacity.clamp(0.16, 0.85),
                    )
                    : cs.surfaceContainerLow,
            border: Border.all(
              color:
                  selected
                      ? cs.primary
                      : (ext.isGlass
                          ? ext.borderColor
                          : cs.outlineVariant.withValues(alpha: 0.45)),
              width: selected ? 2.0 : 1.0,
            ),
            boxShadow:
                selected && ext.isGlass
                    ? [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: dark ? 0.24 : 0.14),
                        blurRadius: 16,
                        spreadRadius: -4,
                      ),
                    ]
                    : null,
          ),
          child: rowContent,
        ),
      ),
    );
  }
}

/// Живой интерактивный стенд Liquid Glass: показывает реальное размытие
/// `BackdropFilter`, направленный блик граней и скользящую линзу дока
/// поверх цветного градиентного полотна.
class _LiquidGlassLivePreview extends StatefulWidget {
  const _LiquidGlassLivePreview();

  @override
  State<_LiquidGlassLivePreview> createState() =>
      _LiquidGlassLivePreviewState();
}

class _LiquidGlassLivePreviewState extends State<_LiquidGlassLivePreview> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final ext = FourpdaThemeExt.of(context);
    final dark = t.brightness == Brightness.dark;
    final bgColors =
        ext.gradientColors.length >= 2
            ? ext.gradientColors
            : [
              cs.primaryContainer,
              cs.tertiaryContainer,
              cs.secondaryContainer,
            ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(ext.resolvedCardRadius.clamp(6, 26)),
      child: SizedBox(
        height: 214,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: bgColors,
                ),
              ),
            ),
            Positioned(
              left: -18,
              top: -22,
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary.withValues(alpha: dark ? 0.55 : 0.42),
                ),
              ),
            ),
            Positioned(
              right: -14,
              bottom: 16,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.tertiary.withValues(alpha: dark ? 0.48 : 0.36),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  LiquidGlassSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    elevated: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                ext.resolvedAvatarRadius.clamp(0, 14),
                              ),
                              child: Container(
                                width: 28,
                                height: 28,
                                color: cs.primary.withValues(alpha: 0.25),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.auto_awesome,
                                  size: 16,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Стиль: ${ext.effect.name}',
                                    style: t.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    'Угол ${ext.resolvedCardRadius.round()}px · Контур ${ext.borderWidth.toStringAsFixed(1)} · Узор ${ext.chrome.pattern.name}',
                                    style: t.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () {},
                              child: Text(ext.formatLabel('OK')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            ext.resolvedQuoteRadius,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ext.quoteBg(cs),
                              border: Border(
                                left: BorderSide(
                                  color: ext.quoteBorder(cs),
                                  width: ext.resolvedQuoteBorderWidth,
                                ),
                              ),
                            ),
                            child: Text(
                              'Пример цитаты с кастомной рамкой и радиусом',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.labelSmall?.copyWith(
                                color: ext.quoteText(cs),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  LiquidGlassNavBar(
                    floating: false,
                    pillShape: true,
                    showLabels: true,
                    selectedIndex: _tab,
                    onSelected: (i) => setState(() => _tab = i),
                    destinations: const [
                      GlassNavDestination(
                        icon: Icons.article_outlined,
                        selectedIcon: Icons.article,
                        label: 'Новости',
                      ),
                      GlassNavDestination(
                        icon: Icons.forum_outlined,
                        selectedIcon: Icons.forum,
                        label: 'Форум',
                      ),
                      GlassNavDestination(
                        icon: Icons.star_outline,
                        selectedIcon: Icons.star,
                        label: 'Избранное',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
