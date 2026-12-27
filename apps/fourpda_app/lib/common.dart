import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart' show QmsDialogsPage;
import 'pages/favorites.dart';
import 'pages/forum.dart';
import 'pages/news.dart';
import 'pages/profile.dart';
import 'pages/topic.dart';
import 'pages/web_views.dart';

/// Клиент и веб-сессия для любого экрана, включая вложенные маршруты
/// (виджет стоит над Navigator, см. `MaterialApp.builder`).
class ClientScope extends InheritedWidget {
  const ClientScope({
    super.key,
    required this.client,
    this.web,
    required super.child,
  });
  final FourpdaClient? client;
  final WebSession? web;

  static FourpdaClient? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ClientScope>()?.client;

  static WebSession? webOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ClientScope>()?.web;

  @override
  bool updateShouldNotify(ClientScope old) =>
      old.client != client ||
      old.web?.memberId != web?.memberId ||
      old.web?.passHash != web?.passHash;
}

/// Адрес картинки: короткое имя файла (`3fSV...jpg`), `//host/..` и `/path`
/// приводятся к полному https-адресу 4PDA.
String normalizeImageUrl(String url) => siteImageUrl(url) ?? url.trim();

/// Заголовки для запросов картинок на хосты 4PDA: Referer и (для приватных
/// вложений вне `/s/` и `/static/`) куки сессии.
Map<String, String>? imageHeaders(String url, {WebSession? web}) {
  final uri = Uri.tryParse(url);
  final h = uri?.host ?? '';
  if (!isFourpdaHost(h)) return null;
  final path = uri?.path ?? '';
  final isPublicCdn = path.startsWith('/s/') || path.startsWith('/static/');
  return {
    'Referer': 'https://4pda.to/',
    if (web != null && !isPublicCdn)
      'Cookie': 'member_id=${web.memberId}; pass_hash=${web.passHash}',
  };
}

bool _needsAttachmentResolver(String url) {
  final low = url.toLowerCase();
  return low.contains('/forum/dl/post/') || low.contains('act=attach');
}

String fmtTime(int ts) {
  if (ts <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// «5 мин назад», «вчера», иначе дата.
String fmtAgo(int ts) {
  if (ts <= 0) return '';
  final now = DateTime.now();
  final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  final diff = now.difference(d);
  if (diff.inMinutes < 1) return 'только что';
  if (diff.inMinutes < 60) return '${diff.inMinutes} мин назад';
  if (diff.inHours < 24) return '${diff.inHours} ч назад';
  if (diff.inDays < 7) return '${diff.inDays} дн назад';
  return fmtTime(ts).split(' ').first;
}

/// Читаемый размер файла (`12.4 КБ`, `1.8 МБ`).
String fmtBytes(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes Б';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
}

void snack(BuildContext context, String text, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));
}

Future<void> copyText(BuildContext context, String text, [String? what]) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) snack(context, what ?? 'Скопировано');
}

