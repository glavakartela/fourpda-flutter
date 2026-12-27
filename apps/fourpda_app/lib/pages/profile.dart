import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';
import 'web_views.dart';

/// Свой профиль: данные аккаунта (`ms`) и подробная информация с сайта.
/// Все вкладки (репутация, темы, посты, устройства) открываются внутри приложения.
class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.client,
    required this.authenticated,
    this.web,
    this.onLogout,
  });
  final FourpdaClient client;
  final bool authenticated;

  /// Данные для чтения профиля с сайта (member_id и login_key как pass_hash).
  final WebSession? web;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) {
    if (!authenticated) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_outline,
                size: 56,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'Вы просматриваете 4PDA как гость',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Войдите в аккаунт, чтобы открыть свой профиль, избранное, уведомления и сообщения QMS.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (onLogout != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onLogout,
                  icon: const Icon(Icons.login),
                  label: const Text('Войти в аккаунт'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return AsyncView<ProfileSummary>(
      load: client.profileSummary,
      builder: (context, me) {
        final t = Theme.of(context);
        final topicsUrl = userTopicsSearchUrl(me.nick);
        final postsUrl = userPostsSearchUrl(me.nick);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ProfileAvatar(
                memberId: me.memberId,
                fallbackUrl: me.avatarUrl,
                nick: me.nick,
                radius: 44,
                fetchProfile: true,
              ),
            ),
            const SizedBox(height: 12),
            Center(child: Text(me.nick, style: t.textTheme.headlineSmall)),
            Center(
              child: Text('ID ${me.memberId}', style: t.textTheme.labelLarge),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.thumbs_up_down_outlined),
                  label: const Text('Репутация'),
                  onPressed:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => ReputationPage(
                                memberId: me.memberId,
                                nick: me.nick,
                              ),
                        ),
                      ),
                ),
                if (topicsUrl != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.topic_outlined),
                    label: const Text('Мои темы'),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => WebSearchResultsPage(
                                  url: topicsUrl,
                                  title: 'Темы: ${me.nick}',
                                  client: client,
                                  web: web,
                                  fallbackQuery: me.nick,
                                ),
                          ),
                        ),
                  ),
                if (postsUrl != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Мои посты'),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => WebSearchResultsPage(
                                  url: postsUrl,
                                  title: 'Посты: ${me.nick}',
                                  client: client,
                                  web: web,
                                  fallbackQuery: me.nick,
                                ),
                          ),
                        ),
                  ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Копировать ID'),
                  onPressed:
                      () =>
                          copyText(context, '${me.memberId}', 'ID скопирован'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                'Постов на форуме: ${me.forumPosts}',
                style: t.textTheme.titleMedium,
              ),
            ),
            WebProfileView(memberId: me.memberId),
            if (onLogout != null) ...[
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Выйти из аккаунта'),
                onTap: onLogout,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Страница профиля с сайта, кэшируется на 30 минут (используется шапкой и
/// аватарками в постах). Одновременно идут не больше трёх загрузок.
final Map<int, ({DateTime at, Future<WebPage> page})> _webCache = {};

int _active = 0;
final List<Completer<void>> _waiters = [];

Future<T> _gated<T>(Future<T> Function() job) async {
  while (_active >= 2) {
    final c = Completer<void>();
    _waiters.add(c);
    await c.future;
  }
  _active++;
  try {
    return await job();
  } finally {
    _active--;
    if (_waiters.isNotEmpty) _waiters.removeAt(0).complete();
  }
}

Future<WebPage> loadWebPage(
  int memberId, {
  WebSession? web,
  bool force = false,
}) {
  final c = _webCache[memberId];
  if (!force && c != null && DateTime.now().difference(c.at).inMinutes < 30) {
    return c.page;
  }
  final f = _gated(
    () =>
        fetchWebPage(web, 'https://4pda.to/forum/index.php?showuser=$memberId'),
  );
  _webCache[memberId] = (at: DateTime.now(), page: f);
  void dropIfStale() {
    if (identical(_webCache[memberId]?.page, f)) _webCache.remove(memberId);
  }

  f.then((p) {
    if (p.status != 200) dropIfStale();
  }, onError: (_) => dropIfStale());
  return f;
}

/// Аватар пользователя: использует переданный [fallbackUrl] (из поста,
/// комментария, QMS или `ms`), а при [fetchProfile] подгружает его со страницы
/// профиля. При ошибке загрузки картинки аккуратно показывает первую букву ника.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.memberId,
    this.fallbackUrl = '',
    this.nick = '',
    this.radius = 24,
    this.fetchProfile = false,
  });
  final int memberId;
  final String fallbackUrl, nick;
  final double radius;
  final bool fetchProfile;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final web = ClientScope.webOf(context);
    Widget letter() => CircleAvatar(
      radius: radius,
      backgroundColor: t.colorScheme.primaryContainer,
      child: Text(
        nick.isEmpty ? '?' : String.fromCharCode(nick.runes.first),
        style: radius > 30 ? t.textTheme.headlineMedium : null,
      ),
    );
    Widget photo(String url) => ClipOval(
      child: SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: NetImage(
          url,
          width: radius * 2,
          height: radius * 2,
          errorWidget: letter(),
        ),
      ),
    );

    final direct = normalizeImageUrl(fallbackUrl);
    if (!fetchProfile || direct.startsWith('http')) {
      return direct.startsWith('http') ? photo(direct) : letter();
    }
    return FutureBuilder<WebPage>(
      future: memberId > 0 ? loadWebPage(memberId, web: web) : null,
      builder: (context, snap) {
        final page = snap.data;
        final fromWeb =
            (page != null && page.status == 200)
                ? WebProfile.parse(page.html)?.avatarUrl
                : null;
        final url = normalizeImageUrl(
          (fromWeb != null && fromWeb.isNotEmpty) ? fromWeb : fallbackUrl,
        );
        return url.startsWith('http') ? photo(url) : letter();
      },
    );
  }
}

