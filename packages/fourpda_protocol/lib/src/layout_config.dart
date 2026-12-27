import 'dart:math';

/// Модель кастомизации интерфейса: чистый Dart, без Flutter, чтобы её
/// можно было тестировать и хранить как JSON. Цвета: ARGB в int.

enum DockPosition { bottom, top, start, end }

enum ThemeChoice { system, light, dark }

/// Известные разделы дока. Порядок здесь = порядок по умолчанию.
const List<String> knownDockItems = [
  'home',
  'forum',
  'favorites',
  'qms',
  'profile',
];

class DockItem {
  const DockItem(this.id, {this.visible = true, this.colorArgb, this.label});
  final String id;
  final bool visible;

  /// Свой цвет кнопки; null = цвет темы.
  final int? colorArgb;

  /// Своя подпись; null = стандартная.
  final String? label;

  DockItem copyWith({
    bool? visible,
    int? colorArgb,
    bool clearColor = false,
    String? label,
  }) => DockItem(
    id,
    visible: visible ?? this.visible,
    colorArgb: clearColor ? null : (colorArgb ?? this.colorArgb),
    label: label ?? this.label,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'visible': visible,
    if (colorArgb != null) 'color': colorArgb!,
    if (label != null) 'label': label!,
  };
}

class LayoutIssue {
  const LayoutIssue(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => '$code: $message';
}

class DockPlacement {
  const DockPlacement(this.edge, {required this.showLabels, this.reason});
  final DockPosition edge;
  final bool showLabels;

  /// Если место дока отличается от выбранного пользователем, почему.
  final String? reason;
  bool get vertical => edge == DockPosition.start || edge == DockPosition.end;
}

class AppLayout {
  const AppLayout({
    this.dock = DockPosition.bottom,
    this.dynamicColor = true,
    this.seedColorArgb = 0xFF4355B9,
    this.theme = ThemeChoice.system,
    this.labelsAlwaysVisible = false,
    this.scale = 1.0,
    this.items = defaultItems,
    this.localeCode = 'system',
    this.autoTranslate = false,
    this.translateTarget = 'auto',
  });

  static const int currentVersion = 1;
  static const List<DockItem> defaultItems = [
    DockItem('home'),
    DockItem('forum'),
    DockItem('favorites'),
    DockItem('qms'),
    DockItem('profile'),
  ];

  final DockPosition dock;
  final bool dynamicColor;
  final int seedColorArgb;
  final ThemeChoice theme;
  final bool labelsAlwaysVisible;

  /// Масштаб интерфейса, 0.8..1.6 (экраны с нестандартной плотностью).
  final double scale;
  final List<DockItem> items;

  /// Язык интерфейса: `'system'` или ISO-код (`'ru'`, `'uk'`, `'en'`, `'de'`, ...).
  final String localeCode;

  /// Автоматически переводить посты, статьи и отзывы.
  final bool autoTranslate;

  /// Целевой язык автоперевода: `'auto'` (как язык интерфейса) или ISO-код.
  final String translateTarget;

  List<DockItem> get visibleItems => items.where((i) => i.visible).toList();

  AppLayout copyWith({
    DockPosition? dock,
    bool? dynamicColor,
    int? seedColorArgb,
    ThemeChoice? theme,
    bool? labelsAlwaysVisible,
    double? scale,
    List<DockItem>? items,
    String? localeCode,
    bool? autoTranslate,
    String? translateTarget,
  }) => AppLayout(
    dock: dock ?? this.dock,
    dynamicColor: dynamicColor ?? this.dynamicColor,
    seedColorArgb: seedColorArgb ?? this.seedColorArgb,
    theme: theme ?? this.theme,
    labelsAlwaysVisible: labelsAlwaysVisible ?? this.labelsAlwaysVisible,
    scale: scale ?? this.scale,
    items: items ?? this.items,
    localeCode: localeCode ?? this.localeCode,
    autoTranslate: autoTranslate ?? this.autoTranslate,
    translateTarget: translateTarget ?? this.translateTarget,
  );

  /// Переставить кнопку (перетаскивание в редакторе).
  AppLayout moveItem(int from, int to) {
    if (from < 0 || from >= items.length || to < 0 || to >= items.length) {
      return this;
    }
    final l = [...items];
    l.insert(to, l.removeAt(from));
    return copyWith(items: l);
  }

  AppLayout updateItem(String id, DockItem Function(DockItem) f) =>
      copyWith(items: [for (final i in items) i.id == id ? f(i) : i]);

  Map<String, Object> toJson() => {
    'version': currentVersion,
    'dock': dock.name,
    'dynamicColor': dynamicColor,
    'seed': seedColorArgb,
    'theme': theme.name,
    'labelsAlwaysVisible': labelsAlwaysVisible,
    'scale': scale,
    'items': [for (final i in items) i.toJson()],
    'locale': localeCode,
    'autoTranslate': autoTranslate,
    'translateTarget': translateTarget,
  };

