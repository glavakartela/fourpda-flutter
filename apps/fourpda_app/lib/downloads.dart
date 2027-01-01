import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';
import 'local_store.dart';
import 'theme_engine.dart';

enum DownloadStatus { downloading, completed, failed }

class DownloadEntry {
  DownloadEntry({
    required this.id,
    required this.filename,
    required this.url,
    required this.savePath,
    required this.status,
    required this.startedAt,
    this.receivedBytes = 0,
    this.totalBytes = -1,
    this.contentType = '',
    this.error,
  });

  final String id;
  String filename;
  final String url;
  String savePath;
  DownloadStatus status;
  final DateTime startedAt;
  int receivedBytes;
  int totalBytes;
  String contentType;
  String? error;

  double? get progress =>
      (status == DownloadStatus.downloading && totalBytes > 0)
          ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
          : null;

  bool get isImage =>
      contentType.toLowerCase().startsWith('image/') ||
      RegExp(
        r'\.(?:jpe?g|png|gif|webp|bmp)$',
        caseSensitive: false,
      ).hasMatch(filename);

  bool get isText =>
      contentType.toLowerCase().startsWith('text/') ||
      RegExp(
        r'\.(?:txt|log|xml|json|cfg|ini|conf|md|csv|patch|diff|sh|py)$',
        caseSensitive: false,
      ).hasMatch(filename);

  Map<String, Object?> toJson() => {
    'id': id,
    'filename': filename,
    'url': url,
    'savePath': savePath,
    'status': status.name,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'receivedBytes': receivedBytes,
    'totalBytes': totalBytes,
    'contentType': contentType,
    if (error != null) 'error': error,
  };

  static DownloadEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final filename = raw['filename'];
    final url = raw['url'];
    if (id is! String || filename is! String || url is! String) return null;
    final statusName = raw['status'] as String? ?? 'completed';
    var status = DownloadStatus.completed;
    for (final s in DownloadStatus.values) {
      if (s.name == statusName) status = s;
    }
    // Если приложение закрылось во время загрузки, помечаем запись как прерванную.
    String? err = raw['error'] as String?;
    if (status == DownloadStatus.downloading) {
      status = DownloadStatus.failed;
      err ??= 'Загрузка была прервана';
    }
    return DownloadEntry(
      id: id,
      filename: filename,
      url: url,
      savePath: raw['savePath'] as String? ?? '',
      status: status,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        raw['startedAt'] as int? ?? 0,
      ),
      receivedBytes: raw['receivedBytes'] as int? ?? 0,
      totalBytes: raw['totalBytes'] as int? ?? -1,
      contentType: raw['contentType'] as String? ?? '',
      error: err,
    );
  }
}

