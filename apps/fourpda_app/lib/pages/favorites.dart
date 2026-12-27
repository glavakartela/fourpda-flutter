import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import '../l10n.dart';
import '../local_store.dart';
import '../translator.dart';
import 'forum.dart';
import 'profile.dart';
import 'topic.dart';

enum FavoritesTab { favorites, mentions }

/// Избранное и упоминания внутри приложения:
/// - вкладка «Избранное»: серверное избранное по протоколу (`mf`) и с сайта
///   (`act=fav`), протокольные закладки (`mb`) и локальные звёздочки;
/// - вкладка «Упоминания»: упоминания (`mn` / `act=mentions`) и системные
///   оповещения 4PDA из QMS.
class FavoritesPage extends StatefulWidget {
  const FavoritesPage({
    super.key,
    required this.client,
    this.web,
    this.initialTab = FavoritesTab.favorites,
  });
  final FourpdaClient client;
  final WebSession? web;
  final FavoritesTab initialTab;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  late FavoritesTab _tab = widget.initialTab;

  List<WebFavoriteItem> _serverFavs = const [];
  List<ServerBookmark> _bookmarks = const [];
  bool _favsLoading = false;

  List<WebMentionItem> _mentions = const [];
  List<QmsMessage> _systemAlerts = const [];
  bool _mentionsLoading = false;

