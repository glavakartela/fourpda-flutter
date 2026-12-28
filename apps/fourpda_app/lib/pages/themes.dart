import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../l10n.dart';
import '../theme_engine.dart';
import 'customization.dart';

/// Экран управления темами:
/// - стандартная тема Material You по умолчанию;
/// - импорт пользовательских тем через системный проводник Android (SAF, без
///   запроса разрешений на память!), из Загрузок, по ссылке на GitHub / URL
///   или через редактор кода Flutter (`theme.dart`) / JSON (`theme.json`).
/// Тонкая кастомизация и движок интеракций вынесены в отдельный экран
/// [CustomizationEnginePage].
class ThemesStudioPage extends StatefulWidget {
  const ThemesStudioPage({super.key, required this.layout});
  final ValueNotifier<AppLayout> layout;

  @override
  State<ThemesStudioPage> createState() => _ThemesStudioPageState();
}

class _ThemesStudioPageState extends State<ThemesStudioPage> {
  bool _importing = false;

  Future<void> _importViaSystemPicker() async {
    if (!Platform.isAndroid) {
      await _importFromPathSheet();
      return;
    }
    setState(() => _importing = true);
    try {
      final pack = await ThemeManager.instance.pickAndImportThemeFile();
      if (pack != null && mounted) {
        snack(context, 'Тема «${pack.name}» установлена');
      }
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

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

  Future<void> _importFromPathSheet() async {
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
                            hintText: '/path/to/theme.zip',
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

  Future<void> _codeImportExportDialog() async {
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeManager.instance,
      builder: (context, _) {
        final tm = ThemeManager.instance;
        final t = Theme.of(context);
        final cs = t.colorScheme;
        final ext = FourpdaThemeExt.of(context);

        return Scaffold(
          appBar: AppBar(
            backgroundColor: ext.isGlass ? Colors.transparent : null,
            flexibleSpace: const GlassAppBarBackdrop(),
            title: const Text('Темы'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_importing) const LinearProgressIndicator(),
              // 1. Импорт тем (на Android через SAF без разрешений на память!)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _importing ? null : _importViaSystemPicker,
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: Text(
                      Platform.isAndroid
                          ? 'Выбрать файл (.zip / .dart)'
                          : 'Из .zip / .dart',
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _importing ? null : _importFromUrlDialog,
                    icon: const Icon(Icons.link, size: 18),
                    label: const Text('GitHub / URL'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _codeImportExportDialog,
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

              // 3. Пользовательские темы (.zip / .dart / GitHub / JSON)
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
                            'Пользовательские темы не установлены. Нажмите «Выбрать файл» (на Android права доступа к памяти не требуются), вставьте ссылку на GitHub или код Flutter (.dart) / JSON.',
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

              // 4. Быстрый переход в отдельный пункт «Движок кастомизации»
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(
                    Icons.auto_fix_high_outlined,
                    color: cs.primary,
                  ),
                  title: const Text('Движок кастомизации'),
                  subtitle: const Text(
                    'Физика кнопок, взаимодействие между соседями, анимации, линза и геометрия',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => CustomizationEnginePage(
                                layout: widget.layout,
                              ),
                        ),
                      ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Формат тем: пишите темы прямо на Flutter/Dart (theme.dart с FourpdaTheme / ThemeData / ThemeLens / ThemeInteraction), в JSON (theme.json) или собирайте .zip с обоями и шрифтами на Rust/Dart.',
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