/// Менеджер загрузок файлов с 4PDA: потоковое скачивание внутри приложения
/// (без перехода на сайт), сохранение на устройство и постоянная история.
class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  final List<DownloadEntry> _items = [];
  bool _bannerDismissed = false;

  List<DownloadEntry> get items => List.unmodifiable(_items);
  int get activeCount =>
      _items.where((e) => e.status == DownloadStatus.downloading).length;
  bool get hasActive => activeCount > 0;
  DownloadEntry? get latest => _items.isEmpty ? null : _items.first;
  bool get showBanner => _items.isNotEmpty && (hasActive || !_bannerDismissed);

  void dismissBanner() {
    _bannerDismissed = true;
    notifyListeners();
  }

  File? _file() => appConfigFile('downloads.json');

  Future<void> load() async {
    try {
      final f = _file();
      if (f == null || !f.existsSync()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is List) {
        _items
          ..clear()
          ..addAll([
            for (final raw in j)
              if (DownloadEntry.fromJson(raw) case final e?) e,
          ]);
        _bannerDismissed = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = _file();
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode([for (final e in _items.take(200)) e.toJson()]),
      );
    } catch (_) {}
  }

  Future<Directory> _downloadsDir() async {
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    try {
      dir ??= await getApplicationDocumentsDirectory();
    } catch (_) {}
    dir ??= Directory.systemTemp;
    final outDir = Directory('${dir.path}/4pda_downloads');
    await outDir.create(recursive: true);
    return outDir;
  }

  Future<File> _uniqueFile(String filename) async {
    final dir = await _downloadsDir();
    final clean = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final baseName = clean.isEmpty ? 'attachment' : clean;
    var candidate = File('${dir.path}/$baseName');
    if (!candidate.existsSync()) return candidate;
    final dot = baseName.lastIndexOf('.');
    final stem = dot > 0 ? baseName.substring(0, dot) : baseName;
    final ext = dot > 0 ? baseName.substring(dot) : '';
    for (var n = 1; n < 1000; n++) {
      candidate = File('${dir.path}/${stem}_($n)$ext');
      if (!candidate.existsSync()) return candidate;
    }
    return File(
      '${dir.path}/${stem}_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
  }

  String _guessName(String url, String fallback) {
    if (fallback.trim().isNotEmpty) return fallback.trim();
    final uri = Uri.tryParse(url);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last.trim();
      if (last.isNotEmpty && last != 'index.php') {
        try {
          return Uri.decodeComponent(last);
        } catch (_) {
          return last;
        }
      }
    }
    return 'attachment';
  }

  /// Скачивает файл с 4PDA напрямую внутри приложения и добавляет запись в
  /// историю загрузок.
  Future<DownloadEntry> startDownload({
    required String url,
    WebSession? web,
    String fallbackName = '',
  }) async {
    final norm = normalizeImageUrl(url);
    final id = 'dl_${DateTime.now().microsecondsSinceEpoch}';
    final entry = DownloadEntry(
      id: id,
      filename: _guessName(norm, fallbackName),
      url: norm,
      savePath: '',
      status: DownloadStatus.downloading,
      startedAt: DateTime.now(),
    );
    _items.insert(0, entry);
    _bannerDismissed = false;
    notifyListeners();
    await _runDownload(entry, web: web, fallbackName: fallbackName);
    return entry;
  }

  Future<void> retry(DownloadEntry entry, {WebSession? web}) async {
    if (entry.status == DownloadStatus.downloading) return;
    entry.status = DownloadStatus.downloading;
    entry.receivedBytes = 0;
    entry.totalBytes = -1;
    entry.error = null;
    _bannerDismissed = false;
    notifyListeners();
    await _runDownload(entry, web: web, fallbackName: entry.filename);
  }

  Future<void> _runDownload(
    DownloadEntry entry, {
    WebSession? web,
    String fallbackName = '',
  }) async {
    var lastNotify = DateTime.now();
    try {
      final file = await downloadAttachment(
        web,
        entry.url,
        fallbackName: fallbackName,
        onProgress: (received, total) {
          entry.receivedBytes = received;
          entry.totalBytes = total;
          final now = DateTime.now();
          if (now.difference(lastNotify).inMilliseconds >= 120) {
            lastNotify = now;
            notifyListeners();
          }
        },
      );
      if (!file.ok) {
        entry.status = DownloadStatus.failed;
        entry.error =
            file.status == 404
                ? 'Файл недоступен (HTTP 404 — требуется вход в аккаунт)'
                : file.status == 403
                ? 'Доступ ограничен (HTTP 403)'
                : 'Ошибка загрузки (HTTP ${file.status})';
        notifyListeners();
        await _save();
        return;
      }
      // Если сайт вернул HTML-страницу ошибки вместо файла — не сохраняем мусор.
      if (file.contentType.toLowerCase().contains('text/html')) {
        final html = decodeWebBody(file.bytes, file.contentType);
        final err = extractSiteErrorMessage(html);
        if (err != null) {
          entry.status = DownloadStatus.failed;
          entry.error = err;
          notifyListeners();
          await _save();
          return;
        }
      }
      entry.filename = file.filename;
      entry.contentType = file.contentType;
      entry.receivedBytes = file.bytes.length;
      entry.totalBytes = file.bytes.length;
      final saved = await _uniqueFile(file.filename);
      await saved.writeAsBytes(file.bytes, flush: true);
      entry.savePath = saved.path;
      entry.status = DownloadStatus.completed;
      entry.error = null;
    } catch (e) {
      entry.status = DownloadStatus.failed;
      entry.error = formatUserError(e);
    }
    notifyListeners();
    await _save();
  }

  /// Регистрирует уже сохранённый на диск файл (например, картинку из
  /// просмотрщика) в истории загрузок.
  void recordSavedFile({
    required String filename,
    required String url,
    required String savePath,
    required int sizeBytes,
    String contentType = '',
  }) {
    _items.insert(
      0,
      DownloadEntry(
        id: 'dl_${DateTime.now().microsecondsSinceEpoch}',
        filename: filename,
        url: url,
        savePath: savePath,
        status: DownloadStatus.completed,
        startedAt: DateTime.now(),
        receivedBytes: sizeBytes,
        totalBytes: sizeBytes,
        contentType: contentType,
      ),
    );
    _bannerDismissed = false;
    notifyListeners();
    _save();
  }

  Future<void> remove(String id, {bool deleteFile = false}) async {
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final item = _items.removeAt(idx);
    if (deleteFile && item.savePath.isNotEmpty) {
      try {
        final f = File(item.savePath);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
    notifyListeners();
    await _save();
  }

  Future<void> clearHistory() async {
    _items.removeWhere((e) => e.status != DownloadStatus.downloading);
    _bannerDismissed = true;
    notifyListeners();
    await _save();
  }
}

/// Открывает скачанный файл внутри приложения (картинка / текст) или через ОС.
Future<void> openDownloadedEntry(
  BuildContext context,
  DownloadEntry entry,
) async {
  if (entry.savePath.isEmpty) return;
  final file = File(entry.savePath);
  if (!file.existsSync()) {
    snack(context, 'Файл не найден на устройстве (возможно, удалён)');
    return;
  }
  if (entry.isImage) {
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    showMemoryImageViewer(
      context,
      bytes,
      filename: entry.filename,
      url: entry.url,
    );
    return;
  }
  if (entry.isText && file.lengthSync() <= 512 * 1024) {
    final text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => Scaffold(
              appBar: ThemedAppBar(
                title: Text(entry.filename),
                actions: [
                  IconButton(
                    tooltip: 'Копировать',
                    icon: const Icon(Icons.copy),
                    onPressed:
                        () => copyText(context, text, 'Текст скопирован'),
                  ),
                ],
              ),
              body: SelectionArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
    return;
  }
  try {
    final ok = await launchUrl(
      Uri.file(file.path),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      await copyText(context, file.path, 'Путь скопирован: ${file.path}');
    }
  } catch (_) {
    if (context.mounted) {
      await copyText(context, file.path, 'Файл сохранён: ${file.path}');
    }
  }
}

IconData _iconForFile(DownloadEntry e) {
  if (e.status == DownloadStatus.failed) return Icons.error_outline;
  final low = e.filename.toLowerCase();
  if (low.endsWith('.apk') || low.endsWith('.apks') || low.endsWith('.xapk')) {
    return Icons.android;
  }
  if (low.endsWith('.zip') ||
      low.endsWith('.rar') ||
      low.endsWith('.7z') ||
      low.endsWith('.tar.gz') ||
      low.endsWith('.gz')) {
    return Icons.folder_zip_outlined;
  }
  if (e.isImage) return Icons.image_outlined;
  if (low.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
  if (e.isText) return Icons.description_outlined;
  return Icons.insert_drive_file_outlined;
}

/// Кнопка «Загрузки» для AppBar со счётчиком активных скачиваний.
class DownloadsActionButton extends StatelessWidget {
  const DownloadsActionButton({super.key, this.hideWhenEmpty = false});
  final bool hideWhenEmpty;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DownloadManager.instance,
      builder: (context, _) {
        final dm = DownloadManager.instance;
        if (hideWhenEmpty && dm.items.isEmpty) return const SizedBox.shrink();
        final active = dm.activeCount;
        return IconButton(
          tooltip: 'Загрузки',
          icon: Badge(
            isLabelVisible: active > 0,
            label: Text('$active'),
            child: Icon(
              active > 0 ? Icons.downloading : Icons.download_outlined,
            ),
          ),
          onPressed:
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DownloadsPage()),
              ),
        );
      },
    );
  }
}

