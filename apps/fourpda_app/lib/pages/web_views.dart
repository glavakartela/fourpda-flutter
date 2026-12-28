import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../l10n.dart';
import '../translator.dart';
import 'profile.dart';
import 'search.dart';

/// Диалог повышения (+) или понижения (-) репутации пользователя на 4PDA.
/// Возвращает `true`, если голос успешно отправлен.
Future<bool> showReputationVoteDialog(
  BuildContext context, {
  required int memberId,
  required String nick,
  required bool positive,
  int? postId,
}) async {
  final web = ClientScope.webOf(context);
  if (web == null) {
    snack(context, 'Войдите в аккаунт, чтобы менять репутацию');
    return false;
  }
  final ctrl = TextEditingController();
  var busy = false;
  String? err;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          Future<void> submit() async {
            final msg = ctrl.text.trim();
            if (msg.isEmpty) {
              setState(() => err = 'Укажите причину');
              return;
            }
            setState(() {
              busy = true;
              err = null;
            });
            try {
              final okMsg = await voteReputation(
                session: web,
                memberId: memberId,
                positive: positive,
                reason: msg,
                postId: postId,
              );
              if (ctx.mounted) {
                Navigator.of(ctx).pop(true);
                snack(context, okMsg);
              }
            } catch (e) {
              if (ctx.mounted) {
                setState(() {
                  busy = false;
                  err = formatUserError(e);
                });
              }
            }
          }

          return AlertDialog(
            title: Row(
              children: [
                Icon(
                  positive
                      ? Icons.thumb_up_outlined
                      : Icons.thumb_down_outlined,
                  color:
                      positive ? Colors.green : Theme.of(ctx).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${positive ? tr('rep_up') : tr('rep_down')}${nick.isNotEmpty ? ': $nick' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  enabled: !busy,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: tr('rep_reason_hint'),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => busy ? null : submit(),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    err!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(false),
                child: Text(tr('cancel')),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child:
                    busy
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : Text(positive ? '+1' : '-1'),
              ),
            ],
          );
        },
      );
    },
  );
  ctrl.dispose();
  return result == true;
}

/// История репутации пользователя внутри приложения со счётчиками +/-,
/// фильтрами (Все / Плюсы / Минусы), режимом «Получено / Выдано» и кнопками
/// голосования (+) / (-).
class ReputationPage extends StatefulWidget {
  const ReputationPage({super.key, required this.memberId, this.nick});
  final int memberId;
  final String? nick;

  @override
  State<ReputationPage> createState() => _ReputationPageState();
}

enum _RepFilter { all, positive, negative }

enum _RepSort { newest, oldest, plusesFirst, minusesFirst }

class _ReputationPageState extends State<ReputationPage> {
  int _offset = 0;
  String _mode = 'to';
  _RepFilter _filter = _RepFilter.all;
  _RepSort _sort = _RepSort.newest;
  String? _scanProgress;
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

  String get _serverOrder => _sort == _RepSort.oldest ? 'asc' : 'desc';

  Future<WebReputationPage> _load() {
    final web = ClientScope.webOf(context);
    if (_filter == _RepFilter.all) {
      return fetchReputationPage(
        web,
        widget.memberId,
        offset: _offset,
        mode: _mode,
        order: _serverOrder,
      );
    }
    return fetchReputationFiltered(
      web,
      widget.memberId,
      positive: _filter == _RepFilter.positive,
      mode: _mode,
      order: _serverOrder,
      startPage: _offset ~/ 100 + 1,
      maxPages: 10,
      onProgress: (scanned, total) {
        if (mounted && total > 1) {
          setState(() {
            _scanProgress = 'Поиск по страницам: $scanned из $total…';
          });
        }
      },
    ).whenComplete(() {
      if (mounted) setState(() => _scanProgress = null);
    });
  }

