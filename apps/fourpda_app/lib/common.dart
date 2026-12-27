import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:url_launcher/url_launcher.dart';

import 'pages/forum.dart';
import 'pages/news.dart';
import 'pages/profile.dart';
import 'pages/topic.dart';

/// Клиент текущей сессии для любого экрана, включая вложенные маршруты
/// (виджет стоит над Navigator, см. `MaterialApp.builder`).
class ClientScope extends InheritedWidget {
  const ClientScope({super.key, required this.client, required super.child});
  final FourpdaClient? client;

  static FourpdaClient? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ClientScope>()?.client;

  @override
  bool updateShouldNotify(ClientScope old) => old.client != client;
}

/// Адрес картинки: короткое имя файла (`3fSV...jpg`), `//host/..` и `/path`
/// приводятся к полному https-адресу 4PDA.
String normalizeImageUrl(String url) => siteImageUrl(url) ?? url.trim();

/// Для картинок 4PDA отправляется Referer (на случай защиты от хотлинка).
Map<String, String>? imageHeaders(String url) {
  final h = Uri.tryParse(url)?.host ?? '';
  return (h == '4pda.to' || h.endsWith('.4pda.to') || h == '4pda.ru')
      ? const {'Referer': 'https://4pda.to/'}
      : null;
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

void snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> copyText(BuildContext context, String text, [String? what]) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) snack(context, what ?? 'Скопировано');
}

/// Открывает ссылку: ссылки 4PDA на тему, раздел и новость ведут на
/// экраны приложения, остальное уходит в браузер (если не вышло, копируется).
Future<void> openLink(BuildContext context, String url) async {
  final link = classifyLink(url);
  final client = ClientScope.maybeOf(context);
  final nav = Navigator.of(context);
  if (client != null) {
    switch (link.kind) {
      case LinkKind.topic:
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
      case LinkKind.post:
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
      case LinkKind.forum:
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
      case LinkKind.news:
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => NewsArticlePage(client: client, id: link.id),
          ),
        );
        return;
      case LinkKind.user:
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ProfileViewPage(memberId: link.id),
          ),
        );
        return;
      case LinkKind.external:
        break;
    }
  }
  await openExternal(context, url);
}

/// Открывает адрес в браузере, не пытаясь показать его внутри приложения.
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

/// Картинка на весь экран с масштабированием.
void showImageViewer(BuildContext context, String url) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder:
          (_) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              actions: [
                IconButton(
                  tooltip: 'Копировать ссылку',
                  icon: const Icon(Icons.link),
                  onPressed: () => copyText(context, url, 'Ссылка скопирована'),
                ),
              ],
            ),
            body: Center(
              child: InteractiveViewer(
                maxScale: 6,
                child: Image.network(
                  normalizeImageUrl(url),
                  headers: imageHeaders(normalizeImageUrl(url)),
                  errorBuilder:
                      (_, _, _) => const Text(
                        'Не удалось загрузить картинку',
                        style: TextStyle(color: Colors.white),
                      ),
                ),
              ),
            ),
          ),
    ),
  );
}

/// Сетевая картинка с запасным видом при ошибке.
class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
  });
  final String url;
  final double? height, width;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget fallback() => Container(
      height: height,
      width: width,
      color: cs.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.image_not_supported_outlined, color: cs.outline),
    );
    final u = normalizeImageUrl(url);
    if (!u.startsWith('http')) return fallback();
    return Image.network(
      u,
      headers: imageHeaders(u),
      height: height,
      width: width,
      fit: fit,
      errorBuilder: (_, _, _) => fallback(),
      loadingBuilder:
          (context, child, p) =>
              p == null
                  ? child
                  : SizedBox(
                    height: height,
                    width: width,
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
            Text('$error', textAlign: TextAlign.center),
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