/// Компактная полоска активной/последней загрузки (показывается сверху, если
/// док-бар снизу/сбоку, и снизу, если док-бар сверху).
class ActiveDownloadsBar extends StatelessWidget {
  const ActiveDownloadsBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DownloadManager.instance,
      builder: (context, _) {
        final dm = DownloadManager.instance;
        if (!dm.showBanner) return const SizedBox.shrink();
        final entry = dm.latest;
        if (entry == null) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final t = Theme.of(context);
        final isRunning = entry.status == DownloadStatus.downloading;
        final isFailed = entry.status == DownloadStatus.failed;
        final sub =
            isRunning
                ? (entry.totalBytes > 0
                    ? '${fmtBytes(entry.receivedBytes)} / ${fmtBytes(entry.totalBytes)}'
                    : entry.receivedBytes > 0
                    ? 'Загружено ${fmtBytes(entry.receivedBytes)}…'
                    : 'Подготовка загрузки…')
                : isFailed
                ? (entry.error ?? 'Ошибка загрузки')
                : 'Скачано · ${fmtBytes(entry.receivedBytes)}';

        final ext = FourpdaThemeExt.of(context);
        final inner = InkWell(
          onTap:
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DownloadsPage()),
              ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                child: Row(
                  children: [
                    Icon(
                      isRunning
                          ? Icons.downloading
                          : isFailed
                          ? Icons.error_outline
                          : Icons.download_done,
                      size: 20,
                      color: isFailed ? cs.onErrorContainer : cs.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            dm.activeCount > 1
                                ? '${entry.filename} (+ ещё ${dm.activeCount - 1})'
                                : entry.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.labelLarge,
                          ),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const DownloadsPage(),
                            ),
                          ),
                      child: const Text('Загрузки'),
                    ),
                    if (!isRunning)
                      IconButton(
                        tooltip: 'Скрыть',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: dm.dismissBanner,
                      ),
                  ],
                ),
              ),
              if (isRunning)
                LinearProgressIndicator(value: entry.progress, minHeight: 2),
            ],
          ),
        );

        if (ext.hasCustomSurface) {
          return LiquidGlassSurface(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            borderRadius: BorderRadius.circular(ext.resolvedCardRadius),
            tintColor: isFailed ? cs.errorContainer : cs.secondaryContainer,
            opacity: (ext.surfaceOpacity + 0.14).clamp(0.28, 0.86),
            elevated: true,
            child: Material(type: MaterialType.transparency, child: inner),
          );
        }

        return Material(
          color:
              isFailed
                  ? cs.errorContainer
                  : cs.secondaryContainer.withValues(alpha: 0.75),
          child: inner,
        );
      },
    );
  }
}

