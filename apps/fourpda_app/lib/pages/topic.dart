import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../downloads.dart';
import '../local_store.dart';
import 'profile.dart';
import 'web_views.dart';

/// Чтение темы и отправка ответов: страницы по 20 постов, шапка темы,
/// цитирование, обращение к автору (`[b]Ник,[/b]`), спойлеры, код, вложения,
/// ссылки на посты.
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
  final _replyCtrl = TextEditingController();
  final _replyFocus = FocusNode();
  int _offset = 0;
  int? _postId;
  int _topicId = 0;
  String _title = '';
  bool _sending = false;
  bool _showBbBar = false;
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
    _replyCtrl.dispose();
    _replyFocus.dispose();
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

  void _insertText(String snippet) {
    final cur = _replyCtrl.text;
    final sel = _replyCtrl.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : cur.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : cur.length;
    final next = cur.replaceRange(start, end, snippet);
    _replyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _replyFocus.requestFocus();
  }

  void _wrapTag(String open, String close) {
    final cur = _replyCtrl.text;
    final sel = _replyCtrl.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : cur.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : cur.length;
    final selected = start < end ? cur.substring(start, end) : '';
    final replacement = '$open$selected$close';
    final next = cur.replaceRange(start, end, replacement);
    final cursor =
        selected.isEmpty ? start + open.length : start + replacement.length;
    _replyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _replyFocus.requestFocus();
  }

  void _mentionAuthor(WebPost post) {
    if (post.nick.isEmpty) return;
    _insertText('[b]${post.nick},[/b] ');
  }

  void _quotePost(WebPost post) {
    final raw = _plainNodes(post.body).trim();
    final excerpt = raw.length > 300 ? '${raw.substring(0, 300)}…' : raw;
    final safeNick = post.nick.replaceAll('"', "'");
    final safeDate = post.time.replaceAll('"', "'");
    _insertText(
      '[quote name="$safeNick" date="$safeDate" post=${post.id}]$excerpt[/quote]\n',
    );
  }

  static String _plainNodes(List<BbNode> nodes) {
    final sb = StringBuffer();
    void walk(List<BbNode> list) {
      for (final n in list) {
        switch (n) {
          case BbText(:final text):
            sb.write(text);
          case BbTag(:final name, :final children):
            if (name == 'quote') continue;
            walk(children);
        }
      }
    }

    walk(nodes);
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<void> _sendReply(WebTopicPage p) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;
    final web = ClientScope.webOf(context);
    if (web == null) {
      snack(context, 'Войдите в аккаунт, чтобы отправлять сообщения');
      return;
    }
    if (!p.canReply) {
      await copyText(
        context,
        text,
        'Текст скопирован: ответ в теме недоступен (тема закрыта или нужна веб-сессия)',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await sendTopicReply(
        session: web,
        forumId: p.forumId,
        topicId: p.topicId > 0 ? p.topicId : _topicId,
        authKey: p.authKey,
        text: text,
      );
      if (!mounted) return;
      _replyCtrl.clear();
      _replyFocus.unfocus();
      snack(context, 'Сообщение отправлено');
      _goto(p.totalPages);
    } catch (e) {
      if (mounted) {
        snack(context, formatUserError(e));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _webUrl =>
      topicUrl(topicId: _topicId, offset: _offset, postId: _postId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          const DownloadsActionButton(hideWhenEmpty: true),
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
    final isLoggedIn = ClientScope.webOf(context) != null;
    return Column(
      children: [
        const ActiveDownloadsBar(),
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
                return PostCard(
                  post: post,
                  topicId: _topicId,
                  onMention: isLoggedIn ? () => _mentionAuthor(post) : null,
                  onQuote: isLoggedIn ? () => _quotePost(post) : null,
                );
              },
            ),
          ),
        ),
        if (isLoggedIn) _composer(p),
        if (p.totalPages > 1) _pager(p),
      ],
    );
  }

  Widget _composer(WebTopicPage p) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      elevation: 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_showBbBar)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Row(
                children: [
                  ActionChip(
                    label: const Text('B'),
                    onPressed: () => _wrapTag('[b]', '[/b]'),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('I'),
                    onPressed: () => _wrapTag('[i]', '[/i]'),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('Спойлер'),
                    onPressed:
                        () => _wrapTag('[spoiler=Заголовок]', '[/spoiler]'),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('Код'),
                    onPressed: () => _wrapTag('[code]', '[/code]'),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('Цитата'),
                    onPressed: () => _wrapTag('[quote]', '[/quote]'),
                  ),
                  const SizedBox(width: 6),
                  ActionChip(
                    label: const Text('URL'),
                    onPressed: () => _wrapTag('[url=]', '[/url]'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'BBCode-теги',
                  icon: Icon(
                    _showBbBar ? Icons.text_format : Icons.text_fields_outlined,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _showBbBar = !_showBbBar),
                ),
                Expanded(
                  child: TextField(
                    controller: _replyCtrl,
                    focusNode: _replyFocus,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !_sending,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText:
                          p.canReply
                              ? 'Написать ответ в тему…'
                              : 'Черновик ответа (тема закрыта или нужна веб-сессия)…',
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: 'Отправить',
                  onPressed: _sending ? null : () => _sendReply(p),
                  icon:
                      _sending
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Icon(Icons.send, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pager(WebTopicPage p) {
    return SafeArea(
      top: false,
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

/// Один пост: автор, группа, репутация, время, номер, тело и быстрые действия
/// (обратиться по нику, процитировать, репутация, профиль).
class PostCard extends StatelessWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.topicId,
    this.onMention,
    this.onQuote,
  });
  final WebPost post;
  final int topicId;
  final VoidCallback? onMention;
  final VoidCallback? onQuote;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final meta = [
      if (post.group.isNotEmpty) post.group,
      if (post.reputation != null) 'реп. ${post.reputation}',
      post.time,
    ].where((e) => e.isNotEmpty).join(' · ');

    void openProfile() {
      if (post.authorId <= 0) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileViewPage(memberId: post.authorId),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (post.authorId > 0) ...[
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: openProfile,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: ProfileAvatar(
                        memberId: post.authorId,
                        fallbackUrl: post.avatarUrl,
                        nick: post.nick,
                        radius: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: InkWell(
                    onTap: post.authorId > 0 ? openProfile : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          post.nick.isEmpty ? 'Гость' : post.nick,
                          style: t.textTheme.titleSmall,
                        ),
                        Text(
                          meta,
                          style: t.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Text('#${post.number}', style: t.textTheme.labelMedium),
                PopupMenuButton<String>(
                  tooltip: 'Действия',
                  onSelected: (v) {
                    final url = topicUrl(topicId: topicId, postId: post.id);
                    if (v == 'mention' && onMention != null) onMention!();
                    if (v == 'quote' && onQuote != null) onQuote!();
                    if (v == 'link') {
                      copyText(context, url, 'Ссылка на пост скопирована');
                    }
                    if (v == 'web') openExternal(context, url);
                    if (v == 'user' && post.authorId > 0) openProfile();
                    if (v == 'rep' && post.authorId > 0) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => ReputationPage(
                                memberId: post.authorId,
                                nick: post.nick,
                              ),
                        ),
                      );
                    }
                  },
                  itemBuilder:
                      (_) => [
                        if (onMention != null && post.nick.isNotEmpty)
                          const PopupMenuItem(
                            value: 'mention',
                            child: Text('Обратиться по нику'),
                          ),
                        if (onQuote != null)
                          const PopupMenuItem(
                            value: 'quote',
                            child: Text('Цитировать пост'),
                          ),
                        const PopupMenuItem(
                          value: 'link',
                          child: Text('Копировать ссылку на пост'),
                        ),
                        if (post.authorId > 0)
                          const PopupMenuItem(
                            value: 'user',
                            child: Text('Профиль автора'),
                          ),
                        if (post.authorId > 0)
                          const PopupMenuItem(
                            value: 'rep',
                            child: Text('История репутации'),
                          ),
                        const PopupMenuItem(
                          value: 'web',
                          child: Text('Открыть пост в браузере'),
                        ),
                      ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: BbcodeView.nodes(post.body),
            ),
            if (onMention != null || onQuote != null) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onMention != null && post.nick.isNotEmpty)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: onMention,
                      icon: const Icon(Icons.alternate_email, size: 16),
                      label: const Text('Ник'),
                    ),
                  if (onQuote != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: onQuote,
                      icon: const Icon(Icons.format_quote, size: 16),
                      label: const Text('Цитировать'),
                    ),
                  const SizedBox(width: 4),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