/// Открывает ссылку: ВСЕ внутренние ссылки 4PDA (темы, посты, разделы,
/// новости, профили, репутация, избранное, упоминания, DevDB, вложения,
/// поиск и прочие страницы 4pda.to) открываются внутри приложения.
/// Только сторонние сайты уходят во внешний браузер.
Future<void> openLink(BuildContext context, String url) async {
  final link = classifyLink(url);
  final client = ClientScope.maybeOf(context);
  final web = ClientScope.webOf(context);
  final nav = Navigator.of(context);

  switch (link.kind) {
    case LinkKind.topic:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => TopicPage(
                  client: client,
                  id: link.id,
                  title: 'Тема ${link.id}',
                ),
          ),
        );
        return;
      }
    case LinkKind.post:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => TopicPage(
                  client: client,
                  id: link.topicId,
                  title: 'Тема',
                  postId: link.id,
                ),
          ),
        );
        return;
      }
    case LinkKind.forum:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => ForumPage(
                  client: client,
                  id: link.id,
                  title: 'Раздел ${link.id}',
                ),
          ),
        );
        return;
      }
    case LinkKind.news:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => NewsArticlePage(client: client, id: link.id),
          ),
        );
        return;
      }
    case LinkKind.user:
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileViewPage(memberId: link.id),
        ),
      );
      return;
    case LinkKind.reputation:
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ReputationPage(memberId: link.id),
        ),
      );
      return;
    case LinkKind.favorites:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => Scaffold(
                  appBar: AppBar(title: const Text('Избранное')),
                  body: FavoritesPage(client: client, web: web),
                ),
          ),
        );
        return;
      }
    case LinkKind.mentions:
      if (client != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => Scaffold(
                  appBar: AppBar(title: const Text('Упоминания')),
                  body: FavoritesPage(
                    client: client,
                    web: web,
                    initialTab: FavoritesTab.mentions,
                  ),
                ),
          ),
        );
        return;
      }
    case LinkKind.qmsContact:
      if (client != null && link.id > 0) {
        nav.push(
          MaterialPageRoute<void>(
            builder:
                (_) => QmsDialogsPage(
                  client: client,
                  contact: QmsContact(
                    memberId: link.id,
                    nick: 'QMS #${link.id}',
                    group: 0,
                    avatarUrl: '',
                    lastActivity: 0,
                    lastMessageTime: 0,
                    unread: 0,
                    dialogs: const [],
                  ),
                ),
          ),
        );
        return;
      }
    case LinkKind.devdb:
      nav.push(
        MaterialPageRoute<void>(builder: (_) => DevDbPage(url: link.url)),
      );
      return;
    case LinkKind.attachment:
      await openAttachmentInApp(context, link.url);
      return;
    case LinkKind.search:
      nav.push(
        MaterialPageRoute<void>(
          builder:
              (_) =>
                  WebSearchResultsPage(url: link.url, client: client, web: web),
        ),
      );
      return;
    case LinkKind.sitePage:
      nav.push(
        MaterialPageRoute<void>(builder: (_) => SitePageScreen(url: link.url)),
      );
      return;
    case LinkKind.external:
      break;
  }
  await openExternal(context, url);
}

/// Открывает адрес во внешнем браузере (для сторонних сайтов или по явному
/// выбору пользователя из меню).
Future<void> openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  var opened = false;
  if (context.mounted) snack(context, 'Открываю в браузере…');
  if (uri != null &&
      (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          uri.scheme == 'mailto')) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    await copyText(context, url, 'Не удалось открыть, ссылка скопирована');
  }
}

// --------------------------------------------------- вложения и картинки

final Map<String, Future<DownloadedFile>> _attachCache = {};

Future<DownloadedFile> loadAttachmentCached(
  WebSession? web,
  String url, {
  String fallbackName = '',
}) {
  final key = '${web?.memberId ?? 0}|$url';
  final existing = _attachCache[key];
  if (existing != null) return existing;
  if (_attachCache.length > 48) {
    _attachCache.remove(_attachCache.keys.first);
  }
  final f = downloadAttachment(web, url, fallbackName: fallbackName);
  _attachCache[key] = f;
  f.then(
    (res) {
      if (!res.ok) _attachCache.remove(key);
    },
    onError: (_) {
      _attachCache.remove(key);
    },
  );
  return f;
}