  WebSession? get _web => widget.web ?? ClientScope.webOf(context);
  bool _loadedOnce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedOnce) {
      _loadedOnce = true;
      _loadFavorites();
      _loadMentions();
    }
  }

  Future<void> _loadFavorites() async {
    setState(() => _favsLoading = true);
    final web = _web;
    final merged = <WebFavoriteItem>[];
    final seenTopics = <int>{};
    final seenForums = <int>{};
    List<ServerBookmark> bm = const [];

    // 1. Нативное избранное по протоколу (`mf`): не зависит от веб-куки.
    try {
      final protoFavs = await widget.client.memberFavorites();
      for (final f in protoFavs) {
        if (seenTopics.add(f.topicId)) {
          merged.add(
            WebFavoriteItem(
              topicId: f.topicId,
              forumId: 0,
              title: f.title,
              subtitle: f.description,
              lastAuthor: f.lastAuthor,
              lastTime: f.lastTime > 0 ? fmtAgo(f.lastTime) : '',
              unread: f.unread,
              pinned: f.pinned,
              isForum: false,
            ),
          );
        }
      }
    } catch (_) {}

    // 2. Серверное избранное с сайта (`act=fav`), если веб-куки приняты.
    if (web != null) {
      try {
        final page = await fetchWebFavorites(web);
        if (page.loggedIn) {
          for (final f in page.items) {
            if (f.isForum) {
              if (seenForums.add(f.forumId)) merged.add(f);
            } else if (seenTopics.add(f.topicId)) {
              merged.add(f);
            }
          }
        }
      } catch (_) {}
    }

    // 3. Закладки 4PDA (`mb`).
    try {
      bm = await widget.client.serverBookmarks();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _serverFavs = merged;
      _bookmarks = bm;
      _favsLoading = false;
    });
  }

  Future<void> _loadMentions() async {
    final web = _web;
    setState(() => _mentionsLoading = true);
    final items = <WebMentionItem>[];
    final seen = <String>{};
    List<QmsMessage> alerts = const [];

    // 1. Протокольные упоминания (`mn`).
    try {
      final proto = await widget.client.memberMentions();
      for (final m in proto) {
        final url =
            m.postId > 0
                ? topicUrl(topicId: m.topicId, postId: m.postId)
                : m.topicId > 0
                ? topicUrl(topicId: m.topicId)
                : '';
        if (url.isNotEmpty && seen.add('$url|${m.title}')) {
          items.add(
            WebMentionItem(
              postId: m.postId,
              topicId: m.topicId,
              title: m.title,
              url: url,
              authorId: 0,
              authorNick: m.author,
              date: m.time > 0 ? fmtAgo(m.time) : '',
              snippet: '',
              unread: false,
            ),
          );
        }
      }
    } catch (_) {}

    // 2. Упоминания с сайта (`act=mentions`), если веб-куки приняты.
    if (web != null) {
      try {
        final page = await fetchWebMentions(web);
        if (page.loggedIn) {
          for (final m in page.items) {
            if (seen.add('${m.url}|${m.title}')) items.add(m);
          }
        }
      } catch (_) {}

      // 3. Системные оповещения 4PDA из QMS.
      try {
        final contacts = await widget.client.qmsContacts();
        for (final c in contacts) {
          if (c.isSystem && c.dialogs.isNotEmpty) {
            final thread = await widget.client.qmsThread(
              c.dialogs.first.id,
              last: 25,
            );
            alerts = thread.messages.reversed.toList();
            break;
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _mentions = items;
      _systemAlerts = alerts;
      _mentionsLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<FavoritesTab>(
                  segments: [
                    ButtonSegment(
                      value: FavoritesTab.favorites,
                      icon: const Icon(Icons.star_outline),
                      label: Text(tr('tab_favorites')),
                    ),
                    ButtonSegment(
                      value: FavoritesTab.mentions,
                      icon: const Icon(Icons.alternate_email),
                      label: Text(tr('mentions')),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              IconButton(
                tooltip: 'Обновить',
                icon: const Icon(Icons.refresh),
                onPressed:
                    _tab == FavoritesTab.favorites
                        ? _loadFavorites
                        : _loadMentions,
              ),
            ],
          ),
        ),
        Expanded(
          child:
              _tab == FavoritesTab.favorites
                  ? _buildFavorites(context)
                  : _buildMentions(context),
        ),
      ],
    );
  }

  Widget _buildFavorites(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final web = _web;

    return ListenableBuilder(
      listenable: LocalFavorites.instance,
      builder: (context, _) {
        final local = LocalFavorites.instance.items;
        return RefreshIndicator(
          onRefresh: _loadFavorites,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (_favsLoading) const LinearProgressIndicator(),
              if (_serverFavs.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Избранное аккаунта (${_serverFavs.length})',
                    style: t.textTheme.titleSmall?.copyWith(color: cs.primary),
                  ),
                ),
                for (final f in _serverFavs)
                  ListTile(
                    leading: Badge(
                      isLabelVisible: f.unread,
                      child: Icon(
                        f.isForum
                            ? Icons.folder_outlined
                            : f.pinned
                            ? Icons.push_pin_outlined
                            : Icons.star,
                      ),
                    ),
                    title: AutoTranslatedText(
                      f.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          f.unread
                              ? const TextStyle(fontWeight: FontWeight.w600)
                              : null,
                    ),
                    subtitle:
                        [
                              if (f.subtitle.isNotEmpty) f.subtitle,
                              if (f.lastAuthor.isNotEmpty) f.lastAuthor,
                              if (f.lastTime.isNotEmpty) f.lastTime,
                            ].isEmpty
                            ? null
                            : Text(
                              [
                                if (f.subtitle.isNotEmpty) f.subtitle,
                                if (f.lastAuthor.isNotEmpty) f.lastAuthor,
                                if (f.lastTime.isNotEmpty) f.lastTime,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.labelSmall,
                            ),
                    onTap: () {
                      if (f.isForum && f.forumId > 0) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => ForumPage(
                                  client: widget.client,
                                  id: f.forumId,
                                  title: f.title,
                                ),
                          ),
                        );
                      } else if (f.topicId > 0) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => TopicPage(
                                  client: widget.client,
                                  id: f.topicId,
                                  title: f.title,
                                ),
                          ),
                        );
                      }
                    },
                  ),
              ],
              if (local.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Сохранённые на устройстве (${local.length})',
                    style: t.textTheme.titleSmall?.copyWith(color: cs.primary),
                  ),
                ),
                for (final f in local)
                  ListTile(
                    leading: const Icon(Icons.bookmark_outline),
                    title: AutoTranslatedText(
                      f.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Убрать',
                      icon: const Icon(Icons.close),
                      onPressed:
                          () => LocalFavorites.instance.toggle(f.id, f.title),
                    ),
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => TopicPage(
                                  client: widget.client,
                                  id: f.id,
                                  title: f.title,
                                ),
                          ),
                        ),
                  ),
              ],
              if (_bookmarks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'Закладки 4PDA',
                    style: t.textTheme.titleSmall?.copyWith(color: cs.primary),
                  ),
                ),
                for (final b in _bookmarks)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.link),
                    title: Text(b.title),
                    onTap: () => openLink(context, b.url),
                  ),
              ],
              if (!_favsLoading &&
                  _serverFavs.isEmpty &&
                  local.isEmpty &&
                  _bookmarks.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      web == null
                          ? 'Откройте любую тему и нажмите ☆, чтобы добавить её сюда, либо войдите в аккаунт.'
                          : 'Избранное пока пусто. Откройте тему и нажмите ☆ в заголовке.',
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium?.copyWith(
                        color: cs.outline,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMentions(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final web = _web;

    if (web == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Упоминания и системные оповещения доступны после входа в аккаунт.',
            textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium?.copyWith(color: cs.outline),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadMentions,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (_mentionsLoading) const LinearProgressIndicator(),
          if (_mentions.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Упоминания (${_mentions.length})',
                style: t.textTheme.titleSmall?.copyWith(color: cs.primary),
              ),
            ),
            for (final m in _mentions)
              ListTile(
                leading: Badge(
                  isLabelVisible: m.unread,
                  child: const Icon(Icons.alternate_email),
                ),
                title: Text(
                  m.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (m.authorNick.isNotEmpty) m.authorNick,
                    if (m.date.isNotEmpty) m.date,
                  ].join(' · '),
                  style: t.textTheme.labelSmall,
                ),
                onTap: () => openLink(context, m.url),
                trailing:
                    m.authorId > 0
                        ? IconButton(
                          tooltip: 'Профиль автора',
                          icon: const Icon(Icons.person_outline, size: 20),
                          onPressed:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) =>
                                          ProfileViewPage(memberId: m.authorId),
                                ),
                              ),
                        )
                        : null,
              ),
          ],
          if (_systemAlerts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'Оповещения 4PDA',
                style: t.textTheme.titleSmall?.copyWith(color: cs.primary),
              ),
            ),
            for (final a in _systemAlerts)
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: Text(
                  htmlUnescape(a.text.replaceAll(RegExp(r'\[/?[^\]]+\]'), '')),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(fmtAgo(a.time), style: t.textTheme.labelSmall),
              ),
          ],
          if (!_mentionsLoading && _mentions.isEmpty && _systemAlerts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'Упоминаний пока нет.',
                  textAlign: TextAlign.center,
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.outline),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