  void _goto(int page) {
    setState(() {
      _offset = (page < 1 ? 0 : page - 1) * 100;
      _scanProgress = null;
      _future = _load();
    });
  }

  void _setMode(String mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
      _offset = 0;
      _scanProgress = null;
      _future = _load();
    });
  }

  void _setFilter(_RepFilter next) {
    if (_filter == next) return;
    setState(() {
      _filter = next;
      _offset = 0;
      _scanProgress = null;
      _future = _load();
    });
  }

  void _setSort(_RepSort next) {
    if (_sort == next) return;
    final needsReload = (_sort == _RepSort.oldest) != (next == _RepSort.oldest);
    setState(() {
      _sort = next;
      if (needsReload) {
        _offset = 0;
        _scanProgress = null;
        _future = _load();
      }
    });
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  Future<void> _vote(bool positive) async {
    final ok = await showReputationVoteDialog(
      context,
      memberId: widget.memberId,
      nick: widget.nick ?? '',
      positive: positive,
    );
    if (ok && mounted) _reload();
  }

  List<WebReputationEntry> _applySort(List<WebReputationEntry> src) {
    final list = [...src];
    if (_sort == _RepSort.plusesFirst) {
      list.sort((a, b) {
        final av = a.isPositive == true ? 0 : (a.isPositive == false ? 2 : 1);
        final bv = b.isPositive == true ? 0 : (b.isPositive == false ? 2 : 1);
        return av.compareTo(bv);
      });
    } else if (_sort == _RepSort.minusesFirst) {
      list.sort((a, b) {
        final av = a.isPositive == false ? 0 : (a.isPositive == true ? 2 : 1);
        final bv = b.isPositive == false ? 0 : (b.isPositive == true ? 2 : 1);
        return av.compareTo(bv);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final web = ClientScope.webOf(context);
    final canVote =
        web != null && widget.memberId > 0 && web.memberId != widget.memberId;
    final webUrl = reputationHistoryUrl(widget.memberId, offset: _offset);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.nick != null && widget.nick!.isNotEmpty
              ? '${tr('reputation')}: ${widget.nick}'
              : tr('reputation'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (canVote) ...[
            IconButton(
              tooltip: tr('rep_up'),
              icon: const Icon(Icons.thumb_up_outlined),
              onPressed: () => _vote(true),
            ),
            IconButton(
              tooltip: tr('rep_down'),
              icon: const Icon(Icons.thumb_down_outlined),
              onPressed: () => _vote(false),
            ),
          ],
          PopupMenuButton<_RepSort>(
            tooltip: 'Сортировка',
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: _setSort,
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: _RepSort.newest,
                    child: Text('Сначала новые'),
                  ),
                  PopupMenuItem(
                    value: _RepSort.oldest,
                    child: Text('Сначала старые'),
                  ),
                  PopupMenuItem(
                    value: _RepSort.plusesFirst,
                    child: Text('Сначала плюсы (+)'),
                  ),
                  PopupMenuItem(
                    value: _RepSort.minusesFirst,
                    child: Text('Сначала минусы (-)'),
                  ),
                ],
          ),
          IconButton(
            tooltip: tr('refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, webUrl);
              if (v == 'link') copyText(context, webUrl, tr('link_copied'));
            },
            itemBuilder:
                (_) => [
                  PopupMenuItem(value: 'link', child: Text(tr('copy_link'))),
                  PopupMenuItem(value: 'web', child: Text(tr('open_browser'))),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebReputationPage>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (_scanProgress != null) ...[
                    const SizedBox(height: 12),
                    Text(_scanProgress!),
                  ],
                ],
              ),
            );
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final p = snap.data!;
          final cs = Theme.of(context).colorScheme;
          final filtered = _applySort(switch (_filter) {
            _RepFilter.all => p.entries,
            _RepFilter.positive =>
              p.entries.where((e) => e.isPositive == true).toList(),
            _RepFilter.negative =>
              p.entries.where((e) => e.isPositive == false).toList(),
          });
          final pos = p.positiveCount;
          final neg = p.negativeCount;
          final net = pos - neg;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<String>(
                            segments: [
                              ButtonSegment(
                                value: 'to',
                                label: Text(tr('rep_received')),
                              ),
                              ButtonSegment(
                                value: 'from',
                                label: Text(tr('rep_given')),
                              ),
                            ],
                            selected: {_mode},
                            onSelectionChanged: (s) => _setMode(s.first),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          selected: _filter == _RepFilter.all,
                          label: Text(
                            '${tr('rep_all')} (${net >= 0 ? '+$net' : '$net'})',
                          ),
                          onSelected: (_) => _setFilter(_RepFilter.all),
                        ),
                        FilterChip(
                          selected: _filter == _RepFilter.positive,
                          avatar: const Icon(
                            Icons.add_circle_outline,
                            size: 16,
                            color: Colors.green,
                          ),
                          label: Text(
                            '+$pos',
                            style: const TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onSelected: (_) => _setFilter(_RepFilter.positive),
                        ),
                        FilterChip(
                          selected: _filter == _RepFilter.negative,
                          avatar: Icon(
                            Icons.remove_circle_outline,
                            size: 16,
                            color: cs.error,
                          ),
                          label: Text(
                            '-$neg',
                            style: TextStyle(
                              color: cs.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onSelected: (_) => _setFilter(_RepFilter.negative),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child:
                    filtered.isEmpty
                        ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tr('nothing_found'),
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(color: cs.outline),
                                ),
                                if (_filter != _RepFilter.all &&
                                    p.page + 10 <= p.totalPages) ...[
                                  const SizedBox(height: 12),
                                  FilledButton.tonal(
                                    onPressed: () => _goto(p.page + 10),
                                    child: const Text(
                                      'Искать дальше по страницам',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                        : RefreshIndicator(
                          onRefresh: _reload,
                          child: ListView.builder(
                            padding: const EdgeInsets.all(8),
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: filtered.length,
                            itemBuilder:
                                (context, i) =>
                                    _ReputationCard(entry: filtered[i]),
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
                      Text(
                        '${tr('page')} ${p.page} ${tr('of')} ${p.totalPages}',
                      ),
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
            if (entry.reason.isNotEmpty || entry.reasonNodes.isNotEmpty) ...[
              const SizedBox(height: 8),
              entry.reasonNodes.isNotEmpty
                  ? TranslatableBbcodeView(
                    nodes: entry.reasonNodes,
                    showManualTrigger: false,
                  )
                  : TranslatableTextView(
                    entry.reason,
                    showManualTrigger: false,
                  ),
            ],
            if (entry.whereTitle.isNotEmpty) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap:
                    entry.whereUrl.isNotEmpty
                        ? () => openLink(context, entry.whereUrl)
                        : null,
                child: AutoTranslatedText(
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

/// Карточка устройства DevDB внутри приложения с вкладками:
/// Характеристики, Отзывы, Обсуждения, Прошивки и Публикации.
class DevDbPage extends StatefulWidget {
  const DevDbPage({super.key, required this.url, this.title});
  final String url;
  final String? title;

  @override
  State<DevDbPage> createState() => _DevDbPageState();
}

class _DevDbPageState extends State<DevDbPage> {
  String _reviewSort = 'date';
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

  String _sortedUrl() {
    final base = widget.url.split('#').first.split('?').first;
    if (_reviewSort == 'rate') return '$base?ecsort=rate&ecsortrev=0';
    if (_reviewSort == 'profit') return '$base?ecsort=profit&ecsortrev=0';
    return widget.url;
  }

  Future<({WebDevDbDevice? device, WebGenericPage? fallback})> _load() async {
    final web = ClientScope.webOf(context);
    final page = await fetchWebPage(web, _sortedUrl());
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

  void _setSort(String sort) {
    if (_reviewSort == sort) return;
    setState(() {
      _reviewSort = sort;
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({WebDevDbDevice? device, WebGenericPage? fallback})>(
      future: _future,
      builder: (context, snap) {
        final dev = snap.data?.device;
        if (snap.connectionState != ConnectionState.done || dev == null) {
          return Scaffold(
            appBar: AppBar(
              title: Text(
                widget.title ?? 'DevDB',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: _actions(context),
            ),
            body:
                snap.connectionState != ConnectionState.done
                    ? const Center(child: CircularProgressIndicator())
                    : snap.hasError
                    ? ErrorView(error: snap.error!, onRetry: _reload)
                    : _fallbackBody(context, snap.data!.fallback!),
          );
        }

        final discussions =
            dev.discussions.isNotEmpty
                ? dev.discussions
                : [
                  for (final t in dev.topics)
                    DevDbArticleItem(title: t.title, url: t.url),
                ];

        return DefaultTabController(
          length: 5,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                dev.name.isNotEmpty ? dev.name : (widget.title ?? 'DevDB'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: _actions(context),
              bottom: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: tr('devdb_specs')),
                  Tab(
                    text:
                        dev.reviewsTotal > 0
                            ? '${tr('devdb_reviews')} (${dev.reviewsTotal})'
                            : tr('devdb_reviews'),
                  ),
                  Tab(
                    text:
                        discussions.isNotEmpty
                            ? '${tr('devdb_discussions')} (${discussions.length})'
                            : tr('devdb_discussions'),
                  ),
                  Tab(
                    text:
                        dev.firmware.isNotEmpty
                            ? '${tr('devdb_firmware')} (${dev.firmware.length})'
                            : tr('devdb_firmware'),
                  ),
                  Tab(
                    text:
                        dev.publications.isNotEmpty
                            ? '${tr('devdb_publications')} (${dev.publications.length})'
                            : tr('devdb_publications'),
                  ),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _specsTab(context, dev),
                _reviewsTab(context, dev),
                _articlesTab(context, discussions, Icons.forum_outlined),
                _articlesTab(context, dev.firmware, Icons.system_update_alt),
                _articlesTab(context, dev.publications, Icons.article_outlined),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _actions(BuildContext context) => [
    IconButton(
      tooltip: tr('refresh'),
      icon: const Icon(Icons.refresh),
      onPressed: _reload,
    ),
    PopupMenuButton<String>(
      onSelected: (v) {
        if (v == 'web') openExternal(context, widget.url);
        if (v == 'link') copyText(context, widget.url, tr('link_copied'));
      },
      itemBuilder:
          (_) => [
            PopupMenuItem(value: 'link', child: Text(tr('copy_link'))),
            PopupMenuItem(value: 'web', child: Text(tr('open_browser'))),
          ],
    ),
  ];

  Widget _fallbackBody(BuildContext context, WebGenericPage p) {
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

  Widget _specsTab(BuildContext context, WebDevDbDevice d) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final photos =
        d.gallery.isNotEmpty
            ? d.gallery
            : d.imageUrl.isNotEmpty
            ? [DevDbPhoto(thumbUrl: d.imageUrl, fullUrl: d.imageUrl)]
            : const <DevDbPhoto>[];

    return SelectionArea(
      child: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (photos.length == 1)
              Center(
                child: GestureDetector(
                  onTap: () => showImageViewer(context, photos.first.fullUrl),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: NetImage(photos.first.thumbUrl, fit: BoxFit.contain),
                  ),
                ),
              )
            else if (photos.length > 1)
              SizedBox(
                height: 220,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final ph = photos[i];
                    return GestureDetector(
                      onTap: () => showImageViewer(context, ph.fullUrl),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: NetImage(
                          ph.thumbUrl,
                          height: 220,
                          fit: BoxFit.contain,
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 12),
            Text(d.name, style: t.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (d.rating.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.star, size: 16),
                    label: Text(
                      d.ratingText.isEmpty
                          ? d.rating
                          : '${d.rating} · ${d.ratingText}',
                    ),
                  ),
                if (d.wantCount != null)
                  Chip(
                    avatar: const Icon(Icons.favorite_outline, size: 16),
                    label: Text('${tr('devdb_want')}: ${d.wantCount}'),
                  ),
              ],
            ),
            if (d.ratingCriteria.isNotEmpty) ...[
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final c in d.ratingCriteria)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      c.votes > 0
                                          ? '${c.name} (${c.votes})'
                                          : c.name,
                                      style: t.textTheme.bodySmall,
                                    ),
                                  ),
                                  Text(
                                    c.label,
                                    style: t.textTheme.labelSmall?.copyWith(
                                      color: cs.primary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              LinearProgressIndicator(
                                value: (c.score / 5.0).clamp(0.0, 1.0),
                                minHeight: 5,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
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
          ],
        ),
      ),
    );
  }

  Widget _reviewsTab(BuildContext context, WebDevDbDevice d) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.all(12),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'date',
                    label: Text(tr('devdb_sort_date')),
                  ),
                  ButtonSegment(
                    value: 'rate',
                    label: Text(tr('devdb_sort_rate')),
                  ),
                  ButtonSegment(
                    value: 'profit',
                    label: Text(tr('devdb_sort_profit')),
                  ),
                ],
                selected: {_reviewSort},
                onSelectionChanged: (s) => _setSort(s.first),
              ),
              if (d.addCommentUrl.isNotEmpty)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: Text(tr('devdb_write_review')),
                  onPressed: () => openExternal(context, d.addCommentUrl),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (d.reviews.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  tr('devdb_no_reviews'),
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.outline),
                ),
              ),
            )
          else
            for (final r in d.reviews)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (r.score.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${r.score}/10',
                                style: t.textTheme.labelMedium?.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InkWell(
                              onTap:
                                  r.authorId > 0
                                      ? () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder:
                                              (_) => ProfileViewPage(
                                                memberId: r.authorId,
                                              ),
                                        ),
                                      )
                                      : null,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.author.isEmpty ? '4PDA' : r.author,
                                    style: t.textTheme.titleSmall?.copyWith(
                                      color: r.authorId > 0 ? cs.primary : null,
                                    ),
                                  ),
                                  if (r.date.isNotEmpty)
                                    Text(
                                      r.date,
                                      style: t.textTheme.labelSmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (r.likes > 0 || r.dislikes > 0)
                            Text(
                              '+${r.likes} / -${r.dislikes}',
                              style: t.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      if (r.text.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        TranslatableTextView(r.text),
                      ],
                      if (r.criteria.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final c in r.criteria)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  '${c.name}: ${c.label.isNotEmpty ? c.label : '${c.score}/5'}',
                                  style: t.textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _articlesTab(
    BuildContext context,
    List<DevDbArticleItem> items,
    IconData icon,
  ) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            Center(
              child: Text(
                tr('devdb_no_items'),
                style: t.textTheme.bodyMedium?.copyWith(color: cs.outline),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final item = items[i];
          final sub = [
            if (item.description.isNotEmpty) item.description,
            if (item.updated.isNotEmpty) item.updated,
          ].join(' · ');
          return ListTile(
            leading: Icon(icon),
            title: Text(item.title),
            subtitle: sub.isEmpty ? null : Text(sub),
            onTap: () => openLink(context, item.url),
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
                                      AutoTranslatedText(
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
                                      TranslatableBbcodeView(nodes: h.body),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            ListTile(
                              leading: const Icon(Icons.article_outlined),
                              title: AutoTranslatedText(
                                h.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle:
                                  (h.snippet.isNotEmpty || h.meta.isNotEmpty)
                                      ? AutoTranslatedText(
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