/// Экран истории загрузок внутри приложения.
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final web = ClientScope.webOf(context);
    return Scaffold(
      appBar: ThemedAppBar(
        title: const Text('Загрузки'),
        actions: [
          ListenableBuilder(
            listenable: DownloadManager.instance,
            builder: (context, _) {
              final hasHistory = DownloadManager.instance.items.any(
                (e) => e.status != DownloadStatus.downloading,
              );
              if (!hasHistory) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Очистить историю',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: () => DownloadManager.instance.clearHistory(),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: DownloadManager.instance,
        builder: (context, _) {
          final items = DownloadManager.instance.items;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_outlined, size: 56, color: cs.outline),
                    const SizedBox(height: 12),
                    Text(
                      'История загрузок пуста',
                      style: t.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Скачанные с форума и из QMS файлы будут отображаться здесь.',
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final e = items[i];
              final isRunning = e.status == DownloadStatus.downloading;
              final isFailed = e.status == DownloadStatus.failed;
              final timeStr = fmtTime(
                e.startedAt.millisecondsSinceEpoch ~/ 1000,
              );
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      isFailed ? cs.errorContainer : cs.primaryContainer,
                  child: Icon(
                    _iconForFile(e),
                    color: isFailed ? cs.onErrorContainer : cs.primary,
                  ),
                ),
                title: Text(
                  e.filename,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isRunning) ...[
                      const SizedBox(height: 4),
                      LinearProgressIndicator(value: e.progress),
                      const SizedBox(height: 4),
                      Text(
                        e.totalBytes > 0
                            ? '${fmtBytes(e.receivedBytes)} / ${fmtBytes(e.totalBytes)}'
                            : fmtBytes(e.receivedBytes),
                        style: t.textTheme.labelSmall,
                      ),
                    ] else if (isFailed) ...[
                      Text(
                        e.error ?? 'Ошибка загрузки',
                        style: t.textTheme.bodySmall?.copyWith(color: cs.error),
                      ),
                      Text(timeStr, style: t.textTheme.labelSmall),
                    ] else ...[
                      Text(
                        [
                          if (e.receivedBytes > 0) fmtBytes(e.receivedBytes),
                          timeStr,
                        ].join(' · '),
                        style: t.textTheme.labelSmall,
                      ),
                      if (e.savePath.isNotEmpty)
                        Text(
                          e.savePath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.labelSmall?.copyWith(
                            color: cs.outline,
                          ),
                        ),
                    ],
                  ],
                ),
                onTap:
                    isRunning
                        ? null
                        : isFailed
                        ? () => DownloadManager.instance.retry(e, web: web)
                        : () => openDownloadedEntry(context, e),
                trailing:
                    isFailed
                        ? IconButton(
                          tooltip: 'Повторить',
                          icon: const Icon(Icons.refresh),
                          onPressed:
                              () => DownloadManager.instance.retry(e, web: web),
                        )
                        : PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'open') {
                              await openDownloadedEntry(context, e);
                            } else if (v == 'path' && e.savePath.isNotEmpty) {
                              await copyText(
                                context,
                                e.savePath,
                                'Путь скопирован',
                              );
                            } else if (v == 'url') {
                              await copyText(
                                context,
                                e.url,
                                'Ссылка скопирована',
                              );
                            } else if (v == 'remove') {
                              await DownloadManager.instance.remove(e.id);
                            } else if (v == 'delete') {
                              await DownloadManager.instance.remove(
                                e.id,
                                deleteFile: true,
                              );
                            }
                          },
                          itemBuilder:
                              (_) => [
                                if (e.status == DownloadStatus.completed)
                                  const PopupMenuItem(
                                    value: 'open',
                                    child: Text('Открыть'),
                                  ),
                                if (e.savePath.isNotEmpty)
                                  const PopupMenuItem(
                                    value: 'path',
                                    child: Text('Копировать путь'),
                                  ),
                                const PopupMenuItem(
                                  value: 'url',
                                  child: Text('Копировать ссылку'),
                                ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Убрать из истории'),
                                ),
                                if (e.savePath.isNotEmpty)
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Удалить файл с диска'),
                                  ),
                              ],
                        ),
              );
            },
          );
        },
      ),
    );
  }
}