Future<File> _saveBytesToDisk(Uint8List bytes, String filename) async {
  Directory? dir;
  try {
    dir = await getDownloadsDirectory();
  } catch (_) {}
  try {
    dir ??= await getApplicationDocumentsDirectory();
  } catch (_) {}
  dir ??= Directory.systemTemp;
  final clean = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final name = clean.isEmpty ? 'attachment' : clean;
  final outDir = Directory('${dir.path}/4pda_downloads');
  await outDir.create(recursive: true);
  final f = File('${outDir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// Скачивает вложение с 4PDA (с куками и авторазбором страницы `dlsess`)
/// и открывает его внутри приложения: картинки — в просмотрщике, текстовые
/// файлы — во встроенном окне, остальные — сохраняет на устройство.
Future<void> openAttachmentInApp(
  BuildContext context,
  String url, {
  String filename = '',
}) async {
  final web = ClientScope.webOf(context);
  final norm = normalizeImageUrl(url);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder:
        (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Expanded(child: Text('Загружаю вложение…')),
              ],
            ),
          ),
        ),
  );

  DownloadedFile? file;
  Object? err;
  try {
    file = await loadAttachmentCached(web, norm, fallbackName: filename);
  } catch (e) {
    err = e;
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  if (err != null || file == null || !file.ok) {
    final code = file?.status;
    snack(
      context,
      err != null
          ? 'Ошибка загрузки: $err'
          : code == 404
          ? 'Вложение недоступно (HTTP 404 — требуется вход в аккаунт)'
          : 'Не удалось загрузить вложение (HTTP ${code ?? '?'})',
    );
    return;
  }

  final f = file;
  final looksImage =
      f.isImage ||
      RegExp(
        r'\.(?:jpe?g|png|gif|webp|bmp)$',
        caseSensitive: false,
      ).hasMatch(f.filename);

  if (looksImage) {
    showMemoryImageViewer(context, f.bytes, filename: f.filename, url: norm);
    return;
  }

  if (f.isText && f.bytes.length <= 512 * 1024) {
    final text = utf8.decode(f.bytes, allowMalformed: true);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => Scaffold(
              appBar: AppBar(
                title: Text(f.filename),
                actions: [
                  IconButton(
                    tooltip: 'Копировать',
                    icon: const Icon(Icons.copy),
                    onPressed:
                        () => copyText(context, text, 'Текст скопирован'),
                  ),
                  IconButton(
                    tooltip: 'Сохранить',
                    icon: const Icon(Icons.download),
                    onPressed: () async {
                      final saved = await _saveBytesToDisk(f.bytes, f.filename);
                      if (context.mounted) {
                        snack(context, 'Сохранено: ${saved.path}');
                      }
                    },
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

  // Бинарный файл (APK, ZIP, PDF и т. д.): сохраняем и предлагаем открыть.
  try {
    final saved = await _saveBytesToDisk(f.bytes, f.filename);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(f.filename),
            content: Text(
              'Файл сохранён (${fmtBytes(f.bytes.length)}):\n${saved.path}',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  copyText(ctx, saved.path, 'Путь скопирован');
                },
                child: const Text('Копировать путь'),
              ),
              FilledButton(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  try {
                    await launchUrl(
                      Uri.file(saved.path),
                      mode: LaunchMode.externalApplication,
                    );
                  } catch (_) {
                    if (context.mounted) {
                      snack(context, 'Файл сохранён: ${saved.path}');
                    }
                  }
                },
                child: const Text('Открыть'),
              ),
            ],
          ),
    );
  } catch (e) {
    if (context.mounted) snack(context, 'Не удалось сохранить файл: $e');
  }
}

/// Просмотр уже загруженной картинки из памяти с масштабированием и сохранением.
void showMemoryImageViewer(
  BuildContext context,
  Uint8List bytes, {
  String filename = 'image.png',
  String? url,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder:
          (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(
                filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  tooltip: 'Сохранить',
                  icon: const Icon(Icons.download),
                  onPressed: () async {
                    final saved = await _saveBytesToDisk(bytes, filename);
                    if (context.mounted) {
                      snack(context, 'Сохранено: ${saved.path}');
                    }
                  },
                ),
                if (url != null)
                  IconButton(
                    tooltip: 'Копировать ссылку',
                    icon: const Icon(Icons.link),
                    onPressed:
                        () => copyText(context, url, 'Ссылка скопирована'),
                  ),
              ],
            ),
            body: Center(
              child: InteractiveViewer(
                maxScale: 6,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
          ),
    ),
  );
}

/// Картинка на весь экран с масштабированием, поддержкой куки 4PDA и сохранением.
void showImageViewer(
  BuildContext context,
  String url, {
  String? downloadUrl,
  String filename = 'image.jpg',
}) {
  final web = ClientScope.webOf(context);
  final u = normalizeImageUrl(url);
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder:
          (ctx) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              actions: [
                IconButton(
                  tooltip: 'Сохранить',
                  icon: const Icon(Icons.download),
                  onPressed: () async {
                    try {
                      final f = await loadAttachmentCached(
                        web,
                        downloadUrl ?? u,
                        fallbackName: filename,
                      );
                      if (!f.ok) {
                        if (ctx.mounted) {
                          snack(ctx, 'Не удалось скачать (HTTP ${f.status})');
                        }
                        return;
                      }
                      final saved = await _saveBytesToDisk(f.bytes, f.filename);
                      if (ctx.mounted) snack(ctx, 'Сохранено: ${saved.path}');
                    } catch (e) {
                      if (ctx.mounted) snack(ctx, 'Ошибка: $e');
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Копировать ссылку',
                  icon: const Icon(Icons.link),
                  onPressed: () => copyText(ctx, u, 'Ссылка скопирована'),
                ),
              ],
            ),
            body: Center(
              child: InteractiveViewer(
                maxScale: 6,
                child: NetImage(
                  u,
                  fallbackUrl: downloadUrl,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
    ),
  );
}

/// Сетевая картинка с куками 4PDA и автоматическим фолбэком через
/// `downloadAttachment` (для `dl/post/` и `act=attach` со страницей `dlsess`).
class NetImage extends StatefulWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fallbackUrl,
    this.errorWidget,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
  });
  final String url;
  final String? fallbackUrl;
  final Widget? errorWidget;
  final double? height, width;
  final BoxFit fit;

  @override
  State<NetImage> createState() => _NetImageState();
}