  /// Мягкий разбор: мусор и неизвестные поля заменяются значениями по
  /// умолчанию, неизвестные кнопки отбрасываются, отсутствующие добавляются.
  static AppLayout fromJson(Object? j) {
    if (j is! Map) return const AppLayout();
    T enumByName<T extends Enum>(List<T> values, Object? v, T def) {
      for (final e in values) {
        if (e.name == v) return e;
      }
      return def;
    }

    int? argb(Object? v) => v is int && v >= 0 && v <= 0xFFFFFFFF ? v : null;
    final scaleRaw = j['scale'];
    final scale = scaleRaw is num ? scaleRaw.toDouble().clamp(0.8, 1.6) : 1.0;

    final items = <DockItem>[];
    final seen = <String>{};
    final raw = j['items'];
    if (raw is List) {
      for (final e in raw) {
        if (e is! Map) continue;
        final id = e['id'];
        if (id is! String || !knownDockItems.contains(id) || !seen.add(id))
          continue;
        items.add(
          DockItem(
            id,
            visible: e['visible'] is bool ? e['visible'] as bool : true,
            colorArgb: argb(e['color']),
            label:
                e['label'] is String && (e['label'] as String).isNotEmpty
                    ? e['label'] as String
                    : null,
          ),
        );
      }
    }
    for (final id in knownDockItems) {
      if (seen.add(id)) items.add(DockItem(id));
    }
    final localeRaw = j['locale'];
    final targetRaw = j['translateTarget'];
    return AppLayout(
      dock: enumByName(DockPosition.values, j['dock'], DockPosition.bottom),
      dynamicColor:
          j['dynamicColor'] is bool ? j['dynamicColor'] as bool : true,
      seedColorArgb: argb(j['seed']) ?? 0xFF4355B9,
      theme: enumByName(ThemeChoice.values, j['theme'], ThemeChoice.system),
      labelsAlwaysVisible:
          j['labelsAlwaysVisible'] is bool
              ? j['labelsAlwaysVisible'] as bool
              : false,
      scale: scale,
      items: items,
      localeCode:
          localeRaw is String && localeRaw.isNotEmpty ? localeRaw : 'system',
      autoTranslate:
          j['autoTranslate'] is bool ? j['autoTranslate'] as bool : false,
      translateTarget:
          targetRaw is String && targetRaw.isNotEmpty ? targetRaw : 'auto',
    );
  }

  /// Проверка пользовательских настроек. [surfaceArgb]: цвет фона дока.
  /// Цвета кнопок с контрастом ниже 3:1 (WCAG для нетекстовых элементов)
  /// считаются проблемой: читаемость важнее свободы.
  List<LayoutIssue> validate({required int surfaceArgb}) {
    final out = <LayoutIssue>[];
    if (visibleItems.isEmpty) {
      out.add(
        const LayoutIssue(
          'no-visible-items',
          'должна быть видна хотя бы одна кнопка',
        ),
      );
    }
    for (final i in items) {
      final c = i.colorArgb;
      if (c != null && i.visible) {
        final r = contrastRatio(c, surfaceArgb);
        if (r < 3.0) {
          out.add(
            LayoutIssue(
              'low-contrast:${i.id}',
              'контраст кнопки «${i.id}» ${r.toStringAsFixed(2)}:1, нужно не меньше 3:1',
            ),
          );
        }
      }
    }
    return out;
  }
}

double _lin(int c) {
  final s = c / 255.0;
  return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4).toDouble();
}

double luminance(int argb) {
  final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
  return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b);
}

/// Контраст по WCAG 2.x (1..21).
double contrastRatio(int a, int b) {
  final la = luminance(a), lb = luminance(b);
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

/// Где реально рисовать док для окна [width] x [height] (dp).
/// Выбор пользователя соблюдается, кроме двух случаев, когда он ломает
/// экран: горизонтальная панель в низком окне (телефон в ландшафте,
/// маленький дисплей Pi) переезжает на край start; боковая панель в
/// очень узком окне уходит вниз.
DockPlacement resolveDockPlacement(
  AppLayout l, {
  required double width,
  required double height,
}) {
  var edge = l.dock;
  String? reason;
  final horizontal = edge == DockPosition.bottom || edge == DockPosition.top;
  if (horizontal && height < 400 && width > height) {
    edge = DockPosition.start;
    reason = 'low-height';
  } else if (!horizontal && width < 320) {
    edge = DockPosition.bottom;
    reason = 'narrow';
  }
  return DockPlacement(
    edge,
    showLabels: l.labelsAlwaysVisible || width >= 600,
    reason: reason,
  );
}
