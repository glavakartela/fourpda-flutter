import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../l10n.dart';
import '../theme_engine.dart';

const List<int> _engineSeeds = [
  0xFF4355B9, // 4PDA Indigo
  0xFF2962FF, // Electric Blue
  0xFF00838F, // Cyan Teal
  0xFF006A60, // Emerald
  0xFF2E7D32, // Forest Green
  0xFF7B1FA2, // Deep Purple
  0xFFD81B60, // Rose
  0xFFC62828, // Crimson
  0xFFE65100, // Sunset Orange
  0xFF8B5000, // Amber Gold
  0xFF546E7A, // Slate
  0xFF37474F, // Graphite
];

const List<(String, List<double>)> _lensProfilePresets = [
  ('Классика (k²)', [0.0, 0.0625, 0.25, 0.5625, 1.0]),
  ('Линейная', [0.0, 0.25, 0.5, 0.75, 1.0]),
  ('Резкая кромка', [0.0, 0.02, 0.1, 0.45, 1.0]),
  ('Мягкая линза', [0.0, 0.2, 0.55, 0.85, 1.0]),
  ('Двойная волна', [0.0, 0.35, 0.2, 0.75, 1.0]),
];

/// Отдельный экран «Движок кастомизации»:
/// - живая интерактивная песочница (реакция кнопок, соседние кнопки, док, линза, цитата);
/// - 4 вкладки настройки: «Интеракции», «Стиль и Линза», «Геометрия», «Цвета»;
/// - сохранение текущей сборки как отдельной пользовательской темы и экспорт
///   в Flutter (`theme.dart`) или JSON (`theme.json`).
class CustomizationEnginePage extends StatefulWidget {
  const CustomizationEnginePage({super.key, required this.layout});
  final ValueNotifier<AppLayout> layout;

  @override
  State<CustomizationEnginePage> createState() =>
      _CustomizationEnginePageState();
}