/// Профиль любого участника: статус, репутация, темы, регистрация, устройства,
/// достижения. Все внутренние ссылки открываются внутри приложения.
class WebProfileView extends StatelessWidget {
  const WebProfileView({
    super.key,
    required this.memberId,
    this.identity = false,
  });
  final int memberId;
  final bool identity;

  @override
  Widget build(BuildContext context) {
    final web = ClientScope.webOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: AsyncView<WebPage>(
        load: () => loadWebPage(memberId, web: web),
        builder: (context, page) => _body(context, page),
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    ),
  );

  Widget _body(BuildContext context, WebPage page) {
    if (page.status != 200) {
      return _note(
        context,
        'Сайт ответил HTTP ${page.status}, профиль не загружен.',
      );
    }
    final p = WebProfile.parse(page.html);
    if (p == null) {
      return _note(
        context,
        'Страница пришла, но разобрать профиль не удалось.',
      );
    }
    final t = Theme.of(context);
    Widget row(String k, String? v, {VoidCallback? onTap}) =>
        (v == null || v.isEmpty)
            ? const SizedBox.shrink()
            : InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 150,
                      child: Text(k, style: t.textTheme.bodySmall),
                    ),
                    Expanded(
                      child: Text(
                        v,
                        style:
                            onTap == null
                                ? null
                                : TextStyle(
                                  color: t.colorScheme.primary,
                                  decoration: TextDecoration.underline,
                                ),
                      ),
                    ),
                  ],
                ),
              ),
            );
    String? n(int? v) => v?.toString();
    final topicsUrl = userTopicsSearchUrl(p.nick);
    final postsUrl = userPostsSearchUrl(p.nick);
    final client = ClientScope.maybeOf(context);
    final web = ClientScope.webOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (identity)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              children: [
                ProfileAvatar(
                  memberId: memberId,
                  fallbackUrl: p.avatarUrl,
                  nick: p.nick,
                  radius: 48,
                ),
                const SizedBox(height: 8),
                Text(p.nick, style: t.textTheme.headlineSmall),
                if (p.title.isNotEmpty) Text(p.title),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.thumbs_up_down_outlined),
                      label: const Text('Репутация'),
                      onPressed:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => ReputationPage(
                                    memberId: memberId,
                                    nick: p.nick,
                                  ),
                            ),
                          ),
                    ),
                    if (topicsUrl != null)
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.topic_outlined),
                        label: const Text('Темы'),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => WebSearchResultsPage(
                                      url: topicsUrl,
                                      title: 'Темы: ${p.nick}',
                                      client: client,
                                      web: web,
                                      fallbackQuery: p.nick,
                                    ),
                              ),
                            ),
                      ),
                    if (postsUrl != null)
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.chat_bubble_outline),
                        label: const Text('Посты'),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => WebSearchResultsPage(
                                      url: postsUrl,
                                      title: 'Посты: ${p.nick}',
                                      client: client,
                                      web: web,
                                      fallbackQuery: p.nick,
                                    ),
                              ),
                            ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  identity ? 'Профиль' : 'Информация',
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                row(
                  'Статус',
                  [p.title, p.group].where((e) => e.isNotEmpty).join(' · '),
                ),
                row(
                  'Репутация',
                  n(p.reputation),
                  onTap:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder:
                              (_) => ReputationPage(
                                memberId: memberId,
                                nick: p.nick,
                              ),
                        ),
                      ),
                ),
                row(
                  'Постов на форуме',
                  n(p.forumPosts),
                  onTap:
                      postsUrl == null
                          ? null
                          : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: postsUrl,
                                    title: 'Посты: ${p.nick}',
                                    client: client,
                                    web: web,
                                    fallbackQuery: p.nick,
                                  ),
                            ),
                          ),
                ),
                row(
                  'Тем',
                  n(p.topics),
                  onTap:
                      topicsUrl == null
                          ? null
                          : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: topicsUrl,
                                    title: 'Темы: ${p.nick}',
                                    client: client,
                                    web: web,
                                    fallbackQuery: p.nick,
                                  ),
                            ),
                          ),
                ),
                row('Карма на сайте', n(p.karma)),
                row(
                  'Постов на сайте',
                  n(p.sitePosts),
                  onTap:
                      (p.sitePosts ?? 0) > 0
                          ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: userSitePostsUrl(memberId),
                                    title: 'Статьи: ${p.nick}',
                                    client: client,
                                    web: web,
                                  ),
                            ),
                          )
                          : null,
                ),
                row(
                  'Комментариев',
                  n(p.siteComments),
                  onTap:
                      (p.siteComments ?? 0) > 0
                          ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: userSiteCommentsUrl(memberId),
                                    title: 'Комментарии: ${p.nick}',
                                    client: client,
                                    web: web,
                                  ),
                            ),
                          )
                          : null,
                ),
                row('Регистрация', p.registered),
                row('Последнее посещение', p.lastVisit),
                row('Предупреждения', p.warnings),
                row('Пол', p.gender),
                row('Город', p.city),
              ],
            ),
          ),
        ),
        if (p.devices.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Устройства', style: t.textTheme.titleSmall),
                  for (final d in p.devices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.smartphone_outlined),
                      title: Text(d.name),
                      subtitle: d.note.isEmpty ? null : Text(d.note),
                      onTap: () => openLink(context, d.url),
                    ),
                ],
              ),
            ),
          ),
        if (p.about.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('О себе', style: t.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(p.about),
                ],
              ),
            ),
          ),
        if (p.awards.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Достижения', style: t.textTheme.titleSmall),
                  for (final a in p.awards)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.emoji_events_outlined),
                      title: Text(
                        a.count > 1 ? '${a.title} (${a.count})' : a.title,
                      ),
                      onTap:
                          a.url.isEmpty ? null : () => openLink(context, a.url),
                      subtitle: Text(
                        [
                          a.description,
                          a.date,
                        ].where((e) => e.isNotEmpty).join(' · '),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (p.contacts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final c in p.contacts)
                  ActionChip(
                    label: Text(c.label),
                    onPressed: () => openLink(context, c.url),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Профиль другого участника по id.
class ProfileViewPage extends StatelessWidget {
  const ProfileViewPage({super.key, required this.memberId});
  final int memberId;

  @override
  Widget build(BuildContext context) {
    final url = userProfileUrl(memberId);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'link') copyText(context, url, 'Ссылка скопирована');
              if (v == 'web') openExternal(context, url);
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
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [WebProfileView(memberId: memberId, identity: true)],
      ),
    );
  }
}
