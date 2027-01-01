import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../theme_engine.dart';
import 'forum.dart';
import 'news.dart';

enum SearchTab { forums, topics, news }

/// Поиск. Серверной команды поиска в трассах нет, поэтому поиск идёт на
/// стороне клиента (см. `search.dart` в `fourpda_protocol`):
/// - «Разделы»: мгновенный фильтр по списку разделов;
/// - «Темы»: просмотр тем выбранного раздела страницами с отбором по
///   названию, описанию и нику последнего автора;
/// - «Новости»: просмотр ленты с отбором по заголовку, лиду, автору, тегам.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.client,
    this.initialQuery = '',
    this.initialTab = SearchTab.forums,
    this.initialForum,
  });
  final FourpdaClient client;
  final String initialQuery;
  final SearchTab initialTab;
  final ForumIndexEntry? initialForum;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: SearchTab.values.length,
    vsync: this,
    initialIndex: widget.initialTab.index,
  );
  late final TextEditingController _q = TextEditingController(
    text: widget.initialQuery,
  );

  // разделы
  List<ForumIndexEntry>? _index;
  Object? _indexError;

  // темы
  ForumIndexEntry? _forum;
  bool _deep = false;
  final List<TopicHit> _topicHits = [];
  ScanProgress? _progress;
  StreamSubscription<TopicHit>? _topicSub;
  bool _topicsRunning = false;
  Object? _topicError;
  bool _topicsStarted = false;

  // новости
  final List<NewsItem> _newsHits = [];
  StreamSubscription<NewsItem>? _newsSub;
  bool _newsRunning = false;
  Object? _newsError;
  bool _newsStarted = false;

  @override
  void initState() {
    super.initState();
    _forum = widget.initialForum;
    widget.client
        .forumIndex()
        .then((v) {
          if (mounted) setState(() => _index = v);
        })
        .catchError((Object e) {
          if (mounted) setState(() => _indexError = e);
        });
    _tabs.addListener(() => setState(() {}));
    if (widget.initialQuery.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _submit());
    }
  }

  @override
  void dispose() {
    _topicSub?.cancel();
    _newsSub?.cancel();
    _tabs.dispose();
    _q.dispose();
    super.dispose();
  }

  SearchTab get _tab => SearchTab.values[_tabs.index];

  void _submit() {
    final q = _q.text.trim();
    if (queryTokens(q).isEmpty) return;
    switch (_tab) {
      case SearchTab.forums:
        setState(() {});
      case SearchTab.topics:
        _startTopics(q);
      case SearchTab.news:
        _startNews(q);
    }
  }

  void _startTopics(String q) {
    final f = _forum;
    if (f == null) {
      snack(context, 'Сначала выбери раздел, в котором искать');
      return;
    }
    _topicSub?.cancel();
    setState(() {
      _topicHits.clear();
      _topicError = null;
      _topicsRunning = true;
      _topicsStarted = true;
      _progress = null;
    });
    _topicSub = scanForumTopics(
      widget.client,
      f.id,
      q,
      deep: _deep,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    ).listen(
      (h) {
        if (mounted)
          setState(() {
            final i = _topicHits.indexWhere((x) => x.score < h.score);
            if (i < 0) {
              _topicHits.add(h);
            } else {
              _topicHits.insert(i, h);
            }
          });
      },
      onError: (Object e) {
        if (mounted) {
          setState(() {
            _topicError = e;
            _topicsRunning = false;
          });
        }
      },
      onDone: () {
        if (mounted) setState(() => _topicsRunning = false);
      },
      cancelOnError: true,
    );
  }

  void _startNews(String q) {
    _newsSub?.cancel();
    setState(() {
      _newsHits.clear();
      _newsError = null;
      _newsRunning = true;
      _newsStarted = true;
    });
    _newsSub = scanNews(widget.client, q).listen(
      (n) {
        if (mounted) setState(() => _newsHits.add(n));
      },
      onError: (Object e) {
        if (mounted) {
          setState(() {
            _newsError = e;
            _newsRunning = false;
          });
        }
      },
      onDone: () {
        if (mounted) setState(() => _newsRunning = false);
      },
      cancelOnError: true,
    );
  }

  void _stop() {
    _topicSub?.cancel();
    _newsSub?.cancel();
    setState(() {
      _topicsRunning = false;
      _newsRunning = false;
    });
  }

  Future<void> _pickForum() async {
    final all = _index;
    if (all == null) {
      snack(context, 'Список разделов ещё загружается');
      return;
    }
    final picked = await showDialog<ForumIndexEntry>(
      context: context,
      builder: (ctx) => _ForumPickerDialog(all: all),
    );
    if (picked != null) setState(() => _forum = picked);
  }

  @override
  Widget build(BuildContext context) {
    final running =
        (_tab == SearchTab.topics && _topicsRunning) ||
        (_tab == SearchTab.news && _newsRunning);
    return Scaffold(
      appBar: ThemedAppBar(
        title: TextField(
          controller: _q,
          autofocus: widget.initialQuery.isEmpty,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_tab == SearchTab.forums) setState(() {});
          },
          decoration: const InputDecoration(
            hintText: 'Что ищем?',
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (running)
            IconButton(
              tooltip: 'Остановить',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: _stop,
            )
          else
            IconButton(
              tooltip: 'Искать',
              icon: const Icon(Icons.search),
              onPressed: _submit,
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Разделы'),
            Tab(text: 'Темы'),
            Tab(text: 'Новости'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [_forumsTab(), _topicsTab(), _newsTab()],
      ),
    );
  }

  // ------------------------------------------------------------------ вкладки

  Widget _forumsTab() {
    if (_indexError != null) return ErrorView(error: _indexError!);
    final all = _index;
    if (all == null) return const Center(child: CircularProgressIndicator());
    if (queryTokens(_q.text).isEmpty) {
      return const _Hint('Введи название раздела, например «android игры».');
    }
    final rows = searchForumIndex(all, _q.text);
    if (rows.isEmpty) return const _Hint('Разделов с такими словами нет.');
    return ListView(
      children: [
        for (final e in rows)
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: Text(e.name),
            onTap:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder:
                        (_) => ForumPage(
                          client: widget.client,
                          id: e.id,
                          title: e.name,
                        ),
                  ),
                ),
          ),
      ],
    );
  }

  Widget _topicsTab() {
    final f = _forum;
    final p = _progress;
    return Column(
      children: [
        ListTile(
          dense: true,
          leading: const Icon(Icons.folder_open),
          title: Text(f == null ? 'Раздел не выбран' : f.name),
          subtitle: const Text('Где искать темы'),
          trailing: TextButton(
            onPressed: _pickForum,
            child: const Text('Выбрать'),
          ),
        ),
        ThemedSwitchTile(
          dense: true,
          title: const Text('Включая подразделы'),
          subtitle: const Text('Дольше: просматривается больше страниц'),
          value: _deep,
          onChanged: (v) => setState(() => _deep = v),
        ),
        if (_topicsRunning)
          LinearProgressIndicator(
            value:
                (p != null && p.total > 0)
                    ? (p.scanned / p.total).clamp(0.0, 1.0)
                    : null,
          ),
        if (p != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Просмотрено ${p.scanned} из ${p.total} (${p.forumTitle}), найдено ${_topicHits.length}',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
        if (_topicError != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '$_topicError',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Expanded(
          child:
              !_topicsStarted
                  ? const _Hint(
                    'Поиск по названию, описанию и автору последнего ответа '
                    'в темах выбранного раздела.',
                  )
                  : (_topicHits.isEmpty && !_topicsRunning)
                  ? const _Hint('Ничего не найдено.')
                  : ListView(
                    children: [
                      for (final h in _topicHits)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TopicTile(client: widget.client, topic: h.topic),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                              child: Text(
                                h.forumTitle,
                                style: Theme.of(
                                  context,
                                ).textTheme.labelSmall?.copyWith(
                                  color: Theme.of(context).colorScheme.outline,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
        ),
      ],
    );
  }

  Widget _newsTab() {
    return Column(
      children: [
        if (_newsRunning) const LinearProgressIndicator(),
        if (_newsError != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '$_newsError',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Expanded(
          child:
              !_newsStarted
                  ? const _Hint(
                    'Ищем по заголовку, лиду, автору и тегам, просматривая до '
                    '600 последних новостей.',
                  )
                  : (_newsHits.isEmpty && !_newsRunning)
                  ? const _Hint('Ничего не найдено.')
                  : ListView.builder(
                    itemCount: _newsHits.length,
                    itemBuilder:
                        (context, i) => NewsCard(
                          item: _newsHits[i],
                          onTap:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) => NewsArticlePage(
                                        client: widget.client,
                                        id: _newsHits[i].id,
                                        preview: _newsHits[i],
                                      ),
                                ),
                              ),
                        ),
                  ),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
    ),
  );
}

class _ForumPickerDialog extends StatefulWidget {
  const _ForumPickerDialog({required this.all});
  final List<ForumIndexEntry> all;

  @override
  State<_ForumPickerDialog> createState() => _ForumPickerDialogState();
}

class _ForumPickerDialogState extends State<_ForumPickerDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final rows =
        queryTokens(_q).isEmpty
            ? [
              for (final e in widget.all)
                if (!e.isHeader) e,
            ]
            : searchForumIndex(widget.all, _q);
    return AlertDialog(
      title: const Text('Раздел'),
      content: SizedBox(
        width: 400,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Фильтр',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder:
                    (context, i) => ListTile(
                      dense: true,
                      title: Text(rows[i].name),
                      onTap: () => Navigator.of(context).pop(rows[i]),
                    ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}
