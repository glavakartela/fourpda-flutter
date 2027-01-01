import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../l10n.dart';
import '../theme_engine.dart';
import '../translator.dart';
import 'web_views.dart';

/// Свой профиль: данные аккаунта (`ms`), подробная информация с сайта и
/// редактирование профиля (`act=UserCP`).
/// Все вкладки (репутация, темы, посты, устройства) открываются внутри приложения.
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.client,
    required this.authenticated,
    this.web,
    this.onLogout,
  });
  final FourpdaClient client;
  final bool authenticated;

  /// Данные для чтения и редактирования профиля на сайте.
  final WebSession? web;
  final VoidCallback? onLogout;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  int _reloadTick = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.authenticated) {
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
                tr('guest_profile_title'),
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                tr('guest_profile_sub'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (widget.onLogout != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.onLogout,
                  icon: const Icon(Icons.login),
                  label: Text(tr('login_account')),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final web = widget.web ?? ClientScope.webOf(context);
    return AsyncView<ProfileSummary>(
      key: ValueKey(_reloadTick),
      load: widget.client.profileSummary,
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
                if (web != null)
                  FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(tr('edit_profile')),
                    onPressed: () async {
                      final changed = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder:
                              (_) => EditProfilePage(
                                web: web,
                                memberId: me.memberId,
                              ),
                        ),
                      );
                      if (changed == true && mounted) {
                        invalidateProfileCache(me.memberId);
                        setState(() => _reloadTick++);
                      }
                    },
                  ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.thumbs_up_down_outlined),
                  label: Text(tr('reputation')),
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
                    label: Text(tr('my_topics')),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => WebSearchResultsPage(
                                  url: topicsUrl,
                                  title: '${tr('topics')}: ${me.nick}',
                                  client: widget.client,
                                  web: web,
                                  fallbackQuery: me.nick,
                                ),
                          ),
                        ),
                  ),
                if (postsUrl != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: Text(tr('my_posts')),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => WebSearchResultsPage(
                                  url: postsUrl,
                                  title: '${tr('posts')}: ${me.nick}',
                                  client: widget.client,
                                  web: web,
                                  fallbackQuery: me.nick,
                                ),
                          ),
                        ),
                  ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.copy),
                  label: Text(tr('copy_id')),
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
            WebProfileView(
              key: ValueKey('wp_${me.memberId}_$_reloadTick'),
              memberId: me.memberId,
            ),
            if (widget.onLogout != null) ...[
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.logout),
                title: Text(tr('logout_account')),
                onTap: widget.onLogout,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Очистить кэш страницы профиля (после редактирования).