class _NetImageState extends State<NetImage> {
  bool _useResolver = false;
  Future<DownloadedFile>? _resolved;

  void _triggerResolver(WebSession? web, String target) {
    if (_resolved != null) return;
    _resolved = loadAttachmentCached(web, target);
  }

  @override
  void didUpdateWidget(NetImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.fallbackUrl != widget.fallbackUrl) {
      _useResolver = false;
      _resolved = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final web = ClientScope.webOf(context);
    Widget fallback() =>
        widget.errorWidget ??
        Container(
          height: widget.height,
          width: widget.width,
          color: cs.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Icon(Icons.image_not_supported_outlined, color: cs.outline),
        );

    final u = normalizeImageUrl(widget.url);
    if (!u.startsWith('http')) return fallback();

    final is4pda = isFourpdaHost(Uri.tryParse(u)?.host ?? '');
    if (_useResolver || _needsAttachmentResolver(u)) {
      final target =
          _useResolver && widget.fallbackUrl != null
              ? normalizeImageUrl(widget.fallbackUrl!)
              : u;
      if (!isFourpdaHost(Uri.tryParse(target)?.host ?? '')) return fallback();
      _triggerResolver(web, target);
      return FutureBuilder<DownloadedFile>(
        future: _resolved,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return SizedBox(
              height: widget.height ?? 120,
              width: widget.width,
              child: const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          final f = snap.data;
          if (f == null || !f.ok) return fallback();
          return Image.memory(
            f.bytes,
            height: widget.height,
            width: widget.width,
            fit: widget.fit,
            errorBuilder: (_, _, _) => fallback(),
          );
        },
      );
    }

    return Image.network(
      u,
      headers: imageHeaders(u, web: web),
      height: widget.height,
      width: widget.width,
      fit: widget.fit,
      errorBuilder: (_, _, _) {
        if (is4pda && !_useResolver) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _useResolver = true);
          });
          return SizedBox(
            height: widget.height ?? 80,
            width: widget.width,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        return fallback();
      },
      loadingBuilder:
          (context, child, p) =>
              p == null
                  ? child
                  : SizedBox(
                    height: widget.height,
                    width: widget.width,
                    child: const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
    );
  }
}

/// Загрузка Future с индикатором, ошибкой и повтором.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _f = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ErrorView(
            error: snap.error!,
            onRetry: () => setState(() => _f = widget.load()),
          );
        }
        return widget.builder(context, snap.data as T);
      },
    );
  }
}

/// Форматирует исключение для показа пользователю без сырых технических
/// префиксов (`Bad state:`, `HttpException:`, `SocketException:`).
String formatUserError(Object error) {
  if (error is WebSiteException) return error.message;
  if (error is ProtocolException) return error.message;
  if (error is TransportException) return error.message;
  if (error is RequestTimeout) {
    return 'Сервер не ответил вовремя (${error.cmd}). Попробуйте ещё раз.';
  }
  if (error is AuthException) return 'Вход отклонён (статус ${error.status})';
  if (error is SocketException) {
    return 'Ошибка сети: не удалось связаться с сервером 4PDA.';
  }
  if (error is HttpException) {
    return error.message.isNotEmpty
        ? error.message
        : 'Ошибка HTTP при загрузке страницы.';
  }
  var s = '$error'.trim();
  for (final prefix in const [
    'Bad state: ',
    'Exception: ',
    'FormatException: ',
    'Invalid argument(s): ',
  ]) {
    if (s.startsWith(prefix)) {
      s = s.substring(prefix.length).trim();
    }
  }
  return s.isEmpty ? 'Неизвестная ошибка' : s;
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(formatUserError(error), textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Повторить'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
