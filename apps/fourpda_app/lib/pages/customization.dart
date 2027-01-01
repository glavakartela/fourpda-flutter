import 'dart:convert';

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
  0xFF1A1C24, // Obsidian
  0xFF000000, // Pure Black
  0xFFF4F6FA, // Soft White
];

const List<(String, List<double>)> _lensProfilePresets = [
  ('Классика (k²)', [0.0, 0.0625, 0.25, 0.5625, 1.0]),
  ('Линейная', [0.0, 0.25, 0.5, 0.75, 1.0]),
  ('Резкая кромка', [0.0, 0.02, 0.1, 0.45, 1.0]),
  ('Мягкая линза', [0.0, 0.2, 0.55, 0.85, 1.0]),
  ('Капля (Liquid)', [0.0, 0.12, 0.42, 0.78, 1.0]),
];

const String _liquidStarterDart = '''
// Шаблон темы Liquid Glass (можно менять любую строчку и сразу смотреть превью)
final theme = AppThemePack(
  id: 'my_liquid_glass',
  name: 'My Liquid Glass',
  author: 'Custom',
  effect: ThemeEffect.liquidGlass,
  blurSigma: 22.0,
  surfaceOpacity: 0.28,
  borderRadius: 22.0,
  borderWidth: 1.1,
  specularIntensity: 0.85,
  ambientMotion: true,
  floatingDock: true,
  dark: ThemePalette(
    seedColor: Color(0xFF4CC9F0),
    gradientColors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
    quoteBorderColor: Color(0xFF4CC9F0),
    dockActiveColor: Color(0xFF72EFDD),
    dockIndicatorColor: Color(0xFF4CC9F0),
  ),
  light: ThemePalette(
    seedColor: Color(0xFF2962FF),
    gradientColors: [Color(0xFFE0EAFC), Color(0xFFCFDEF3)],
    quoteBorderColor: Color(0xFF2962FF),
    dockActiveColor: Color(0xFF2962FF),
    dockIndicatorColor: Color(0xFF2962FF),
  ),
  lens: ThemeLens(
    width: 20.0,
    strength: 16.0,
    chromatic: 0.12,
    profile: [0.0, 0.12, 0.42, 0.78, 1.0],
    highlightAngle: 135.0,
    highlightWidth: 0.45,
  ),
  interaction: ThemeInteraction(
    buttonFeedback: ThemeButtonFeedback.bounce,
    neighborReaction: ThemeNeighborReaction.repel,
    neighborShiftPx: 6.0,
    dockMorph: ThemeDockMorph.stretch,
    haptics: ThemeHapticStyle.selection,
    springStiffness: 420.0,
    springDamping: 20.0,
  ),
);
''';

/// Элементы («местечки») интерфейса, которые можно нажать на живом превью
/// и отредактировать индивидуально.
enum _InspectTarget {
  appbar('AppBar', Icons.web_asset_outlined),
  canvas('Фон', Icons.wallpaper_outlined),
  card('Карточка', Icons.crop_square_outlined),
  avatar('Аватар', Icons.account_circle_outlined),
  quote('Цитата', Icons.format_quote),
  code('Код', Icons.code),
  spoiler('Спойлер', Icons.unfold_more),
  button('Кнопки', Icons.smart_button),
  input('Поле', Icons.text_fields),
  dock('Док', Icons.dock_outlined);

  const _InspectTarget(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Экран «Движок кастомизации» — интерактивная студия создания тем:
/// - многоэкранное живое превью (Пост / Док и Кнопки / Форма) с режимом
///   «Выбор места» (нажми на любой элемент — редактируй именно его);
/// - 5 вкладок: «Инспектор», «Код Live» (Flutter `.dart` / JSON с живым
///   предпросмотром), «Интеракции», «Стиль и Линза», «Геометрия»;
/// - сохранение как пользовательской темы и экспорт кода.
class CustomizationEnginePage extends StatefulWidget {
  const CustomizationEnginePage({super.key, required this.layout});
  final ValueNotifier<AppLayout> layout;

  @override
  State<CustomizationEnginePage> createState() =>
      _CustomizationEnginePageState();
}

class _CustomizationEnginePageState extends State<CustomizationEnginePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);
  final TextEditingController _codeCtrl = TextEditingController();

  _InspectTarget _selectedSpot = _InspectTarget.card;
  int _previewScene = 0; // 0 = Пост, 1 = Док и Кнопки, 2 = Форма
  bool _inspectMode = true;
  String _codeFormat = 'dart'; // 'dart' | 'json'
  String? _codeError;
  bool _codeDirty = false;

