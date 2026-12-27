import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../local_store.dart';
import 'profile.dart';

/// Чтение темы через сайт: страницы по 20 постов, шапка темы, цитаты,
/// спойлеры, код, вложения, ссылки на посты. Страницы открыты гостям, вход
/// не нужен (см. `docs/TRACE_PLAN.md`: `fj` по сокету пока не работает).
class TopicPage extends StatefulWidget {
  const TopicPage({
    super.key,
    required this.client,
    required this.id,
    required this.title,
    this.postId,
  });
  final FourpdaClient client;
  final int id;
  final String title;

  /// Открыть страницу с этим постом (id темы может быть 0).
  final int? postId;

  @override
  State<TopicPage> createState() => _TopicPageState();
}

class _TopicPageState extends State<TopicPage> {
  final _scroll = ScrollController();
  int _offset = 0;
  int? _postId;
  int _topicId = 0;
  String _title = '';
  late Future<WebTopicPage> _f;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _postId = widget.postId;
    _topicId = widget.id;
    _title = widget.title;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _f = _load();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<WebTopicPage> _load() async {
    final p = await fetchTopicPage(
      topicId: _topicId,
      offset: _offset,
      postId: _postId,
      session: ClientScope.webOf(context),
    );
    // после перехода «к посту» дальше листаем по смещению
    _offset = p.offset;
    _postId = null;
    if (p.topicId > 0) _topicId = p.topicId;
    if (mounted && p.title.isNotEmpty && p.title != _title) {
      setState(() => _title = p.title);
    }
    return p;
  }

  void _goto(int page) {
    setState(() {
      _offset = (page < 1 ? 0 : page - 1) * 20;
      _postId = null;
      _f = _load();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _jump(WebTopicPage p) async {
    final c = TextEditingController(text: '${p.page}');
    final n = await showDialog<int>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text('Страница (1–${p.totalPages})'),
            content: TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (v) => Navigator.of(ctx).pop(int.tryParse(v.trim())),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.of(ctx).pop(int.tryParse(c.text.trim())),
                child: const Text('Перейти'),
              ),
            ],
          ),
    );
    c.dispose();
    if (n != null && n >= 1 && n <= p.totalPages) _goto(n);
  }

  String get _webUrl =>
      topicUrl(topicId: _topicId, offset: _offset, postId: _postId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          ListenableBuilder(
            listenable: LocalFavorites.instance,
            builder: (context, _) {
              final fav = LocalFavorites.instance.has(_topicId);
              return IconButton(
                tooltip: fav ? 'Убрать из избранного' : 'В избранное',
                icon: Icon(fav ? Icons.star : Icons.star_outline),
                onPressed:
                    _topicId <= 0
                        ? null
                        : () =>
                            LocalFavorites.instance.toggle(_topicId, _title),
              );
            },
          ),
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _f = _load()),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, _webUrl);
              if (v == 'link') copyText(context, _webUrl, 'Ссылка скопирована');
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebTopicPage>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(
              error: snap.error!,
              onRetry: () => setState(() => _f = _load()),
            );
          }
          return _content(context, snap.data!);
        },
      ),
    );
  }

  Widget _content(BuildContext context, WebTopicPage p) {
    return Column(
      children: [
        if (p.totalPages > 1) _pager(p, top: true),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
              itemCount: p.posts.length + (p.pinned == null ? 0 : 1),
              itemBuilder: (context, i) {
                if (p.pinned != null && i == 0) {
                  return Card(
                    child: ExpansionTile(
                      title: const Text('Шапка темы'),
                      subtitle: Text(p.pinned!.nick),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [BbcodeView.nodes(p.pinned!.body)],
                    ),
                  );
                }
                final post = p.posts[i - (p.pinned == null ? 0 : 1)];
                return PostCard(post: post, topicId: _topicId);
              },
            ),
          ),
        ),
        if (p.totalPages > 1) _pager(p),
      ],
    );
  }

  Widget _pager(WebTopicPage p, {bool top = false}) {
    return SafeArea(
      top: false,
      bottom: !top,
      child: Material(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'В начало',
                onPressed: p.page > 1 ? () => _goto(1) : null,
                icon: const Icon(Icons.first_page),
              ),
              IconButton(
                tooltip: 'Назад',
                onPressed: p.page > 1 ? () => _goto(p.page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton(
                onPressed: () => _jump(p),
                child: Text('Стр. ${p.page} из ${p.totalPages}'),
              ),
              IconButton(
                tooltip: 'Вперёд',
                onPressed: p.hasNext ? () => _goto(p.page + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
              IconButton(
                tooltip: 'В конец',
                onPressed: p.hasNext ? () => _goto(p.totalPages) : null,
                icon: const Icon(Icons.last_page),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Один пост: автор, группа, репутация, время, номер и тело.
class PostCard extends StatelessWidget {
  const PostCard({super.key, required this.post, required this.topicId});
  final WebPost post;
  final int topicId;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final meta = [
      if (post.group.isNotEmpty) post.group,
      if (post.reputation != null) 'реп. ${post.reputation}',
      post.time,
    ].where((e) => e.isNotEmpty).join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (post.authorId > 0) ...[
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => ProfileViewPage(memberId: post.authorId),
                          ),
                        ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: ProfileAvatar(
                        memberId: post.authorId,
                        nick: post.nick,
                        radius: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.nick.isEmpty ? 'Гость' : post.nick,
                        style: t.textTheme.titleSmall,
                      ),
                      Text(meta, style: t.textTheme.labelSmall),
                    ],
                  ),
                ),
                Text('#${post.number}', style: t.textTheme.labelMedium),
                PopupMenuButton<String>(
                  tooltip: 'Действия',
                  onSelected: (v) {
                    final url = topicUrl(topicId: topicId, postId: post.id);
                    if (v == 'link')
                      copyText(context, url, 'Ссылка на пост скопирована');
                    if (v == 'web') openExternal(context, url);
                    if (v == 'user' && post.authorId > 0) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => ProfileViewPage(memberId: post.authorId),
                        ),
                      );
                    }
                  },
                  itemBuilder:
                      (_) => [
                        const PopupMenuItem(
                          value: 'link',
                          child: Text('Копировать ссылку на пост'),
                        ),
                        const PopupMenuItem(
                          value: 'web',
                          child: Text('Открыть пост в браузере'),
                        ),
                        if (post.authorId > 0)
                          const PopupMenuItem(
                            value: 'user',
                            child: Text('Профиль автора'),
                          ),
                      ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: BbcodeView.nodes(post.body),
            ),
          ],
        ),
      ),
    );
  }
}