void invalidateProfileCache(int memberId) {
  _webCache.remove(memberId);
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

Future<WebPage> loadWebPage(
  int memberId, {
  WebSession? web,
  bool force = false,
}) {
  final c = _webCache[memberId];
  if (!force && c != null && DateTime.now().difference(c.at).inMinutes < 30) {
    return c.page;
  }
  final f = _gated(() async {
    final url = 'https://4pda.to/forum/index.php?showuser=$memberId';
    var page = await fetchWebPage(web, url);
    // Если с куками профиль не отдался (или вернулся скин без user-box),
    // пробуем гостевой запрос, чтобы аватар и профиль всё равно загрузились.
    if (web != null &&
        (page.status != 200 || WebProfile.parse(page.html) == null)) {
      try {
        final guest = await fetchWebPage(null, url);
        if (guest.status == 200 && WebProfile.parse(guest.html) != null) {
          page = guest;
        }
      } catch (_) {}
    }
    return page;
  });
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
    final ext = FourpdaThemeExt.of(context);
    final web = ClientScope.webOf(context);
    final size = radius * 2;
    final avRadius = ext.resolvedAvatarRadius.clamp(0.0, radius);
    final avBorderW = ext.resolvedAvatarBorderWidth;
    final br = BorderRadius.circular(avRadius);

    Widget wrapShape(Widget inner) {
      Widget clipped = ClipRRect(borderRadius: br, child: inner);
      if (avBorderW > 0.05) {
        clipped = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: br,
            border: Border.all(
              color:
                  ext.borderColor.a > 0
                      ? ext.borderColor
                      : t.colorScheme.primary,
              width: avBorderW,
            ),
          ),
          child: clipped,
        );
      }
      return SizedBox(width: size, height: size, child: clipped);
    }

    Widget letter() => wrapShape(
      Container(
        color: t.colorScheme.primaryContainer,
        alignment: Alignment.center,
        child: Text(
          nick.isEmpty ? '?' : String.fromCharCode(nick.runes.first),
          style: (radius > 30
                  ? t.textTheme.headlineMedium
                  : t.textTheme.titleSmall)
              ?.copyWith(color: t.colorScheme.onPrimaryContainer),
        ),
      ),
    );
    Widget photo(String url) => wrapShape(
      NetImage(url, width: size, height: size, errorWidget: letter()),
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

  Widget _note(BuildContext context, String text) => ThemedCard(
    padding: const EdgeInsets.all(12),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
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
    Widget row(
      String k,
      String? v, {
      VoidCallback? onTap,
      bool translateValue = false,
    }) =>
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
                      child:
                          translateValue
                              ? AutoTranslatedText(
                                v,
                                style:
                                    onTap == null
                                        ? null
                                        : TextStyle(
                                          color: t.colorScheme.primary,
                                          decoration: TextDecoration.underline,
                                        ),
                              )
                              : Text(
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
    final canVoteRep =
        identity && web != null && memberId > 0 && web.memberId != memberId;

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
                if (p.title.isNotEmpty) AutoTranslatedText(p.title),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.thumbs_up_down_outlined),
                      label: Text(tr('reputation')),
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
                    if (canVoteRep) ...[
                      FilledButton.tonalIcon(
                        icon: const Icon(
                          Icons.thumb_up_outlined,
                          size: 18,
                          color: Colors.green,
                        ),
                        label: const Text('+1'),
                        onPressed:
                            () => showReputationVoteDialog(
                              context,
                              memberId: memberId,
                              nick: p.nick,
                              positive: true,
                            ),
                      ),
                      FilledButton.tonalIcon(
                        icon: Icon(
                          Icons.thumb_down_outlined,
                          size: 18,
                          color: t.colorScheme.error,
                        ),
                        label: const Text('-1'),
                        onPressed:
                            () => showReputationVoteDialog(
                              context,
                              memberId: memberId,
                              nick: p.nick,
                              positive: false,
                            ),
                      ),
                    ],
                    if (topicsUrl != null)
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.topic_outlined),
                        label: Text(tr('topics')),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => WebSearchResultsPage(
                                      url: topicsUrl,
                                      title: '${tr('topics')}: ${p.nick}',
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
                        label: Text(tr('posts')),
                        onPressed:
                            () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => WebSearchResultsPage(
                                      url: postsUrl,
                                      title: '${tr('posts')}: ${p.nick}',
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
        ThemedCard(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  identity ? tr('tab_profile') : tr('information'),
                  style: t.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                row(
                  tr('prof_status'),
                  [p.title, p.group].where((e) => e.isNotEmpty).join(' · '),
                  translateValue: true,
                ),
                row(
                  tr('reputation'),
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
                  tr('prof_forum_posts'),
                  n(p.forumPosts),
                  onTap:
                      postsUrl == null
                          ? null
                          : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: postsUrl,
                                    title: '${tr('posts')}: ${p.nick}',
                                    client: client,
                                    web: web,
                                    fallbackQuery: p.nick,
                                  ),
                            ),
                          ),
                ),
                row(
                  tr('topics'),
                  n(p.topics),
                  onTap:
                      topicsUrl == null
                          ? null
                          : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: topicsUrl,
                                    title: '${tr('topics')}: ${p.nick}',
                                    client: client,
                                    web: web,
                                    fallbackQuery: p.nick,
                                  ),
                            ),
                          ),
                ),
                row(tr('prof_karma'), n(p.karma)),
                row(
                  tr('prof_site_posts'),
                  n(p.sitePosts),
                  onTap:
                      (p.sitePosts ?? 0) > 0
                          ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: userSitePostsUrl(memberId),
                                    title:
                                        '${tr('prof_site_posts')}: ${p.nick}',
                                    client: client,
                                    web: web,
                                  ),
                            ),
                          )
                          : null,
                ),
                row(
                  tr('prof_site_comments'),
                  n(p.siteComments),
                  onTap:
                      (p.siteComments ?? 0) > 0
                          ? () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => WebSearchResultsPage(
                                    url: userSiteCommentsUrl(memberId),
                                    title: '${tr('comments')}: ${p.nick}',
                                    client: client,
                                    web: web,
                                  ),
                            ),
                          )
                          : null,
                ),
                row(tr('prof_registered'), p.registered),
                row(tr('prof_last_visit'), p.lastVisit, translateValue: true),
                row(tr('prof_warnings'), p.warnings),
                row(tr('prof_gender'), p.gender, translateValue: true),
                row(tr('prof_city'), p.city, translateValue: true),
              ],
            ),
          ),
        ),
        if (p.devices.isNotEmpty)
          ThemedCard(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('devices'), style: t.textTheme.titleSmall),
                  for (final d in p.devices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.smartphone_outlined),
                      title: Text(d.name),
                      subtitle:
                          d.note.isEmpty ? null : AutoTranslatedText(d.note),
                      onTap: () => openLink(context, d.url),
                    ),
                ],
              ),
            ),
          ),
        if (p.about.isNotEmpty || p.aboutNodes.isNotEmpty)
          ThemedCard(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('about_me'), style: t.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  SelectionArea(
                    child:
                        p.aboutNodes.isNotEmpty
                            ? TranslatableBbcodeView(nodes: p.aboutNodes)
                            : TranslatableBbcodeView(source: p.about),
                  ),
                ],
              ),
            ),
          ),
        if (p.awards.isNotEmpty)
          ThemedCard(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('awards'), style: t.textTheme.titleSmall),
                  for (final a in p.awards)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.emoji_events_outlined),
                      title: AutoTranslatedText(
                        a.count > 1 ? '${a.title} (${a.count})' : a.title,
                      ),
                      onTap:
                          a.url.isEmpty ? null : () => openLink(context, a.url),
                      subtitle: AutoTranslatedText(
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
      appBar: ThemedAppBar(
        title: Text(tr('tab_profile')),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'link') copyText(context, url, tr('link_copied'));
              if (v == 'web') openExternal(context, url);
            },
            itemBuilder:
                (_) => [
                  PopupMenuItem(value: 'link', child: Text(tr('copy_link'))),
                  PopupMenuItem(value: 'web', child: Text(tr('open_browser'))),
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

/// Единый экран редактирования профиля: личные данные (город, дата рождения,
/// пол, контакты, «О себе»), отдельная подпись (если она отличается от
/// личных данных) и смена пароля — всё на одной странице без дублирования.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key, required this.web, required this.memberId});
  final WebSession web;
  final int memberId;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late Future<UserProfileForms> _future = fetchUserProfileForms(widget.web);
  bool _savedAnything = false;

  Future<void> _reload() async {
    final next = fetchUserProfileForms(widget.web);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_savedAnything);
      },
      child: Scaffold(
        appBar: ThemedAppBar(
          title: Text(tr('edit_profile_title')),
          actions: [
            IconButton(
              tooltip: tr('refresh'),
              icon: const Icon(Icons.refresh),
              onPressed: _reload,
            ),
            IconButton(
              tooltip: tr('open_browser'),
              icon: const Icon(Icons.open_in_browser),
              onPressed:
                  () => openExternal(
                    context,
                    'https://4pda.to/forum/index.php?act=UserCP&CODE=01',
                  ),
            ),
          ],
        ),
        body: FutureBuilder<UserProfileForms>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return ErrorView(error: snap.error!, onRetry: _reload);
            }
            final bundle = snap.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (bundle.personalInfo != null)
                  _UserCpSectionCard(
                    web: widget.web,
                    form: bundle.personalInfo!,
                    title: tr('profile_tab_info'),
                    icon: Icons.person_outline,
                    saveLabel: tr('save'),
                    savedToast: tr('profile_saved'),
                    onSaved: () => _savedAnything = true,
                  ),
                if (bundle.signature != null) ...[
                  const SizedBox(height: 12),
                  _UserCpSectionCard(
                    web: widget.web,
                    form: bundle.signature!,
                    title: tr('profile_tab_sig'),
                    icon: Icons.draw_outlined,
                    saveLabel: tr('save'),
                    savedToast: tr('profile_saved'),
                    onSaved: () => _savedAnything = true,
                  ),
                ],
                for (final extra in bundle.extraForms) ...[
                  const SizedBox(height: 12),
                  _UserCpSectionCard(
                    web: widget.web,
                    form: extra,
                    title:
                        extra.title.isNotEmpty
                            ? extra.title
                            : tr('profile_tab_info'),
                    icon: Icons.tune,
                    saveLabel: tr('save'),
                    savedToast: tr('profile_saved'),
                    onSaved: () => _savedAnything = true,
                  ),
                ],
                if (bundle.password != null) ...[
                  const SizedBox(height: 12),
                  _UserCpSectionCard(
                    web: widget.web,
                    form: bundle.password!,
                    title: tr('profile_section_pass'),
                    icon: Icons.lock_outline,
                    saveLabel: tr('profile_change_pass_btn'),
                    savedToast: tr('profile_pass_saved'),
                    collapsible: true,
                    onSaved: () => _savedAnything = true,
                  ),
                ],
                const SizedBox(height: 12),
                ThemedCard(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: Text(tr('profile_web_settings')),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap:
                        () => openExternal(
                          context,
                          'https://4pda.to/forum/index.php?act=UserCP&CODE=24',
                        ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _UserCpSectionCard extends StatefulWidget {
  const _UserCpSectionCard({
    required this.web,
    required this.form,
    required this.title,
    required this.icon,
    required this.saveLabel,
    required this.savedToast,
    required this.onSaved,
    this.collapsible = false,
  });

  final WebSession web;
  final ProfileEditForm form;
  final String title, saveLabel, savedToast;
  final IconData icon;
  final VoidCallback onSaved;
  final bool collapsible;

  @override
  State<_UserCpSectionCard> createState() => _UserCpSectionCardState();
}

class _UserCpSectionCardState extends State<_UserCpSectionCard> {
  final Map<String, TextEditingController> _textCtrls = {};
  final Map<String, String> _selectValues = {};
  final Map<String, bool> _checkValues = {};
  final Set<String> _previewFields = {};
  final Set<String> _visiblePasswords = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initFields();
  }

  void _initFields() {
    for (final field in widget.form.fields) {
      switch (field.kind) {
        case ProfileFieldKind.select:
          _selectValues[field.name] = field.value;
        case ProfileFieldKind.checkbox:
          _checkValues[field.name] = field.checked;
        case ProfileFieldKind.text:
        case ProfileFieldKind.password:
        case ProfileFieldKind.multiline:
          _textCtrls[field.name] = TextEditingController(text: field.value);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final values = <String, String>{};
      for (final field in widget.form.fields) {
        switch (field.kind) {
          case ProfileFieldKind.select:
            values[field.name] = _selectValues[field.name] ?? field.value;
          case ProfileFieldKind.checkbox:
            if (_checkValues[field.name] == true) {
              values[field.name] = field.checkedValue;
            }
          case ProfileFieldKind.text:
          case ProfileFieldKind.password:
          case ProfileFieldKind.multiline:
            values[field.name] = _textCtrls[field.name]?.text ?? field.value;
        }
      }
      await submitUserCpForm(widget.web, widget.form, values);
      if (!mounted) return;
      // Очищаем поля пароля после успешной смены.
      for (final field in widget.form.fields) {
        if (field.kind == ProfileFieldKind.password) {
          _textCtrls[field.name]?.clear();
        }
      }
      widget.onSaved();
      snack(context, widget.savedToast);
    } catch (e) {
      if (mounted) snack(context, formatUserError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildFields(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final field in widget.form.fields) ...[
          if (field.kind == ProfileFieldKind.select)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DropdownButtonFormField<String>(
                key: ValueKey('${field.name}_${_selectValues[field.name]}'),
                initialValue:
                    field.options.any(
                          (o) => o.value == _selectValues[field.name],
                        )
                        ? _selectValues[field.name]
                        : field.options.first.value,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: field.label,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final opt in field.options)
                    DropdownMenuItem(
                      value: opt.value,
                      child: Text(opt.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged:
                    _saving
                        ? null
                        : (v) {
                          if (v != null) {
                            setState(() => _selectValues[field.name] = v);
                          }
                        },
              ),
            )
          else if (field.kind == ProfileFieldKind.checkbox)
            ThemedSwitchTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(field.label),
              value: _checkValues[field.name] ?? field.checked,
              onChanged:
                  _saving
                      ? null
                      : (v) => setState(() => _checkValues[field.name] = v),
            )
          else if (field.kind == ProfileFieldKind.password)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _textCtrls[field.name],
                enabled: !_saving,
                obscureText: !_visiblePasswords.contains(field.name),
                decoration: InputDecoration(
                  labelText: field.label,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _visiblePasswords.contains(field.name)
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed:
                        () => setState(() {
                          if (!_visiblePasswords.remove(field.name)) {
                            _visiblePasswords.add(field.name);
                          }
                        }),
                  ),
                ),
              ),
            )
          else if (field.kind == ProfileFieldKind.multiline)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(field.label, style: t.textTheme.titleSmall),
                      ),
                      TextButton.icon(
                        onPressed:
                            () => setState(() {
                              if (!_previewFields.remove(field.name)) {
                                _previewFields.add(field.name);
                              }
                            }),
                        icon: Icon(
                          _previewFields.contains(field.name)
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 16,
                        ),
                        label: Text(tr('preview_title')),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _textCtrls[field.name],
                    enabled: !_saving,
                    minLines: 4,
                    maxLines: 10,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_previewFields.contains(field.name))
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _textCtrls[field.name]!,
                      builder: (context, val, _) {
                        return Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerLow,
                            border: Border.all(color: cs.outlineVariant),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: BbcodeView(val.text),
                        );
                      },
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _textCtrls[field.name],
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: field.label,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
        ],
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon:
              _saving
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : const Icon(Icons.save_outlined),
          label: Text(widget.saveLabel),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (widget.collapsible) {
      return ThemedCard(
        containsControls: true,
        margin: EdgeInsets.zero,
        child: ExpansionTile(
          leading: Icon(widget.icon),
          title: Text(widget.title, style: t.textTheme.titleMedium),
          childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [_buildFields(context)],
        ),
      );
    }
    return ThemedCard(
      containsControls: true,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(widget.icon, color: t.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.title, style: t.textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildFields(context),
        ],
      ),
    );
  }
}
