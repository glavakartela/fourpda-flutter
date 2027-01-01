import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../l10n.dart';
import '../theme_engine.dart';
import '../translator.dart';
import 'search.dart';
import 'topic.dart';

// ------------------------------------------------------------ forum index

/// Flat list of all forum sections with quick name filtering.
class ForumIndexPage extends StatefulWidget {
  const ForumIndexPage({super.key, required this.client});
  final FourpdaClient client;

  @override
  State<ForumIndexPage> createState() => _ForumIndexPageState();
}

class _ForumIndexPageState extends State<ForumIndexPage> {
  late Future<List<ForumIndexEntry>> _f = widget.client.forumIndex();
  final _filter = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final next = widget.client.forumIndex();
    setState(() => _f = next);
    try {
      await next;
    } catch (_) {}
  }

  void _open(ForumIndexEntry e) {
    if (e.link.isNotEmpty) {
      openLink(context, e.link);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => ForumPage(client: widget.client, id: e.id, title: e.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ForumIndexEntry>>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ErrorView(error: snap.error!, onRetry: _reload);
        }
        final all = snap.data!;
        final filtering = queryTokens(_q).isNotEmpty;
        final rows = filtering ? searchForumIndex(all, _q) : all;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _filter,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('forum_filter'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon:
                      _q.isEmpty
                          ? null
                          : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _filter.clear();
                              setState(() => _q = '');
                            },
                          ),
                ),
              ),
            ),
            Expanded(
              child:
                  rows.isEmpty
                      ? const Center(child: Text('Ничего не найдено'))
                      : RefreshIndicator(
                        onRefresh: _reload,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: rows.length,
                          itemBuilder: (context, i) {
                            final e = rows[i];
                            if (e.isHeader && !filtering) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  4,
                                ),
                                child: AutoTranslatedText(
                                  e.name,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleSmall?.copyWith(
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              );
                            }
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.forum_outlined),
                              title: AutoTranslatedText(e.name),
                              trailing:
                                  e.link.isNotEmpty
                                      ? const Icon(Icons.open_in_new, size: 16)
                                      : null,
                              onTap: () => _open(e),
                            );
                          },
                        ),
                      ),
            ),
          ],
        );
      },
    );
  }
}

// --------------------------------------------------------------------- forum

/// Forum section: breadcrumbs, BBCode description, announcements, subforums,
/// and paginated topics (`fs`).
class ForumPage extends StatefulWidget {
  const ForumPage({
    super.key,
    required this.client,
    required this.id,
    required this.title,
  });
  final FourpdaClient client;
  final int id;
  final String title;

  @override
  State<ForumPage> createState() => _ForumPageState();
}

class _ForumPageState extends State<ForumPage> {
  static const _pageSize = 30;
  int _offset = 0;
  late Future<ForumPageData> _f = _load();
  String _title = '';

  @override
  void initState() {
    super.initState();
    _title = widget.title;
  }

