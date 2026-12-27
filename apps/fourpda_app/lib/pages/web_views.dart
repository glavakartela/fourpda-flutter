import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import 'profile.dart';
import 'search.dart';

/// История репутации пользователя внутри приложения.
class ReputationPage extends StatefulWidget {
  const ReputationPage({super.key, required this.memberId, this.nick});
  final int memberId;
  final String? nick;

  @override
  State<ReputationPage> createState() => _ReputationPageState();
}

class _ReputationPageState extends State<ReputationPage> {
  int _offset = 0;
  late Future<WebReputationPage> _future;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _future = _load();
    }
  }

  Future<WebReputationPage> _load() => fetchReputationPage(
    ClientScope.webOf(context),
    widget.memberId,
    offset: _offset,
  );

  void _goto(int page) {
    setState(() {
      _offset = (page < 1 ? 0 : page - 1) * 100;
      _future = _load();
    });
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final webUrl = reputationHistoryUrl(widget.memberId, offset: _offset);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.nick != null && widget.nick!.isNotEmpty
              ? 'Репутация: ${widget.nick}'
              : 'История репутации',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, webUrl);
              if (v == 'link') copyText(context, webUrl, 'Ссылка скопирована');
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebReputationPage>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final p = snap.data!;
          if (p.entries.isEmpty) {
            return const Center(child: Text('История репутации пуста'));
          }
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(8),
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: p.entries.length,
                    itemBuilder:
                        (context, i) => _ReputationCard(entry: p.entries[i]),
                  ),
                ),
              ),
              if (p.totalPages > 1)
                SafeArea(
                  top: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: p.page > 1 ? () => _goto(p.page - 1) : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('Стр. ${p.page} из ${p.totalPages}'),
                      IconButton(
                        tooltip: 'Вперёд',
                        onPressed: p.hasNext ? () => _goto(p.page + 1) : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ReputationCard extends StatelessWidget {
  const _ReputationCard({required this.entry});
  final WebReputationEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final pos = entry.isPositive;
    final badgeBg =
        pos == true
            ? cs.primaryContainer
            : pos == false
            ? cs.errorContainer
            : cs.surfaceContainerHighest;
    final badgeFg =
        pos == true
            ? cs.onPrimaryContainer
            : pos == false
            ? cs.onErrorContainer
            : cs.onSurfaceVariant;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    shape: BoxShape.circle,
                  ),
                  child:
                      pos != null
                          ? Icon(
                            pos ? Icons.add : Icons.remove,
                            size: 18,
                            color: badgeFg,
                          )
                          : entry.iconUrl.isNotEmpty
                          ? NetImage(entry.iconUrl, width: 18, height: 18)
                          : const Icon(Icons.thumbs_up_down_outlined, size: 16),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap:
                        entry.authorId > 0
                            ? () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => ProfileViewPage(
                                      memberId: entry.authorId,
                                    ),
                              ),
                            )
                            : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.authorNick.isEmpty ? 'Гость' : entry.authorNick,
                          style: t.textTheme.titleSmall,
                        ),
                        if (entry.date.isNotEmpty)
                          Text(
                            entry.date,
                            style: t.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (entry.reason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(entry.reason),
            ],
            if (entry.whereTitle.isNotEmpty) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap:
                    entry.whereUrl.isNotEmpty
                        ? () => openLink(context, entry.whereUrl)
                        : null,
                child: Text(
                  entry.whereTitle,
                  style: t.textTheme.labelMedium?.copyWith(
                    color: entry.whereUrl.isNotEmpty ? cs.primary : cs.outline,
                    decoration:
                        entry.whereUrl.isNotEmpty
                            ? TextDecoration.underline
                            : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Карточка устройства DevDB внутри приложения.
class DevDbPage extends StatefulWidget {
  const DevDbPage({super.key, required this.url, this.title});
  final String url;
  final String? title;

  @override
  State<DevDbPage> createState() => _DevDbPageState();
}

class _DevDbPageState extends State<DevDbPage> {
  late Future<({WebDevDbDevice? device, WebGenericPage? fallback})> _future;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _future = _load();
    }
  }

  Future<({WebDevDbDevice? device, WebGenericPage? fallback})> _load() async {
    final web = ClientScope.webOf(context);
    final page = await fetchWebPage(web, widget.url);
    if (page.status != 200) {
      final err = extractSiteErrorMessage(page.html);
      throw WebSiteException(
        err ?? 'Сайт ответил HTTP ${page.status}',
        statusCode: page.status,
        isCloudflare: isCloudflareChallenge(page.html),
      );
    }
    final dev = WebDevDbDevice.parse(page.html);
    if (dev != null) return (device: dev, fallback: null);
    final err = extractSiteErrorMessage(page.html);
    if (err != null) throw WebSiteException(err, statusCode: page.status);
    return (
      device: null,
      fallback: WebGenericPage.parse(page.html, page.finalUrl),
    );
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title ?? 'Устройство',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, widget.url);
              if (v == 'link') {
                copyText(context, widget.url, 'Ссылка скопирована');
              }
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<({WebDevDbDevice? device, WebGenericPage? fallback})>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final res = snap.data!;
          if (res.device == null && res.fallback != null) {
            final p = res.fallback!;
            return SelectionArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(p.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  BbcodeView.nodes(p.body),
                ],
              ),
            );
          }
          final d = res.device!;
          final t = Theme.of(context);
          final cs = t.colorScheme;
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (d.imageUrl.isNotEmpty)
                  Center(
                    child: GestureDetector(
                      onTap: () => showImageViewer(context, d.imageUrl),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: NetImage(d.imageUrl, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(d.name, style: t.textTheme.headlineSmall),
                    ),
                    if (d.rating.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.star, size: 16),
                        label: Text(
                          d.ratingText.isEmpty
                              ? d.rating
                              : '${d.rating} · ${d.ratingText}',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final sec in d.sections)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sec.title,
                            style: t.textTheme.titleSmall?.copyWith(
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final row in sec.rows)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 150,
                                    child: Text(
                                      row.label,
                                      style: t.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  Expanded(child: Text(row.value)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (d.topics.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Темы на форуме',
                            style: t.textTheme.titleSmall?.copyWith(
                              color: cs.primary,
                            ),
                          ),
                          for (final topic in d.topics)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.forum_outlined),
                              title: Text(topic.title),
                              onTap: () => openLink(context, topic.url),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Результаты поиска по сайту внутри приложения (темы/посты пользователя),
/// с плавным переходом к встроенному поиску при защите Cloudflare.
class WebSearchResultsPage extends StatefulWidget {
  const WebSearchResultsPage({
    super.key,
    required this.url,
    this.title,
    this.client,
    this.web,
    this.fallbackQuery,
  });
  final String url;
  final String? title;
  final FourpdaClient? client;
  final WebSession? web;
  final String? fallbackQuery;

  @override
  State<WebSearchResultsPage> createState() => _WebSearchResultsPageState();
}

class _WebSearchResultsPageState extends State<WebSearchResultsPage> {
  late String _url = widget.url;
  late Future<WebSearchPageData> _future;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _future = fetchWebSearch(widget.web ?? ClientScope.webOf(context), _url);
    }
  }

  Future<void> _reload() async {
    final next = fetchWebSearch(widget.web ?? ClientScope.webOf(context), _url);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  void _openUrl(String target) {
    setState(() {
      _url = target;
      _future = fetchWebSearch(widget.web ?? ClientScope.webOf(context), _url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client ?? ClientScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? 'Поиск 4PDA'),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, _url);
              if (v == 'link') {
                copyText(context, _url, 'Ссылка скопирована');
              }
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebSearchPageData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final err = snap.error!;
            final isCf = err is WebSiteException && err.isCloudflare;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatUserError(err), textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: _reload,
                          child: const Text('Повторить'),
                        ),
                        if (client != null)
                          FilledButton.icon(
                            icon: const Icon(Icons.search),
                            label: const Text('Поиск в приложении'),
                            onPressed:
                                () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder:
                                        (_) => SearchPage(
                                          client: client,
                                          initialQuery:
                                              widget.fallbackQuery ?? '',
                                          initialTab: SearchTab.topics,
                                        ),
                                  ),
                                ),
                          ),
                        if (isCf)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.open_in_browser),
                            label: const Text('Открыть в браузере'),
                            onPressed: () => openExternal(context, widget.url),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }
          final data = snap.data!;
          if (data.hits.isEmpty && data.announcements.isEmpty) {
            return const Center(child: Text('Ничего не найдено'));
          }
          final t = Theme.of(context);
          final cs = t.colorScheme;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (data.announcements.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          child: Card(
                            child: ExpansionTile(
                              leading: const Icon(Icons.campaign_outlined),
                              title: Text(
                                'Объявления сайта (${data.announcements.length})',
                              ),
                              initiallyExpanded: true,
                              children: [
                                for (final a in data.announcements)
                                  ListTile(
                                    dense: true,
                                    title: Text(a.title),
                                    onTap: () => openLink(context, a.url),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (data.hits.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text('Тем или постов не найдено'),
                          ),
                        )
                      else
                        for (final h in data.hits)
                          if (h.body.isNotEmpty)
                            Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => openLink(context, h.url),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        h.title,
                                        style: t.textTheme.titleSmall?.copyWith(
                                          color: cs.primary,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (h.author.isNotEmpty ||
                                          h.meta.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if (h.author.isNotEmpty) h.author,
                                            if (h.meta.isNotEmpty) h.meta,
                                          ].join(' · '),
                                          style: t.textTheme.labelSmall
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      BbcodeView.nodes(h.body),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            ListTile(
                              leading: const Icon(Icons.article_outlined),
                              title: Text(
                                h.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle:
                                  (h.snippet.isNotEmpty || h.meta.isNotEmpty)
                                      ? Text(
                                        [
                                          if (h.snippet.isNotEmpty) h.snippet,
                                          if (h.meta.isNotEmpty) h.meta,
                                        ].join('\n'),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                      : null,
                              onTap: () => openLink(context, h.url),
                            ),
                            const Divider(height: 1),
                          ],
                    ],
                  ),
                ),
              ),
              if (data.prevUrl != null || data.nextUrl != null)
                SafeArea(
                  top: false,
                  child: Material(
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                            onPressed:
                                data.prevUrl == null
                                    ? null
                                    : () => _openUrl(data.prevUrl!),
                            icon: const Icon(Icons.chevron_left),
                            label: const Text('Назад'),
                          ),
                          TextButton.icon(
                            onPressed:
                                data.nextUrl == null
                                    ? null
                                    : () => _openUrl(data.nextUrl!),
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(Icons.chevron_right),
                            label: const Text('Вперёд'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Просмотр любой прочей страницы 4pda.to (правила, справка и т. д.) внутри
/// приложения.
class SitePageScreen extends StatefulWidget {
  const SitePageScreen({super.key, required this.url, this.title});
  final String url;
  final String? title;

  @override
  State<SitePageScreen> createState() => _SitePageScreenState();
}

class _SitePageScreenState extends State<SitePageScreen> {
  late Future<WebGenericPage> _future;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _future = fetchGenericSitePage(ClientScope.webOf(context), widget.url);
    }
  }

  Future<void> _reload() async {
    final next = fetchGenericSitePage(ClientScope.webOf(context), widget.url);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title ?? '4PDA',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, widget.url);
              if (v == 'link') {
                copyText(context, widget.url, 'Ссылка скопирована');
              }
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebGenericPage>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final p = snap.data!;
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (p.announcements.isNotEmpty) ...[
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ExpansionTile(
                      leading: const Icon(Icons.campaign_outlined),
                      title: Text(
                        'Объявления сайта (${p.announcements.length})',
                      ),
                      children: [
                        for (final a in p.announcements)
                          ListTile(
                            dense: true,
                            title: Text(a.title),
                            onTap: () => openLink(context, a.url),
                          ),
                      ],
                    ),
                  ),
                ],
                Text(p.title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                BbcodeView.nodes(p.body),
              ],
            ),
          );
        },
      ),
    );
  }
}
