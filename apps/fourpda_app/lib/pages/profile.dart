import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../common.dart';

/// Свой профиль: данные аккаунта (`ms`) и подробная информация с сайта.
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
                'Войдите в аккаунт, чтобы открыть свой профиль и сообщения QMS.',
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
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ProfileAvatar(
                memberId: me.memberId,
                fallbackUrl: me.avatarUrl,
                nick: me.nick,
                radius: 44,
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
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Профиль на сайте'),
                  onPressed:
                      () => openExternal(context, userProfileUrl(me.memberId)),
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Копировать ID'),
                  onPressed:
                      () =>
                          copyText(context, '${me.memberId}', 'ID скопирован'),
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.thumbs_up_down_outlined),
                  label: const Text('Репутация'),
                  onPressed:
                      () => openExternal(
                        context,
                        reputationHistoryUrl(me.memberId),
                      ),
                ),
                if (userTopicsSearchUrl(me.nick) != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.topic_outlined),
                    label: const Text('Мои темы'),
                    onPressed:
                        () => openExternal(
                          context,
                          userTopicsSearchUrl(me.nick)!,
                        ),
                  ),
                if (userPostsSearchUrl(me.nick) != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Мои посты'),
                    onPressed:
                        () =>
                            openExternal(context, userPostsSearchUrl(me.nick)!),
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
  while (_active >= 3) {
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

Future<WebPage> loadWebPage(int memberId, {bool force = false}) {
  final c = _webCache[memberId];
  if (!force && c != null && DateTime.now().difference(c.at).inMinutes < 30) {
    return c.page;
  }
  final f = _gated(
    () => fetchWebPage(
      null,
      'https://4pda.to/forum/index.php?showuser=$memberId',
    ),
  );
  _webCache[memberId] = (at: DateTime.now(), page: f);
  // неудачные загрузки не держим в кэше; удаляем только свою запись, чтобы
  // поздняя ошибка старого запроса не стёрла результат force-перезагрузки
  void dropIfStale() {
    if (identical(_webCache[memberId]?.page, f)) _webCache.remove(memberId);
  }

  f.then((p) {
    if (p.status != 200) dropIfStale();
  }, onError: (_) => dropIfStale());
  return f;
}

/// Аватар: сначала адрес из профиля сайта (он полный), затем запасной URL.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.memberId,
    this.fallbackUrl = '',
    this.nick = '',
    this.radius = 24,
  });
  final int memberId;
  final String fallbackUrl, nick;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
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
        child: NetImage(url, width: radius * 2, height: radius * 2),
      ),
    );
    return FutureBuilder<WebPage>(
      future: memberId > 0 ? loadWebPage(memberId) : null,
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

/// Профиль любого участника (страница сайта, гость): статус, репутация,
/// темы, регистрация, устройства, достижения. [identity] добавляет сверху
/// аватар и ник.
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
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: AsyncView<WebPage>(
        load: () => loadWebPage(memberId),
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
    Widget row(String k, String? v) =>
        (v == null || v.isEmpty)
            ? const SizedBox.shrink()
            : Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 150,
                    child: Text(k, style: t.textTheme.bodySmall),
                  ),
                  Expanded(child: Text(v)),
                ],
              ),
            );
    String? n(int? v) => v?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (identity)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              children: [
                ProfileAvatar(memberId: memberId, nick: p.nick, radius: 48),
                const SizedBox(height: 8),
                Text(p.nick, style: t.textTheme.headlineSmall),
                if (p.title.isNotEmpty) Text(p.title),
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
                row('Репутация', n(p.reputation)),
                row('Постов на форуме', n(p.forumPosts)),
                row('Тем', n(p.topics)),
                row('Карма на сайте', n(p.karma)),
                row('Постов на сайте', n(p.sitePosts)),
                row('Комментариев', n(p.siteComments)),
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
                      title: Text(d.name),
                      subtitle: d.note.isEmpty ? null : Text(d.note),
                      onTap: () => openExternal(context, d.url),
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
          Wrap(
            spacing: 8,
            children: [
              for (final c in p.contacts)
                ActionChip(
                  label: Text(c.label),
                  onPressed: () => openExternal(context, c.url),
                ),
            ],
          ),
      ],
    );
  }
}

/// Профиль другого участника по id (страница сайта, без входа).
class ProfileViewPage extends StatelessWidget {
  const ProfileViewPage({super.key, required this.memberId});
  final int memberId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
        actions: [
          IconButton(
            tooltip: 'Открыть на сайте',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => openExternal(context, userProfileUrl(memberId)),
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