class _CustomizationEnginePageState extends State<CustomizationEnginePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _saveAsThemeDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Сохранить как свою тему'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Название темы',
                hintText: 'Моя Liquid Glass тема',
              ),
              onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
                child: Text(tr('save')),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    try {
      final saved = await ThemeManager.instance.saveCurrentAsCustomTheme(name);
      if (mounted) snack(context, 'Тема «${saved.name}» сохранена');
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    }
  }

  Future<void> _exportCodeDialog() async {
    final eff = ThemeManager.instance.effectivePack;
    var mode = 'dart';
    final ctrl = TextEditingController(text: eff.toFlutterDart());
    await showDialog<void>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AlertDialog(
                  title: const Text('Экспорт конфигурации'),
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
                          readOnly: true,
                          minLines: 8,
                          maxLines: 14,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Закрыть'),
                    ),
                    FilledButton.icon(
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
                  ],
                ),
          ),
    );
    ctrl.dispose();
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
        final ext = FourpdaThemeExt.of(context);

        return Scaffold(
          appBar: AppBar(
            backgroundColor: ext.isGlass ? Colors.transparent : null,
            flexibleSpace: const GlassAppBarBackdrop(),
            title: const Text('Движок кастомизации'),
            actions: [
              IconButton(
                tooltip: 'Экспорт в Flutter / JSON',
                icon: const Icon(Icons.code),
                onPressed: _exportCodeDialog,
              ),
              IconButton(
                tooltip: 'Сохранить как свою тему',
                icon: const Icon(Icons.save_outlined),
                onPressed: _saveAsThemeDialog,
              ),
              if (!ov.isEmpty)
                IconButton(
                  tooltip: 'Сбросить правки',
                  icon: const Icon(Icons.restore),
                  onPressed: () {
                    tm.resetOverrides();
                    snack(context, 'Правки кастомизации сброшены');
                  },
                ),
            ],
            bottom: TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: const [
                Tab(
                  icon: Icon(Icons.touch_app_outlined, size: 18),
                  text: 'Интеракции',
                ),
                Tab(icon: Icon(Icons.blur_on, size: 18), text: 'Стиль и Линза'),
                Tab(
                  icon: Icon(Icons.rounded_corner, size: 18),
                  text: 'Геометрия',
                ),
                Tab(
                  icon: Icon(Icons.palette_outlined, size: 18),
                  text: 'Цвета',
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: _InteractivePlayground(),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    _buildInteractionsTab(context, tm, eff, ov),
                    _buildStyleLensTab(context, tm, eff, ov),
                    _buildGeometryTab(context, tm, eff, ov),
                    _buildColorsTab(context, tm, eff, ov),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInteractionsTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    final t = Theme.of(context);
    final inter = eff.interaction.clamped();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Отклик кнопки при нажатии',
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (opt, label) in const [
                      (ThemeButtonFeedback.scale, 'Сжатие'),
                      (ThemeButtonFeedback.bounce, 'Пружина'),
                      (ThemeButtonFeedback.glow, 'Свечение'),
                      (ThemeButtonFeedback.lift, 'Подъём'),
                      (ThemeButtonFeedback.wiggle, 'Наклон'),
                      (ThemeButtonFeedback.ripple, 'Ripple'),
                      (ThemeButtonFeedback.none, 'Статично'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: inter.buttonFeedback == opt,
                        onSelected:
                            (_) => tm.updateOverrides(
                              ov.copyWith(buttonFeedback: opt),
                            ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'Взаимодействие между соседними кнопками',
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Удерживайте кнопки на стенде выше, чтобы увидеть реакцию соседей',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (opt, label) in const [
                      (ThemeNeighborReaction.none, 'Независимо'),
                      (ThemeNeighborReaction.repel, 'Раздвигать'),
                      (ThemeNeighborReaction.magnetic, 'Притягивать'),
                      (ThemeNeighborReaction.dim, 'Приглушать'),
                      (ThemeNeighborReaction.wave, 'Волна'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: inter.neighborReaction == opt,
                        onSelected:
                            (_) => tm.updateOverrides(
                              ov.copyWith(neighborReaction: opt),
                            ),
                      ),
                  ],
                ),
                if (inter.neighborReaction != ThemeNeighborReaction.none) ...[
                  const SizedBox(height: 6),
                  _EngineSliderRow(
                    label: 'Амплитуда сдвига соседей',
                    valueLabel:
                        '${inter.neighborShiftPx.toStringAsFixed(1)} px',
                    value: inter.neighborShiftPx.clamp(0, 14),
                    min: 0,
                    max: 14,
                    divisions: 14,
                    onChanged:
                        (v) =>
                            tm.updateOverrides(ov.copyWith(neighborShiftPx: v)),
                  ),
                ],
                const Divider(height: 22),
                Text('Морфинг индикатора дока', style: t.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (opt, label) in const [
                      (ThemeDockMorph.slide, 'Скольжение'),
                      (ThemeDockMorph.stretch, 'Жидкое растяжение'),
                      (ThemeDockMorph.pop, 'Отскок'),
                      (ThemeDockMorph.fade, 'Затухание'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: inter.dockMorph == opt,
                        onSelected:
                            (_) =>
                                tm.updateOverrides(ov.copyWith(dockMorph: opt)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Форма индикатора дока', style: t.textTheme.titleSmall),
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
                const Divider(height: 22),
                Text('Виброотклик (Haptics)', style: t.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (h, label) in const [
                      (ThemeHapticStyle.none, 'Выкл'),
                      (ThemeHapticStyle.selection, 'Щелчок'),
                      (ThemeHapticStyle.light, 'Лёгкий'),
                      (ThemeHapticStyle.medium, 'Средний'),
                      (ThemeHapticStyle.heavy, 'Сильный'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: inter.haptics == h,
                        onSelected: (_) {
                          tm.updateOverrides(ov.copyWith(haptics: h));
                          triggerThemeHaptic(h);
                        },
                      ),
                  ],
                ),
                const Divider(height: 22),
                Text(
                  'Физика пружины и скорость',
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                _EngineSliderRow(
                  label: 'Жёсткость пружины (Stiffness)',
                  valueLabel: '${inter.springStiffness.round()}',
                  value: inter.springStiffness.clamp(100, 900),
                  min: 100,
                  max: 900,
                  divisions: 16,
                  onChanged:
                      (v) =>
                          tm.updateOverrides(ov.copyWith(springStiffness: v)),
                ),
                _EngineSliderRow(
                  label: 'Демпфирование (Damping)',
                  valueLabel: '${inter.springDamping.round()}',
                  value: inter.springDamping.clamp(6, 40),
                  min: 6,
                  max: 40,
                  divisions: 17,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(springDamping: v)),
                ),
                _EngineSliderRow(
                  label: 'Глубина сжатия при нажатии',
                  valueLabel: '${(eff.chrome.pressScale * 100).round()}%',
                  value: eff.chrome.pressScale.clamp(0.84, 1.0),
                  min: 0.84,
                  max: 1.0,
                  divisions: 16,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(pressScale: v)),
                ),
                _EngineSliderRow(
                  label: 'Скорость анимаций',
                  valueLabel:
                      eff.chrome.durationScale <= 0.05
                          ? 'Мгновенно'
                          : '${eff.chrome.durationScale.toStringAsFixed(1)}×',
                  value: eff.chrome.durationScale.clamp(0.0, 2.2),
                  min: 0.0,
                  max: 2.2,
                  divisions: 22,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(durationScale: v)),
                ),
                const Divider(height: 22),
                Text('Переключение вкладок', style: t.textTheme.titleSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (trOpt, label) in const [
                      (ThemeTabTransition.none, 'Мгновенно'),
                      (ThemeTabTransition.fade, 'Fade'),
                      (ThemeTabTransition.slide, 'Slide'),
                      (ThemeTabTransition.scaleFade, 'Scale + Fade'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: inter.tabTransition == trOpt,
                        onSelected:
                            (_) => tm.updateOverrides(
                              ov.copyWith(tabTransition: trOpt),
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
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStyleLensTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    final t = Theme.of(context);
    final isGlass = eff.effect == ThemeEffect.liquidGlass;
    final lens = eff.lens.clamped();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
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
                              borderWidth: brutal ? 2.2 : (glass ? 1.1 : 0.0),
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
                            (_) =>
                                tm.updateOverrides(ov.copyWith(pattern: pat)),
                      ),
                  ],
                ),
                const Divider(height: 22),
                _EngineSliderRow(
                  label: 'Непрозрачность карточек',
                  valueLabel: '${(eff.surfaceOpacity * 100).round()}%',
                  value: eff.surfaceOpacity.clamp(0.15, 1.0),
                  min: 0.15,
                  max: 1.0,
                  divisions: 17,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(surfaceOpacity: v)),
                ),
                if (isGlass) ...[
                  _EngineSliderRow(
                    label: 'Размытие стекла (Blur)',
                    valueLabel: '${eff.blurSigma.round()} px',
                    value: eff.blurSigma.clamp(0, 30),
                    min: 0,
                    max: 30,
                    divisions: 15,
                    onChanged:
                        (v) => tm.updateOverrides(ov.copyWith(blurSigma: v)),
                  ),
                  _EngineSliderRow(
                    label: 'Яркость блика (Specular)',
                    valueLabel: '${(eff.specularIntensity * 100).round()}%',
                    value: eff.specularIntensity.clamp(0, 1),
                    min: 0,
                    max: 1,
                    divisions: 20,
                    onChanged:
                        (v) => tm.updateOverrides(
                          ov.copyWith(specularIntensity: v),
                        ),
                  ),
                  const Divider(height: 22),
                  Text(
                    'Оптика шейдера (ThemeLens)',
                    style: t.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  _EngineSliderRow(
                    label: 'Ширина кромки преломления',
                    valueLabel: '${lens.width.round()} px',
                    value: lens.width.clamp(0, 64),
                    min: 0,
                    max: 64,
                    divisions: 32,
                    onChanged:
                        (v) => tm.updateOverrides(ov.copyWith(lensWidth: v)),
                  ),
                  _EngineSliderRow(
                    label: 'Сила преломления (Strength)',
                    valueLabel: '${lens.strength.round()} px',
                    value: lens.strength.clamp(0, 48),
                    min: 0,
                    max: 48,
                    divisions: 24,
                    onChanged:
                        (v) => tm.updateOverrides(ov.copyWith(lensStrength: v)),
                  ),
                  _EngineSliderRow(
                    label: 'Хроматическая аберрация',
                    valueLabel: '${(lens.chromatic * 100).round()}%',
                    value: lens.chromatic.clamp(0, 0.5),
                    min: 0,
                    max: 0.5,
                    divisions: 25,
                    onChanged:
                        (v) =>
                            tm.updateOverrides(ov.copyWith(lensChromatic: v)),
                  ),
                  _EngineSliderRow(
                    label: 'Угол блика фаски',
                    valueLabel: '${lens.highlightAngle.round()}°',
                    value: lens.highlightAngle.clamp(0, 360),
                    min: 0,
                    max: 360,
                    divisions: 24,
                    onChanged:
                        (v) => tm.updateOverrides(
                          ov.copyWith(lensHighlightAngle: v),
                        ),
                  ),
                  _EngineSliderRow(
                    label: 'Охват блика фаски',
                    valueLabel: '${(lens.highlightWidth * 100).round()}%',
                    value: lens.highlightWidth.clamp(0, 1),
                    min: 0,
                    max: 1,
                    divisions: 20,
                    onChanged:
                        (v) => tm.updateOverrides(
                          ov.copyWith(lensHighlightWidth: v),
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Профиль кривой преломления (5 точек)',
                    style: t.textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (label, pts) in _lensProfilePresets)
                        ActionChip(
                          label: Text(label),
                          onPressed:
                              () => tm.updateOverrides(
                                ov.copyWith(lensProfile: pts),
                              ),
                        ),
                    ],
                  ),
                  const Divider(height: 22),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.auto_awesome_outlined),
                    title: const Text('Живой световой фон'),
                    value: eff.ambientMotion,
                    onChanged:
                        (v) =>
                            tm.updateOverrides(ov.copyWith(ambientMotion: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.blur_circular),
                    title: const Text('Шейдер на каждой карточке'),
                    subtitle: const Text(
                      'Настоящее преломление на всех постах (выше нагрузка GPU)',
                    ),
                    value: eff.chrome.blurCards,
                    onChanged:
                        (v) => tm.updateOverrides(ov.copyWith(blurCards: v)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGeometryTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.dock_outlined),
                  title: const Text('Плавающая панель навигации'),
                  value: eff.floatingDock,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(floatingDock: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.format_align_center),
                  title: const Text('Заголовок AppBar по центру'),
                  value: eff.chrome.centerAppBarTitle,
                  onChanged:
                      (v) =>
                          tm.updateOverrides(ov.copyWith(centerAppBarTitle: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.text_fields),
                  title: const Text('CAPS-подписи в кнопках и доке'),
                  value: eff.typography.uppercaseLabels,
                  onChanged:
                      (v) =>
                          tm.updateOverrides(ov.copyWith(uppercaseLabels: v)),
                ),
                const Divider(),
                _EngineSliderRow(
                  label: 'Скругление карточек',
                  valueLabel: '${eff.borderRadius.round()} px',
                  value: eff.borderRadius.clamp(0, 32),
                  min: 0,
                  max: 32,
                  divisions: 16,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(borderRadius: v)),
                ),
                _EngineSliderRow(
                  label: 'Скругление кнопок',
                  valueLabel:
                      '${(eff.geometry.buttonRadius ?? eff.borderRadius * 0.85).round()} px',
                  value: (eff.geometry.buttonRadius ?? eff.borderRadius * 0.85)
                      .clamp(0, 28),
                  min: 0,
                  max: 28,
                  divisions: 14,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(buttonRadius: v)),
                ),
                _EngineSliderRow(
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
                _EngineSliderRow(
                  label: 'Толщина обводки',
                  valueLabel: eff.borderWidth.toStringAsFixed(1),
                  value: eff.borderWidth.clamp(0, 3.5),
                  min: 0,
                  max: 3.5,
                  divisions: 14,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(borderWidth: v)),
                ),
                _EngineSliderRow(
                  label: 'Полоска цитаты (BBCode)',
                  valueLabel:
                      '${(eff.geometry.quoteBorderWidth ?? 3.0).toStringAsFixed(1)} px',
                  value: (eff.geometry.quoteBorderWidth ?? 3.0).clamp(1, 8),
                  min: 1,
                  max: 8,
                  divisions: 14,
                  onChanged:
                      (v) =>
                          tm.updateOverrides(ov.copyWith(quoteBorderWidth: v)),
                ),
                _EngineSliderRow(
                  label: 'Масштаб шрифта темы',
                  valueLabel: '${(eff.typography.fontScale * 100).round()}%',
                  value: eff.typography.fontScale.clamp(0.85, 1.3),
                  min: 0.85,
                  max: 1.3,
                  divisions: 9,
                  onChanged:
                      (v) => tm.updateOverrides(ov.copyWith(fontScale: v)),
                ),
                _EngineSliderRow(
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
                      (v) => tm.updateOverrides(ov.copyWith(postDensity: v)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildColorsTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Акцентный цвет', style: t.textTheme.titleSmall),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in _engineSeeds)
                      GestureDetector(
                        onTap: () {
                          tm.updateOverrides(ov.copyWith(customSeedArgb: c));
                          widget.layout.value = widget.layout.value.copyWith(
                            seedColorArgb: c,
                          );
                        },
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(c),
                          child:
                              (ov.customSeedArgb ??
                                          eff.dark.seedColor ??
                                          widget.layout.value.seedColorArgb) ==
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
                      avatar: Icon(Icons.colorize, size: 16, color: cs.primary),
                      label: const Text('#HEX'),
                      onPressed: _customHexColorDialog,
                    ),
                  ],
                ),
                const Divider(height: 24),
                FilledButton.icon(
                  onPressed: _saveAsThemeDialog,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Сохранить сборку как свою тему'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _exportCodeDialog,
                  icon: const Icon(Icons.code),
                  label: const Text(
                    'Экспортировать код (Flutter .dart / JSON)',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Живая интерактивная песочница: здесь можно нажимать и удерживать кнопки,
/// переключать вкладки дока и сразу видеть взаимодействие между кнопками,
/// физику пружин, блик фаски и шейдер преломления.
class _InteractivePlayground extends StatefulWidget {
  const _InteractivePlayground();

  @override
  State<_InteractivePlayground> createState() => _InteractivePlaygroundState();
}

class _InteractivePlaygroundState extends State<_InteractivePlayground> {
  int _btn = 0;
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
        height: 196,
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
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  LiquidGlassSurface(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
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
                                width: 24,
                                height: 24,
                                color: cs.primary.withValues(alpha: 0.25),
                                alignment: Alignment.center,
                                child: Icon(
                                  Icons.auto_fix_high,
                                  size: 14,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${ext.effect.name} · ${ext.interaction.buttonFeedback.name} · ${ext.interaction.neighborReaction.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        InteractiveButtonGroup(
                          items: [
                            (
                              icon: Icons.bolt,
                              label: 'Кнопка 1',
                              selected: _btn == 0,
                              onTap: () => setState(() => _btn = 0),
                            ),
                            (
                              icon: Icons.auto_awesome,
                              label: 'Кнопка 2',
                              selected: _btn == 1,
                              onTap: () => setState(() => _btn = 1),
                            ),
                            (
                              icon: Icons.tune,
                              label: 'Кнопка 3',
                              selected: _btn == 2,
                              onTap: () => setState(() => _btn = 2),
                            ),
                          ],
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

class _EngineSliderRow extends StatelessWidget {
  const _EngineSliderRow({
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
