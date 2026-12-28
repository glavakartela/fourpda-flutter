import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../theme_engine.dart';
import '../translator.dart';
import 'profile.dart';
import 'search.dart';

/// Лента новостей: подгрузка страницами при прокрутке, обновление жестом.
class NewsPage extends StatefulWidget {
  const NewsPage({super.key, required this.client});
  final FourpdaClient client;

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  static const _pageSize = 30;
  final _scroll = ScrollController();
  final List<NewsItem> _items = [];
  int _total = 0;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loading = true; // первая загрузка без setState в initState
    _fetch();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _hasMore => _items.isEmpty ? _error == null : _items.length < _total;

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 600) _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    await _fetch();
  }

  Future<void> _fetch() async {
    try {
      final page = await widget.client.newsList(
        offset: _items.length,
        limit: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _total = page.total;
        // на случай пересечения страниц, если пришла свежая новость
        final known = {for (final n in _items) n.id};
        _items.addAll(page.items.where((n) => !known.contains(n.id)));
        if (page.items.isEmpty) _total = _items.length;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _items.clear();
      _total = 0;
      _error = null;
    });
    await _loadMore();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty && _error != null) {
      return ErrorView(error: _error!, onRetry: _refresh);
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _items.length + 1,
        itemBuilder: (context, i) {
          if (i == _items.length) return _footer();
          return NewsCard(
            item: _items[i],
            onTap:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder:
                        (_) => NewsArticlePage(
                          client: widget.client,
                          id: _items[i].id,
                          preview: _items[i],
                        ),
                  ),
                ),
          );
        },
      ),
    );
  }

  Widget _footer() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('$_error', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _loadMore,
              child: const Text('Повторить'),
            ),
          ],
        ),
      );
    }
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(child: Text('Всего новостей: $_total')),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Center(
        child: TextButton(onPressed: _loadMore, child: const Text('Ещё')),
      ),
    );
  }
}