  Future<ForumPageData> _load() async {
    final p = await widget.client.forumPage(
      widget.id,
      offset: _offset,
      limit: _pageSize,
    );
    if (mounted && p.title.isNotEmpty && p.title != _title) {
      setState(() => _title = p.title);
    }
    return p;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _f = next);
    try {
      await next;
    } catch (_) {}
  }

  void _goto(int offset) {
    setState(() {
      _offset = offset < 0 ? 0 : offset;
      _f = _load();
    });
  }

  Future<void> _jump(int pages, int current) async {
    final c = TextEditingController(text: '${current + 1}');
    final n = await showDialog<int>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text('Страница (1–$pages)'),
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
    if (n != null && n >= 1 && n <= pages) _goto((n - 1) * _pageSize);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ThemedAppBar(
        title: AutoTranslatedText(
          _title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          IconButton(
            tooltip: 'Искать темы в этом разделе',
            icon: const Icon(Icons.search),
            onPressed:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder:
                        (_) => SearchPage(
                          client: widget.client,
                          initialTab: SearchTab.topics,
                          initialForum: ForumIndexEntry(
                            widget.id,
                            _title,
                            0,
                            '',
                          ),
                        ),
                  ),
                ),
          ),
        ],
      ),
      body: FutureBuilder<ForumPageData>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          return _content(context, snap.data!);
        },
      ),
    );
  }

  Widget _content(BuildContext context, ForumPageData p) {
    final t = Theme.of(context);
    final pages =
        p.totalTopics == 0 ? 1 : (p.totalTopics + _pageSize - 1) ~/ _pageSize;
    final current = _offset ~/ _pageSize;
    final first = _offset == 0;
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (first && p.crumbs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      p.crumbs.reversed.map((c) => c.name).join(' › '),
                      style: t.textTheme.labelSmall,
                    ),
                  ),
                if (first && p.description.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: BbcodeView(p.description),
                  ),
                if (first && p.announcements.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: ThemedCard(
                      child: ExpansionTile(
                        leading: const Icon(Icons.campaign_outlined),
                        title: Text(
                          'Объявления раздела (${p.announcements.length})',
                        ),
                        initiallyExpanded: p.announcements.length <= 3,
                        children: [
                          for (final a in p.announcements)
                            ListTile(
                              dense: true,
                              title: Text(a.title),
                              onTap:
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder:
                                          (_) => AnnouncementPage(
                                            client: widget.client,
                                            id: a.id,
                                            title: a.title,
                                          ),
                                    ),
                                  ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (first)
                  for (final s in p.subforums)
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: AutoTranslatedText(s.name),
                      onTap:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => ForumPage(
                                    client: widget.client,
                                    id: s.id,
                                    title: s.name,
                                  ),
                            ),
                          ),
                    ),
                if ((first &&
                        (p.subforums.isNotEmpty ||
                            p.announcements.isNotEmpty)) &&
                    p.topics.isNotEmpty)
                  const Divider(height: 1),
                for (final topic in p.topics)
                  TopicTile(client: widget.client, topic: topic),
                if (p.topics.isEmpty && p.subforums.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('В разделе нет тем')),
                  ),
              ],
            ),
          ),
        ),
        if (p.totalTopics > _pageSize)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'В начало',
                    onPressed: current > 0 ? () => _goto(0) : null,
                    icon: const Icon(Icons.first_page),
                  ),
                  IconButton(
                    tooltip: 'Назад',
                    onPressed:
                        current > 0 ? () => _goto(_offset - _pageSize) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  TextButton(
                    onPressed: () => _jump(pages, current),
                    child: Text(
                      'Стр. ${current + 1} из $pages · ${p.totalTopics} тем',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Вперёд',
                    onPressed:
                        p.hasMore ? () => _goto(_offset + _pageSize) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    tooltip: 'В конец',
                    onPressed:
                        current < pages - 1
                            ? () => _goto((pages - 1) * _pageSize)
                            : null,
                    icon: const Icon(Icons.last_page),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class TopicTile extends StatelessWidget {
  const TopicTile({super.key, required this.client, required this.topic});
  final FourpdaClient client;
  final TopicRow topic;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final meta = [
      if (topic.lastAuthor.isNotEmpty) topic.lastAuthor,
      fmtAgo(topic.lastTime),
      if (topic.replies > 0) '${topic.replies}',
    ].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      title: AutoTranslatedText(
        topic.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (topic.description.isNotEmpty)
            AutoTranslatedText(
              topic.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (meta.isNotEmpty) Text(meta, style: t.textTheme.labelSmall),
        ],
      ),
      onTap:
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder:
                  (_) => TopicPage(
                    client: client,
                    id: topic.id,
                    title: topic.title,
                  ),
            ),
          ),
    );
  }
}

// ------------------------------------------------------------------ announcement

class AnnouncementPage extends StatelessWidget {
  const AnnouncementPage({
    super.key,
    required this.client,
    required this.id,
    required this.title,
  });
  final FourpdaClient client;
  final int id;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ThemedAppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: AsyncView<Announcement>(
        load: () => client.announcement(id),
        builder:
            (context, a) => SelectionArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(a.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  BbcodeView(a.text),
                ],
              ),
            ),
      ),
    );
  }
}