  @override
  void initState() {
    super.initState();
    _syncCodeFromEffective();
    _tabs.addListener(_onTabChange);
  }

  void _onTabChange() {
    if (_tabs.indexIsChanging) return;
    // При переходе на «Инспектор» включаем режим выбора места; на «Интеракции»
    // выключаем, чтобы можно было свободно тянуть жидкий док и нажимать кнопки.
    setState(() {
      if (_tabs.index == 0) {
        _inspectMode = true;
      } else if (_tabs.index == 2) {
        _inspectMode = false;
        _previewScene = 1;
      } else if (_tabs.index == 1 && !_codeDirty) {
        _syncCodeFromEffective();
      }
    });
  }

  void _syncCodeFromEffective() {
    final eff = ThemeManager.instance.effectivePack;
    _codeCtrl.text =
        _codeFormat == 'dart' ? eff.toFlutterDart() : eff.toPrettyJson();
    _codeError = null;
    _codeDirty = false;
  }

  void _validateCode(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _codeDirty = true;
        _codeError = 'Код пуст';
      });
      return;
    }
    try {
      if (_codeFormat == 'json' || trimmed.startsWith('{')) {
        AppThemePack.fromJson(jsonDecode(trimmed));
      } else {
        parseFlutterThemeSource(trimmed);
      }
      setState(() {
        _codeDirty = true;
        _codeError = null;
      });
    } catch (e) {
      setState(() {
        _codeDirty = true;
        _codeError = formatUserError(e);
      });
    }
  }

  void _applyLiveCode() {
    try {
      ThemeManager.instance.applyLiveCode(
        _codeCtrl.text,
        preferDart: _codeFormat == 'dart',
      );
      setState(() {
        _codeError = null;
        _codeDirty = false;
      });
      snack(context, 'Код темы применён в живое превью');
    } catch (e) {
      setState(() => _codeError = formatUserError(e));
      snack(context, 'Ошибка разбора: ${formatUserError(e)}');
    }
  }

  void _selectSpot(_InspectTarget target) {
    setState(() {
      _selectedSpot = target;
      if (target == _InspectTarget.dock || target == _InspectTarget.button) {
        _previewScene = 1;
      } else if (target == _InspectTarget.input) {
        _previewScene = 2;
      } else if (target == _InspectTarget.quote ||
          target == _InspectTarget.code ||
          target == _InspectTarget.spoiler ||
          target == _InspectTarget.avatar) {
        _previewScene = 0;
      }
    });
    if (_tabs.index != 0) _tabs.animateTo(0);
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChange);
    _tabs.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAsThemeDialog() async {
    final ctrl = TextEditingController(
      text:
          ThemeManager.instance.effectivePack.builtIn
              ? ''
              : ThemeManager.instance.effectivePack.name,
    );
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

  Future<void> _pickHexForKey(
    String title,
    int? currentArgb,
    ValueChanged<int> onPicked,
  ) async {
    final hex = ((currentArgb ?? 0xFF4355B9) & 0xFFFFFF)
        .toRadixString(16)
        .toUpperCase()
        .padLeft(6, '0');
    final ctrl = TextEditingController(text: '#$hex');
    final picked = await showDialog<int>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(title),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Цвет (#RRGGBB или #AARRGGBB)',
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
    if (picked != null) onPicked(picked);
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
                tooltip: 'Сохранить как свою тему',
                icon: const Icon(Icons.save_outlined),
                onPressed: _saveAsThemeDialog,
              ),
              if (!ov.isEmpty || tm.hasDraft)
                IconButton(
                  tooltip: 'Сбросить правки',
                  icon: const Icon(Icons.restore),
                  onPressed: () {
                    tm.resetOverrides();
                    _syncCodeFromEffective();
                    snack(context, 'Правки кастомизации сброшены');
                  },
                ),
            ],
            bottom: TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: const [
                Tab(icon: Icon(Icons.ads_click, size: 18), text: 'Инспектор'),
                Tab(icon: Icon(Icons.code, size: 18), text: 'Код Live'),
                Tab(
                  icon: Icon(Icons.touch_app_outlined, size: 18),
                  text: 'Интеракции',
                ),
                Tab(icon: Icon(Icons.blur_on, size: 18), text: 'Стиль и Линза'),
                Tab(
                  icon: Icon(Icons.rounded_corner, size: 18),
                  text: 'Геометрия',
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: _InteractiveStudioPreview(
                  scene: _previewScene,
                  inspectMode: _inspectMode,
                  selectedSpot: _selectedSpot,
                  onSceneChanged: (s) => setState(() => _previewScene = s),
                  onToggleInspect:
                      () => setState(() => _inspectMode = !_inspectMode),
                  onSpotTapped: _selectSpot,
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    _buildInspectorTab(context, tm, eff, ov),
                    _buildLiveCodeTab(context, tm, eff),
                    _buildInteractionsTab(context, tm, eff, ov),
                    _buildStyleLensTab(context, tm, eff, ov),
                    _buildGeometryTab(context, tm, eff, ov),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // =========================================================================
  // Вкладка 1: Инспектор «каждого местечка»
  // =========================================================================
  Widget _buildInspectorTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final spot in _InspectTarget.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: Icon(spot.icon, size: 16),
                    label: Text(spot.label),
                    selected: _selectedSpot == spot,
                    onSelected: (_) => _selectSpot(spot),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ThemedCard(
          containsControls: true,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(_selectedSpot.icon, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Настройка: ${_selectedSpot.label}',
                        style: t.textTheme.titleMedium,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        _syncCodeFromEffective();
                        _tabs.animateTo(1);
                      },
                      icon: const Icon(Icons.code, size: 16),
                      label: const Text('В код'),
                    ),
                  ],
                ),
                const Divider(height: 18),
                ..._buildSpotControls(context, tm, eff, ov, _selectedSpot),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildSpotControls(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
    _InspectTarget spot,
  ) {
    Widget colorRow(String label, String key) {
      final cur = ov.paletteColors[key];
      return _ColorTokenEditor(
        label: label,
        currentArgb: cur,
        onSelect: (argb) => tm.updateOverrides(ov.withPaletteColor(key, argb)),
        onClear: () => tm.updateOverrides(ov.withPaletteColor(key, null)),
        onHexTap:
            () => _pickHexForKey(
              label,
              cur,
              (argb) => tm.updateOverrides(ov.withPaletteColor(key, argb)),
            ),
      );
    }

    switch (spot) {
      case _InspectTarget.appbar:
        return [
          colorRow('Фон верхней панели (AppBar)', 'appBarBackground'),
          const SizedBox(height: 10),
          colorRow('Текст и иконки AppBar', 'appBarForeground'),
          const SizedBox(height: 10),
          ThemedSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Заголовок по центру'),
            value: eff.chrome.centerAppBarTitle,
            onChanged:
                (v) => tm.updateOverrides(ov.copyWith(centerAppBarTitle: v)),
          ),
          _EngineSliderRow(
            label: 'Высота AppBar',
            valueLabel: '${(eff.geometry.appBarHeight ?? 56).round()} px',
            value: (eff.geometry.appBarHeight ?? 56).clamp(44, 80),
            min: 44,
            max: 80,
            divisions: 18,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(appBarHeight: v)),
          ),
        ];
      case _InspectTarget.canvas:
        return [
          colorRow('Основной фон экрана', 'scaffoldBackground'),
          const SizedBox(height: 10),
          colorRow('Градиент фона: начало', 'gradientStart'),
          const SizedBox(height: 10),
          colorRow('Градиент фона: конец', 'gradientEnd'),
          const SizedBox(height: 10),
          Text(
            'Текстура холста',
            style: Theme.of(context).textTheme.labelLarge,
          ),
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
                      (_) => tm.updateOverrides(ov.copyWith(pattern: pat)),
                ),
            ],
          ),
          ThemedSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Живой световой фон (Aurora)'),
            value: eff.ambientMotion,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(ambientMotion: v)),
          ),
        ];
      case _InspectTarget.card:
        return [
          colorRow('Фон карточки', 'cardBackground'),
          const SizedBox(height: 10),
          colorRow('Цвет обводки карточки', 'cardBorderColor'),
          const SizedBox(height: 10),
          colorRow('Цвет тени', 'shadowColor'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Скругление карточки',
            valueLabel: '${eff.borderRadius.round()} px',
            value: eff.borderRadius.clamp(0, 32),
            min: 0,
            max: 32,
            divisions: 16,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(borderRadius: v)),
          ),
          _EngineSliderRow(
            label: 'Толщина обводки',
            valueLabel: eff.borderWidth.toStringAsFixed(1),
            value: eff.borderWidth.clamp(0, 3.5),
            min: 0,
            max: 3.5,
            divisions: 14,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(borderWidth: v)),
          ),
          _EngineSliderRow(
            label: 'Непрозрачность поверхности',
            valueLabel: '${(eff.surfaceOpacity * 100).round()}%',
            value: eff.surfaceOpacity.clamp(0.15, 1.0),
            min: 0.15,
            max: 1.0,
            divisions: 17,
            onChanged:
                (v) => tm.updateOverrides(ov.copyWith(surfaceOpacity: v)),
          ),
        ];
      case _InspectTarget.avatar:
        return [
          colorRow('Акцентный цвет (Seed)', 'seedColor'),
          const SizedBox(height: 10),
          colorRow('Основной цвет (Primary)', 'primary'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Форма аватара (Квадрат → Круг)',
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
        ];
      case _InspectTarget.quote:
        return [
          colorRow('Фон цитаты BBCode', 'quoteBackground'),
          const SizedBox(height: 10),
          colorRow('Полоска цитаты', 'quoteBorderColor'),
          const SizedBox(height: 10),
          colorRow('Текст цитаты', 'quoteTextColor'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Толщина полоски цитаты',
            valueLabel:
                '${(eff.geometry.quoteBorderWidth ?? 3.0).toStringAsFixed(1)} px',
            value: (eff.geometry.quoteBorderWidth ?? 3.0).clamp(1, 8),
            min: 1,
            max: 8,
            divisions: 14,
            onChanged:
                (v) => tm.updateOverrides(ov.copyWith(quoteBorderWidth: v)),
          ),
          _EngineSliderRow(
            label: 'Скругление цитаты',
            valueLabel: '${(eff.geometry.quoteRadius ?? 6).round()} px',
            value: (eff.geometry.quoteRadius ?? 6).clamp(0, 22),
            min: 0,
            max: 22,
            divisions: 11,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(quoteRadius: v)),
          ),
        ];
      case _InspectTarget.code:
        return [
          colorRow('Фон блока кода', 'codeBackground'),
          const SizedBox(height: 10),
          colorRow('Текст кода', 'codeTextColor'),
          const SizedBox(height: 10),
          colorRow('Рамка блока кода', 'codeBorderColor'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Скругление блока кода',
            valueLabel: '${(eff.geometry.codeRadius ?? 6).round()} px',
            value: (eff.geometry.codeRadius ?? 6).clamp(0, 22),
            min: 0,
            max: 22,
            divisions: 11,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(codeRadius: v)),
          ),
        ];
      case _InspectTarget.spoiler:
        return [
          colorRow('Фон спойлера', 'spoilerBackground'),
          const SizedBox(height: 10),
          colorRow('Рамка спойлера', 'spoilerBorderColor'),
          const SizedBox(height: 10),
          colorRow('Цвет ссылок в посте', 'linkColor'),
        ];
      case _InspectTarget.button:
        return [
          colorRow('Фон кнопок', 'buttonBackground'),
          const SizedBox(height: 10),
          colorRow('Текст кнопок', 'buttonForeground'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Скругление кнопок',
            valueLabel:
                '${(eff.geometry.buttonRadius ?? eff.borderRadius * 0.85).round()} px',
            value: (eff.geometry.buttonRadius ?? eff.borderRadius * 0.85).clamp(
              0,
              28,
            ),
            min: 0,
            max: 28,
            divisions: 14,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(buttonRadius: v)),
          ),
          const SizedBox(height: 6),
          Text(
            'Реакция соседних кнопок',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (opt, label) in const [
                (ThemeNeighborReaction.none, 'Нет'),
                (ThemeNeighborReaction.repel, 'Раздвигать'),
                (ThemeNeighborReaction.magnetic, 'Притягивать'),
                (ThemeNeighborReaction.dim, 'Приглушать'),
                (ThemeNeighborReaction.wave, 'Волна'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: eff.interaction.neighborReaction == opt,
                  onSelected:
                      (_) => tm.updateOverrides(
                        ov.copyWith(neighborReaction: opt),
                      ),
                ),
            ],
          ),
        ];
      case _InspectTarget.input:
        return [
          colorRow('Фон поля ввода', 'inputBackground'),
          const SizedBox(height: 10),
          colorRow('Рамка поля ввода', 'inputBorderColor'),
          const SizedBox(height: 10),
          _EngineSliderRow(
            label: 'Скругление поля ввода',
            valueLabel: '${(eff.geometry.inputRadius ?? 12).round()} px',
            value: (eff.geometry.inputRadius ?? 12).clamp(0, 28),
            min: 0,
            max: 28,
            divisions: 14,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(inputRadius: v)),
          ),
        ];
      case _InspectTarget.dock:
        return [
          colorRow('Фон панели дока', 'dockBackground'),
          const SizedBox(height: 10),
          colorRow('Активная иконка дока', 'dockActiveColor'),
          const SizedBox(height: 10),
          colorRow('Цвет жидкой капли / индикатора', 'dockIndicatorColor'),
          const SizedBox(height: 10),
          ThemedSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Плавающий док-капсула'),
            value: eff.floatingDock,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(floatingDock: v)),
          ),
          _EngineSliderRow(
            label: 'Высота дока',
            valueLabel: '${(eff.geometry.dockHeight ?? 62).round()} px',
            value: (eff.geometry.dockHeight ?? 62).clamp(48, 84),
            min: 48,
            max: 84,
            divisions: 18,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(dockHeight: v)),
          ),
          _EngineSliderRow(
            label: 'Скругление дока',
            valueLabel: '${(eff.geometry.dockRadius ?? 28).round()} px',
            value: (eff.geometry.dockRadius ?? 28).clamp(0, 40),
            min: 0,
            max: 40,
            divisions: 20,
            onChanged: (v) => tm.updateOverrides(ov.copyWith(dockRadius: v)),
          ),
        ];
    }
  }

  // =========================================================================
  // Вкладка 2: Live Code IDE (Flutter .dart / JSON + мгновенное превью)
  // =========================================================================
  Widget _buildLiveCodeTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
  ) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final hasErr = _codeError != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        ThemedCard(
          containsControls: true,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ThemedSegmented<String>(
                        items: const [
                          ThemedSegmentItem(
                            value: 'dart',
                            icon: Icons.flutter_dash,
                            label: 'Flutter (.dart)',
                          ),
                          ThemedSegmentItem(
                            value: 'json',
                            icon: Icons.data_object,
                            label: 'JSON',
                          ),
                        ],
                        selected: _codeFormat,
                        onChanged: (v) {
                          setState(() {
                            _codeFormat = v;
                            _syncCodeFromEffective();
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      onPressed: hasErr ? null : _applyLiveCode,
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: const Text('Применить в превью'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(_syncCodeFromEffective);
                        snack(context, 'Код обновлён из визуальных настроек');
                      },
                      icon: const Icon(Icons.sync, size: 16),
                      label: const Text('Из визуала'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _codeFormat = 'dart';
                          _codeCtrl.text = _liquidStarterDart;
                          _codeDirty = true;
                          _codeError = null;
                        });
                        _applyLiveCode();
                      },
                      icon: const Icon(Icons.water_drop_outlined, size: 16),
                      label: const Text('Шаблон Liquid Glass'),
                    ),
                    IconButton(
                      tooltip: 'Копировать код',
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed:
                          () => copyText(
                            context,
                            _codeCtrl.text,
                            _codeFormat == 'dart'
                                ? 'theme.dart скопирован'
                                : 'theme.json скопирован',
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color:
                        hasErr
                            ? cs.errorContainer
                            : cs.secondaryContainer.withValues(alpha: 0.6),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        hasErr
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        size: 16,
                        color:
                            hasErr
                                ? cs.onErrorContainer
                                : cs.onSecondaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          hasErr
                              ? _codeError!
                              : (_codeDirty
                                  ? 'Код валиден — нажмите «Применить в превью»'
                                  : 'Синхронизировано с живым превью'),
                          style: t.textTheme.labelSmall?.copyWith(
                            color:
                                hasErr
                                    ? cs.onErrorContainer
                                    : cs.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _codeCtrl,
                  minLines: 12,
                  maxLines: 22,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: _validateCode,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.35,
                  ),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Пишите AppThemePack(...) на Flutter или JSON...',
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _saveAsThemeDialog,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Сохранить как пользовательскую тему'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // Вкладка 3: Интеракции, пружины и жидкий док
  // =========================================================================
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
        ThemedCard(
          containsControls: true,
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
                  'Удерживайте кнопки или ведите пальцем по жидкому доку на стенде выше',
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
                Text(
                  'Физика жидкой капли дока (2 пружины)',
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (opt, label) in const [
                      (ThemeDockMorph.stretch, 'Жидкое растяжение'),
                      (ThemeDockMorph.slide, 'Скольжение'),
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
                      (ThemeDockIndicator.pill, 'Жидкая капля'),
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

  // =========================================================================
  // Вкладка 4: Стиль поверхностей и оптика Liquid Glass (ThemeLens)
  // =========================================================================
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
        ThemedCard(
          containsControls: true,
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
                              specularIntensity: glass ? 0.82 : 0.0,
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
                    label: 'Яркость блика и каустики (Specular)',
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
                    label: 'Хроматическая дисперсия R/B',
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
                  ThemedSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.auto_awesome_outlined),
                    title: const Text('Живой световой фон'),
                    value: eff.ambientMotion,
                    onChanged:
                        (v) =>
                            tm.updateOverrides(ov.copyWith(ambientMotion: v)),
                  ),
                  ThemedSwitchTile(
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

  // =========================================================================
  // Вкладка 5: Общая геометрия, типографика и палитра
  // =========================================================================
  Widget _buildGeometryTab(
    BuildContext context,
    ThemeManager tm,
    AppThemePack eff,
    ThemeOverrides ov,
  ) {
    final t = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      children: [
        ThemedCard(
          containsControls: true,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Базовый акцент темы', style: t.textTheme.titleSmall),
                const SizedBox(height: 8),
                _ColorTokenEditor(
                  label: 'Seed-цвет',
                  currentArgb:
                      ov.customSeedArgb ??
                      eff.dark.seedColor ??
                      widget.layout.value.seedColorArgb,
                  onSelect: (c) {
                    tm.updateOverrides(ov.copyWith(customSeedArgb: c));
                    widget.layout.value = widget.layout.value.copyWith(
                      seedColorArgb: c,
                    );
                  },
                  onClear:
                      () => tm.updateOverrides(ov.copyWith(clearSeed: true)),
                  onHexTap:
                      () => _pickHexForKey(
                        'Свой HEX-цвет темы',
                        ov.customSeedArgb ?? widget.layout.value.seedColorArgb,
                        (c) {
                          tm.updateOverrides(ov.copyWith(customSeedArgb: c));
                          widget.layout.value = widget.layout.value.copyWith(
                            seedColorArgb: c,
                          );
                        },
                      ),
                ),
                const Divider(height: 22),
                ThemedSwitchTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.text_fields),
                  title: const Text('CAPS-подписи в кнопках и доке'),
                  value: eff.typography.uppercaseLabels,
                  onChanged:
                      (v) =>
                          tm.updateOverrides(ov.copyWith(uppercaseLabels: v)),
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
                const Divider(height: 20),
                FilledButton.icon(
                  onPressed: _saveAsThemeDialog,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Сохранить сборку как свою тему'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Интерактивный мини-экран предпросмотра с 3 сценами («Пост», «Док и Кнопки»,
/// «Форма») и режимом «Выбор места» для точечного клика по любому элементу.
class _InteractiveStudioPreview extends StatefulWidget {
  const _InteractiveStudioPreview({
    required this.scene,
    required this.inspectMode,
    required this.selectedSpot,
    required this.onSceneChanged,
    required this.onToggleInspect,
    required this.onSpotTapped,
  });

  final int scene;
  final bool inspectMode;
  final _InspectTarget selectedSpot;
  final ValueChanged<int> onSceneChanged;
  final VoidCallback onToggleInspect;
  final ValueChanged<_InspectTarget> onSpotTapped;

  @override
  State<_InteractiveStudioPreview> createState() =>
      _InteractiveStudioPreviewState();
}

class _InteractiveStudioPreviewState extends State<_InteractiveStudioPreview> {
  int _btn = 0;
  int _tab = 0;

  Widget _zone({required _InspectTarget spot, required Widget child}) {
    final selected = widget.inspectMode && widget.selectedSpot == spot;
    final cs = Theme.of(context).colorScheme;
    if (!widget.inspectMode) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onSpotTapped(spot),
      child: AbsorbPointer(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration:
              selected
                  ? BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cs.primary, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.32),
                        blurRadius: 10,
                      ),
                    ],
                  )
                  : null,
          child: child,
        ),
      ),
    );
  }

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

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final (idx, label) in const [
              (0, 'Пост'),
              (1, 'Док и Кнопки'),
              (2, 'Форма'),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: widget.scene == idx,
                  onSelected: (_) => widget.onSceneChanged(idx),
                ),
              ),
            const Spacer(),
            FilterChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                widget.inspectMode ? Icons.ads_click : Icons.touch_app,
                size: 14,
              ),
              label: Text(
                widget.inspectMode ? 'Выбор места' : 'Тест',
                style: const TextStyle(fontSize: 12),
              ),
              selected: widget.inspectMode,
              onSelected: (_) => widget.onToggleInspect(),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(
            ext.resolvedCardRadius.clamp(6, 26),
          ),
          child: GestureDetector(
            onTap:
                widget.inspectMode
                    ? () => widget.onSpotTapped(_InspectTarget.canvas)
                    : null,
            child: SizedBox(
              height: 204,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color:
                          ext.palette.background != null
                              ? Color(ext.palette.background!)
                              : null,
                      gradient:
                          ext.palette.background != null &&
                                  ext.gradientColors.length < 2
                              ? null
                              : LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  for (final c in bgColors)
                                    c.withValues(alpha: dark ? 0.85 : 0.72),
                                ],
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
                        color: cs.primary.withValues(alpha: 0.48),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -12,
                    bottom: -24,
                    child: Container(
                      width: 126,
                      height: 126,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: cs.tertiary.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: _buildSceneBody(context, ext, t, cs),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSceneBody(
    BuildContext context,
    FourpdaThemeExt ext,
    ThemeData t,
    ColorScheme cs,
  ) {
    if (widget.scene == 0) {
      final appBg =
          ext.palette.appBarColor != null
              ? Color(ext.palette.appBarColor!)
              : (ext.isGlass
                  ? cs.surface.withValues(alpha: 0.45)
                  : cs.surfaceContainer);
      final appFg =
          ext.palette.appBarTextColor != null
              ? Color(ext.palette.appBarTextColor!)
              : cs.onSurface;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _zone(
            spot: _InspectTarget.appbar,
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: appBg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment:
                  ext.chrome.centerAppBarTitle
                      ? Alignment.center
                      : Alignment.centerLeft,
              child: Text(
                '4PDA · Обсуждение темы',
                style: t.textTheme.labelMedium?.copyWith(
                  color: appFg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _zone(
              spot: _InspectTarget.card,
              child: LiquidGlassSurface(
                elevated: true,
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        _zone(
                          spot: _InspectTarget.avatar,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              ext.resolvedAvatarRadius.clamp(0, 14),
                            ),
                            child: Container(
                              width: 24,
                              height: 24,
                              color: cs.primary,
                              alignment: Alignment.center,
                              child: Text(
                                '4P',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'glavakartela · Liquid Glass',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    _zone(
                      spot: _InspectTarget.quote,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: ext.quoteBg(cs),
                          borderRadius: BorderRadius.circular(
                            ext.resolvedQuoteRadius,
                          ),
                          border: Border(
                            left: BorderSide(
                              color: ext.quoteBorder(cs),
                              width: ext.resolvedQuoteBorderWidth,
                            ),
                          ),
                        ),
                        child: Text(
                          'Цитата — нажми для правки цвета и полоски',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: ext.quoteText(cs),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _zone(
                            spot: _InspectTarget.code,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: ext.codeBg(cs),
                                borderRadius: BorderRadius.circular(
                                  ext.resolvedCodeRadius,
                                ),
                                border:
                                    ext.codeBorder(cs) != null
                                        ? Border.all(color: ext.codeBorder(cs)!)
                                        : null,
                              ),
                              child: Text(
                                'code: blur=22',
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  color: ext.codeText(cs) ?? cs.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _zone(
                            spot: _InspectTarget.spoiler,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: ext.spoilerBg(cs),
                                borderRadius: BorderRadius.circular(
                                  ext.resolvedSpoilerRadius,
                                ),
                                border: Border.all(
                                  color: ext.spoilerBorder(cs),
                                ),
                              ),
                              child: Text(
                                '▸ Спойлер + ссылка',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.labelSmall?.copyWith(
                                  color: ext.linkColor(cs),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (widget.scene == 1) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _zone(
            spot: _InspectTarget.button,
            child: LiquidGlassSurface(
              elevated: true,
              padding: const EdgeInsets.all(10),
              child: InteractiveButtonGroup(
                items: [
                  (
                    icon: Icons.thumb_up_outlined,
                    label: 'Плюс',
                    selected: _btn == 0,
                    onTap: () => setState(() => _btn = 0),
                  ),
                  (
                    icon: Icons.format_quote,
                    label: 'Цитата',
                    selected: _btn == 1,
                    onTap: () => setState(() => _btn = 1),
                  ),
                  (
                    icon: Icons.reply,
                    label: 'Ответ',
                    selected: _btn == 2,
                    onTap: () => setState(() => _btn = 2),
                  ),
                ],
              ),
            ),
          ),
          Text(
            widget.inspectMode
                ? 'Нажмите на кнопки или док, чтобы настроить их'
                : 'Перетаскивайте каплю по доку пальцем — две пружины в действии',
            style: t.textTheme.labelSmall?.copyWith(color: cs.onSurface),
          ),
          _zone(
            spot: _InspectTarget.dock,
            child: LiquidGlassNavBar(
              floating: false,
              pillShape: true,
              showLabels: false,
              selectedIndex: _tab,
              onSelected: (i) => setState(() => _tab = i),
              destinations: const [
                GlassNavDestination(
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home,
                  label: 'Лента',
                ),
                GlassNavDestination(
                  icon: Icons.forum_outlined,
                  selectedIcon: Icons.forum,
                  label: 'Форум',
                ),
                GlassNavDestination(
                  icon: Icons.star_outline,
                  selectedIcon: Icons.star,
                  label: 'Избр.',
                ),
                GlassNavDestination(
                  icon: Icons.mail_outline,
                  selectedIcon: Icons.mail,
                  label: 'QMS',
                ),
              ],
            ),
          ),
        ],
      );
    }

    // Scene 2: Форма / Ввод / Кнопки
    return Center(
      child: _zone(
        spot: _InspectTarget.card,
        child: LiquidGlassSurface(
          elevated: true,
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _zone(
                spot: _InspectTarget.input,
                child: TextField(
                  readOnly: widget.inspectMode,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor:
                        ext.palette.inputBackground != null
                            ? Color(ext.palette.inputBackground!)
                            : null,
                    hintText: 'Поле ввода ответа (нажми для настройки)',
                    prefixIcon: const Icon(Icons.edit_outlined, size: 18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        ext.resolvedInputRadius,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _zone(
                spot: _InspectTarget.button,
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              ext.palette.buttonBackground != null
                                  ? Color(ext.palette.buttonBackground!)
                                  : null,
                          foregroundColor:
                              ext.palette.buttonTextColor != null
                                  ? Color(ext.palette.buttonTextColor!)
                                  : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              ext.resolvedButtonRadius,
                            ),
                          ),
                        ),
                        onPressed: () {},
                        icon: const Icon(Icons.send, size: 16),
                        label: Text(ext.formatLabel('Отправить')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            ext.resolvedButtonRadius,
                          ),
                        ),
                      ),
                      onPressed: () {},
                      child: Text(ext.formatLabel('Превью')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorTokenEditor extends StatelessWidget {
  const _ColorTokenEditor({
    required this.label,
    required this.currentArgb,
    required this.onSelect,
    required this.onClear,
    required this.onHexTap,
  });

  final String label;
  final int? currentArgb;
  final ValueChanged<int> onSelect;
  final VoidCallback onClear;
  final VoidCallback onHexTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final hexLabel =
        currentArgb == null
            ? 'По умолчанию'
            : '#${(currentArgb! & 0xFFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: t.textTheme.labelLarge)),
            Text(
              hexLabel,
              style: t.textTheme.labelSmall?.copyWith(
                fontFamily: 'monospace',
                color: cs.onSurfaceVariant,
              ),
            ),
            if (currentArgb != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Сбросить цвет',
                icon: const Icon(Icons.close, size: 16),
                onPressed: onClear,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final c in _engineSeeds)
              GestureDetector(
                onTap: () => onSelect(c),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          currentArgb == c
                              ? cs.onSurface
                              : cs.outlineVariant.withValues(alpha: 0.6),
                      width: currentArgb == c ? 2.2 : 1,
                    ),
                  ),
                  child:
                      currentArgb == c
                          ? Icon(
                            Icons.check,
                            size: 14,
                            color:
                                Color(c).computeLuminance() > 0.55
                                    ? Colors.black
                                    : Colors.white,
                          )
                          : null,
                ),
              ),
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(Icons.colorize, size: 14, color: cs.primary),
              label: const Text('#HEX', style: TextStyle(fontSize: 12)),
              onPressed: onHexTap,
            ),
          ],
        ),
      ],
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

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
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
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        ThemedSlider(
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