class NewsCard extends StatelessWidget {
  const NewsCard({super.key, required this.item, required this.onTap});
  final NewsItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final ext = FourpdaThemeExt.of(context);
    final tags = item.visibleTags.take(3).toList();
    final content = InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.imageUrl.isNotEmpty)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: NetImage(item.imageUrl, width: double.infinity),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AutoTranslatedText(item.title, style: t.textTheme.titleMedium),
                if (item.lead.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  AutoTranslatedText(
                    item.lead,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodyMedium?.copyWith(
                      color: t.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        [
                          if (item.author.isNotEmpty) item.author,
                          fmtAgo(item.time),
                        ].where((s) => s.isNotEmpty).join(' · '),
                        style: t.textTheme.labelSmall,
                      ),
                    ),
                    if (item.commentsCount > 0) ...[
                      Icon(
                        Icons.comment_outlined,
                        size: 14,
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${item.commentsCount}',
                        style: t.textTheme.labelSmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in tags)
                        Text(
                          '#${tag.name}',
                          style: t.textTheme.labelSmall?.copyWith(
                            color: t.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    final cardMargin = EdgeInsets.symmetric(
      horizontal: ext.geometry.cardMarginH ?? 12,
      vertical: ext.geometry.cardMarginV ?? 6,
    );
    if (ext.hasCustomSurface) {
      return LiquidGlassSurface(
        margin: cardMargin,
        enableBlur: false,
        child: Material(type: MaterialType.transparency, child: content),
      );
    }

    return Card(
      margin: cardMargin,
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

/// Полная новость (`sa`) и ветвистое дерево комментариев к ней.
class NewsArticlePage extends StatefulWidget {
  const NewsArticlePage({
    super.key,
    required this.client,
    required this.id,
    this.preview,
  });
  final FourpdaClient client;
  final int id;

  /// Что уже известно из ленты, чтобы показать заголовок до загрузки.
  final NewsItem? preview;

  @override
  State<NewsArticlePage> createState() => _NewsArticlePageState();
}

class _NewsArticlePageState extends State<NewsArticlePage> {
  final _commentsKey = GlobalKey();
  late Future<NewsArticle> _future = widget.client.newsArticle(widget.id);

  Future<void> _reload() async {
    final next = widget.client.newsArticle(widget.id);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {
      // ошибку отобразит FutureBuilder
    }
  }

  void _scrollToComments() {
    final ctx = _commentsKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = newsArticleUrl(widget.id);
    final ext = FourpdaThemeExt.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ext.isGlass ? Colors.transparent : null,
        flexibleSpace: const GlassAppBarBackdrop(),
        title: Text(
          widget.preview?.title ?? 'Новость',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'К комментариям',
            icon: const Icon(Icons.comment_outlined),
            onPressed: _scrollToComments,
          ),
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, url);
              if (v == 'link') copyText(context, url, 'Ссылка скопирована');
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
      body: FutureBuilder<NewsArticle>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          return _buildBody(context, snap.data!);
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, NewsArticle a) {
    final t = Theme.of(context);
    final urls = [for (final im in a.images) im.url];
    final tags = [
      for (final x in a.tags)
        if (!x.name.startsWith('!!')) x,
    ];
    final tree = a.commentTree;
    final visibleCount =
        a.commentsCount > 0
            ? a.commentsCount
            : tree.fold<int>(0, (s, n) => s + n.visibleSubtreeCount);

    return RefreshIndicator(
      onRefresh: _reload,
      child: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (a.imageUrl.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: NetImage(a.imageUrl, width: double.infinity),
                ),
              ),
            const SizedBox(height: 12),
            TranslatableTextView(
              a.title,
              style: t.textTheme.headlineSmall,
              showManualTrigger: false,
            ),
            const SizedBox(height: 6),
            Text(
              [
                a.author,
                fmtTime(a.time),
              ].where((s) => s.isNotEmpty).join(' · '),
              style: t.textTheme.labelMedium,
            ),
            const SizedBox(height: 12),
            TranslatableBbcodeView(source: a.text, attachmentUrls: urls),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final tag in tags)
                    ActionChip(
                      label: Text(tag.name),
                      onPressed:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => SearchPage(
                                    client: widget.client,
                                    initialQuery: tag.name,
                                    initialTab: SearchTab.news,
                                  ),
                            ),
                          ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            const Divider(),
            Padding(
              key: _commentsKey,
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  const Icon(Icons.comment_outlined, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    visibleCount > 0
                        ? 'Комментарии ($visibleCount)'
                        : 'Комментарии',
                    style: t.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            if (tree.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Комментариев пока нет.',
                  style: t.textTheme.bodyMedium?.copyWith(
                    color: t.colorScheme.outline,
                  ),
                ),
              )
            else
              for (final node in tree) _CommentBranch(node: node, depth: 0),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

final RegExp _bareUrlRe = RegExp(r'(https?://[^\s<>()\[\]]+)');

/// Оборачивает голые ссылки в `[url]...[/url]`, если в тексте ещё нет тегов url.
String _linkifyComment(String text) {
  if (text.contains('[url') || text.contains('[URL')) return text;
  return text.replaceAllMapped(
    _bareUrlRe,
    (m) => '[url=${m.group(1)}]${m.group(1)}[/url]',
  );
}

class _CommentBranch extends StatefulWidget {
  const _CommentBranch({required this.node, required this.depth});
  final NewsCommentNode node;
  final int depth;

  @override
  State<_CommentBranch> createState() => _CommentBranchState();
}

class _CommentBranchState extends State<_CommentBranch> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.node.comment;
    final replies = widget.node.replies;
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final hasIndent = widget.depth > 0 && widget.depth <= 5;
    final replyCount = replies.fold<int>(
      0,
      (s, r) => s + r.visibleSubtreeCount,
    );

    Widget avatar() {
      final ch =
          c.author.isEmpty ? '?' : String.fromCharCode(c.author.runes.first);
      final letter = CircleAvatar(
        radius: 14,
        backgroundColor: cs.primaryContainer,
        child: Text(ch, style: t.textTheme.labelMedium),
      );
      final url = normalizeImageUrl(c.avatarUrl);
      if (url.startsWith('http')) {
        return ClipOval(
          child: SizedBox(
            width: 28,
            height: 28,
            child: NetImage(url, width: 28, height: 28, errorWidget: letter),
          ),
        );
      }
      return letter;
    }

    void openAuthor() {
      if (c.authorId <= 0) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileViewPage(memberId: c.authorId),
        ),
      );
    }

    final card = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.isDeleted)
            Text(
              'Комментарий удалён',
              style: t.textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
                color: cs.outline,
              ),
            )
          else ...[
            Row(
              children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: c.authorId > 0 ? openAuthor : null,
                  child: avatar(),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: c.authorId > 0 ? openAuthor : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                c.author.isEmpty ? 'Гость' : c.author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.titleSmall,
                              ),
                            ),
                            if (c.isEdited) ...[
                              const SizedBox(width: 6),
                              Text(
                                '(ред.)',
                                style: t.textTheme.labelSmall?.copyWith(
                                  color: cs.outline,
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          fmtAgo(c.time),
                          style: t.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (c.karma != 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color:
                          c.karma > 0 ? cs.primaryContainer : cs.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      c.karma > 0 ? '+${c.karma}' : '${c.karma}',
                      style: t.textTheme.labelSmall?.copyWith(
                        color:
                            c.karma > 0
                                ? cs.onPrimaryContainer
                                : cs.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            TranslatableBbcodeView(source: _linkifyComment(c.decodedText)),
          ],
          if (replies.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: InkWell(
                onTap: () => setState(() => _collapsed = !_collapsed),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _collapsed
                        ? 'Показать ответы ($replyCount)'
                        : 'Свернуть ответы',
                    style: t.textTheme.labelSmall?.copyWith(color: cs.primary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        if (!_collapsed)
          for (final r in replies)
            _CommentBranch(node: r, depth: widget.depth + 1),
      ],
    );

    if (!hasIndent) return content;
    return Container(
      margin: const EdgeInsets.only(left: 12),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: cs.outlineVariant, width: 1.5)),
      ),
      child: content,
    );
  }
}
