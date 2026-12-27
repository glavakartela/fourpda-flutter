import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'bbcode_view.dart';
import 'common.dart';
import 'local_store.dart';
import 'notifications.dart';
import 'pages/favorites.dart';
import 'pages/forum.dart';
import 'pages/news.dart';
import 'pages/profile.dart';
import 'pages/search.dart';
import 'pages/topic.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initLocalStore();
  LocalFavorites.instance.load();
  runApp(const FourpdaApp());
}

class FourpdaApp extends StatefulWidget {
  const FourpdaApp({super.key});

  @override
  State<FourpdaApp> createState() => _FourpdaAppState();
}

class _FourpdaAppState extends State<FourpdaApp> {
  final ValueNotifier<AppLayout> layout = ValueNotifier(const AppLayout());
  Session? session;
  Endpoint? _preferredEndpoint;
  bool _restoring = true;
  bool _layoutLoaded = false;
  bool _reconnecting = false;
  String? _restoreError;
  Timer? _healthTimer;

  @override
  void initState() {
    super.initState();
    layout.addListener(_persistLayout);
    _restore();
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    NotificationCenter.instance.detach();
    layout.removeListener(_persistLayout);
    layout.dispose();
    super.dispose();
  }

  void _persistLayout() {
    if (_layoutLoaded) LayoutStore.save(layout.value);
  }

  void _startHealthMonitor() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _ensureConnected(),
    );
  }

  /// Прозрачное переподключение при обрыве TCP/TLS-сокета (например, после
  /// сна устройства или смены сети).
  Future<void> _ensureConnected() async {
    final cur = session;
    if (cur == null || cur.client.isOpen || _reconnecting) return;
    _reconnecting = true;
    try {
      final fresh = await connectSession(
        memberId: cur.memberId ?? 0,
        sessionHash: cur.authenticated ? cur.loginKey : null,
        preferred: _preferredEndpoint,
      );
      if (!mounted) {
        await fresh.client.close();
        return;
      }
      EndpointStore.save(fresh.endpoint);
      _preferredEndpoint = fresh.endpoint;
      NotificationCenter.instance.attach(fresh);
      setState(() => session = fresh);
    } catch (_) {
      // повторим на следующем тике
    } finally {
      _reconnecting = false;
    }
  }

  /// Загрузка настроек и автовход по сохранённому ключу (если включён).
  Future<void> _restore() async {
    final savedLayout = await LayoutStore.load();
    if (savedLayout != null && mounted) {
      layout.value = savedLayout;
    }
    _layoutLoaded = true;

    _preferredEndpoint = await EndpointStore.load();
    final saved = await SessionStore.load();
    if (saved == null) {
      if (mounted) setState(() => _restoring = false);
      return;
    }
    try {
      final s = await connectSession(
        memberId: saved.memberId,
        sessionHash: saved.loginKey,
        preferred: _preferredEndpoint,
      );
      if (!mounted) {
        await s.client.close();
        return;
      }
      EndpointStore.save(s.endpoint);
      NotificationCenter.instance.attach(s);
      _startHealthMonitor();
      setState(() {
        session = s;
        _preferredEndpoint = s.endpoint;
        _restoring = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _restoring = false;
          _restoreError = 'Не удалось войти по сохранённому ключу: $e';
        });
      }
    }
  }

  void _onConnected(Session s, bool remember) {
    EndpointStore.save(s.endpoint);
    _preferredEndpoint = s.endpoint;
    if (remember && s.memberId != null && s.loginKey != null) {
      SessionStore.save(s.memberId!, s.loginKey!);
    }
    NotificationCenter.instance.attach(s);
    _startHealthMonitor();
    setState(() {
      session = s;
      _restoreError = null;
    });
  }

  ThemeMode _mode(ThemeChoice c) => switch (c) {
    ThemeChoice.system => ThemeMode.system,
    ThemeChoice.light => ThemeMode.light,
    ThemeChoice.dark => ThemeMode.dark,
  };

  void _logout() {
    _healthTimer?.cancel();
    NotificationCenter.instance.detach();
    final wasAuth = session?.authenticated ?? false;
    session?.client.close();
    if (wasAuth) SessionStore.clear();
    setState(() => session = null);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLayout>(
      valueListenable: layout,
      builder: (context, l, _) {
        final seed = Color(l.seedColorArgb);
        return MaterialApp(
          title: '4PDA',
          debugShowCheckedModeBanner: false,
          themeMode: _mode(l.theme),
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: seed),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: seed,
              brightness: Brightness.dark,
            ),
          ),
          builder:
              (context, child) => ClientScope(
                client: session?.client,
                web: session?.web,
                child: MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(l.scale)),
                  child: child!,
                ),
              ),
          home:
              _restoring
                  ? const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  )
                  : session == null
                  ? ConnectScreen(
                    onConnected: _onConnected,
                    notice: _restoreError,
                    preferredEndpoint: _preferredEndpoint,
                  )
                  : HomeShell(
                    session: session!,
                    layout: layout,
                    onLogout: _logout,
                  ),
        );
      },
    );
  }
}

enum _LoginMode { password, hash }

/// Вход: по логину и паролю (с капчей), по хэшу сессии (`ma`) или в гостевом
/// режиме. Пароль нигде не хранится; при включённом «Запомнить вход» на диск
/// записывается только ключ входа (`SessionStore`).
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.onConnected,
    this.notice,
    this.preferredEndpoint,
  });
  final void Function(Session, bool remember) onConnected;
  final String? notice;
  final Endpoint? preferredEndpoint;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  _LoginMode _mode = _LoginMode.password;
  final _login = TextEditingController();
  final _pass = TextEditingController();
  final _id = TextEditingController();
  final _hash = TextEditingController();
  bool _hidden = false;
  bool _allowPlain = false;
  bool _remember = false;
  bool _obscurePass = true;
  bool _busy = false;
  String? _error;

  void _fail(String m) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = m;
    });
  }

  Future<void> _connectGuest() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await connectSession(preferred: widget.preferredEndpoint);
      if (!mounted) {
        await s.client.close();
        return;
      }
      widget.onConnected(s, false);
    } on ConnectException catch (e) {
      _fail(e.toString());
    } catch (e) {
      _fail('$e');
    }
  }

  Future<void> _connectByHash() async {
    final id = int.tryParse(_id.text.trim());
    final hash = _hash.text.trim();
    if (id == null || hash.length != 32) {
      _fail('Нужен member id (число) и хэш из 32 символов');
      return;
    }
    final s = await connectSession(
      memberId: id,
      sessionHash: hash,
      preferred: widget.preferredEndpoint,
    );
    if (!mounted) {
      await s.client.close();
      return;
    }
    widget.onConnected(s, _remember);
  }

  Future<void> _connectByPassword() async {
    final login = _login.text.trim();
    if (login.isEmpty || _pass.text.isEmpty) {
      _fail('Введите логин и пароль');
      return;
    }
    final s = await connectSession(preferred: widget.preferredEndpoint);
    var captcha = 0;
    while (true) {
      final outcome = await loginWithPassword(
        s,
        login: login,
        password: _pass.text,
        hidden: _hidden,
        captcha: captcha,
        allowPlaintext: _allowPlain,
      );
      if (!mounted) {
        s.client.close();
        return;
      }
      switch (outcome) {
        case LoginSuccess():
          widget.onConnected(s, _remember);
          return;
        case LoginRejected(:final status):
          await s.client.close();
          _fail('Неверный логин или пароль (статус $status)');
          return;
        case LoginCaptchaRequired(:final challenge):
          final code = await _askCaptcha(challenge);
          if (code == null) {
            await s.client.close();
            _fail('Вход отменён');
            return;
          }
          captcha = code;
      }
    }
  }

  Future<int?> _askCaptcha(String challenge) {
    final c = TextEditingController();
    return showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Введите число с картинки'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (challenge.startsWith('http'))
                  Image.network(
                    challenge,
                    height: 90,
                    errorBuilder: (_, _, _) => Text('Капча: $challenge'),
                  )
                else
                  Text('Капча: $challenge'),
                TextField(
                  controller: c,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  onSubmitted:
                      (v) => Navigator.of(ctx).pop(int.tryParse(v.trim())),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.of(ctx).pop(int.tryParse(c.text.trim())),
                child: const Text('Войти'),
              ),
            ],
          ),
    );
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_mode == _LoginMode.hash) {
        await _connectByHash();
      } else {
        await _connectByPassword();
      }
    } on InsecureTransportException catch (e) {
      _fail(
        'Доступен только незащищённый путь (${e.endpoint.label}). '
        'Включите переключатель ниже, если согласны отправить пароль без TLS, '
        'либо подключитесь из сети, где доступен app.4pda.ru:443.',
      );
    } on AuthException catch (e) {
      _fail('Вход отклонён, статус ${e.status}');
    } on ConnectException catch (e) {
      _fail(e.toString());
    } catch (e) {
      _fail('$e');
    }
  }

  @override
  void dispose() {
    _login.dispose();
    _pass.dispose();
    _id.dispose();
    _hash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final byPassword = _mode == _LoginMode.password;
    return Scaffold(
      appBar: AppBar(title: const Text('4PDA: вход')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              SegmentedButton<_LoginMode>(
                segments: const [
                  ButtonSegment(
                    value: _LoginMode.password,
                    label: Text('Логин и пароль'),
                  ),
                  ButtonSegment(value: _LoginMode.hash, label: Text('По хэшу')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 12),
              if (byPassword) ...[
                TextField(
                  controller: _login,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Логин'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: _obscurePass,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _busy ? null : (_) => _connect(),
                  decoration: InputDecoration(
                    labelText: 'Пароль',
                    suffixIcon: IconButton(
                      tooltip: _obscurePass ? 'Показать' : 'Скрыть',
                      icon: Icon(
                        _obscurePass
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed:
                          () => setState(() => _obscurePass = !_obscurePass),
                    ),
                  ),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Скрытый вход'),
                  value: _hidden,
                  onChanged: (v) => setState(() => _hidden = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Разрешить пароль без шифрования'),
                  subtitle: const Text(
                    'Нужно, только если защищённый путь недоступен',
                  ),
                  value: _allowPlain,
                  onChanged: (v) => setState(() => _allowPlain = v),
                ),
              ] else ...[
                TextField(
                  controller: _id,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Member ID'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _hash,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _busy ? null : (_) => _connect(),
                  decoration: const InputDecoration(
                    labelText: 'Хэш сессии (32 символа)',
                  ),
                ),
              ],
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _remember,
                onChanged:
                    _busy
                        ? null
                        : (v) => setState(() => _remember = v ?? false),
                title: const Text('Запомнить вход на этом устройстве'),
                subtitle: const Text(
                  'Сохраняется ключ входа, не пароль; «Выйти» его удаляет',
                ),
              ),
              if (widget.notice != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.notice!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: _busy ? null : _connect,
                child: Text(_busy ? 'Подключаюсь…' : 'Войти'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _connectGuest,
                icon: const Icon(Icons.explore_outlined),
                label: const Text('Продолжить без входа (гость)'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed:
                    () => openExternal(
                      context,
                      'https://4pda.to/forum/index.php?act=auth',
                    ),
                child: const Text('Регистрация на сайте (в браузере)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

({IconData icon, IconData selected, String label}) _meta(
  String id,
) => switch (id) {
  'home' => (icon: Icons.home_outlined, selected: Icons.home, label: 'Новости'),
  'forum' => (
    icon: Icons.forum_outlined,
    selected: Icons.forum,
    label: 'Форум',
  ),
  'favorites' => (
    icon: Icons.star_outline,
    selected: Icons.star,
    label: 'Избранное',
  ),
  'qms' => (icon: Icons.mail_outline, selected: Icons.mail, label: 'QMS'),
  'profile' => (
    icon: Icons.person_outline,
    selected: Icons.person,
    label: 'Профиль',
  ),
  _ => (icon: Icons.help_outline, selected: Icons.help, label: id),
};

/// Каркас с доком: позиция, порядок и цвета кнопок берутся из [AppLayout],
/// а счётчики непрочитанного и всплывающие уведомления — из [NotificationCenter].
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.session,
    required this.layout,
    required this.onLogout,
  });
  final Session session;
  final ValueNotifier<AppLayout> layout;
  final VoidCallback onLogout;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  StreamSubscription<AppNotification>? _notifSub;
  final Map<String, Widget> _cachedPages = {};

  @override
  void initState() {
    super.initState();
    _notifSub = NotificationCenter.instance.onNewNotification.listen((n) {
      if (!mounted) return;
      snack(
        context,
        '${n.title}: ${n.body}',
        action: SnackBarAction(
          label: 'Открыть',
          onPressed: () => _openNotification(context, n),
        ),
      );
    });
  }

  @override
  void didUpdateWidget(HomeShell old) {
    super.didUpdateWidget(old);
    if (!identical(old.session.client, widget.session.client)) {
      _cachedPages.clear();
    }
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    super.dispose();
  }

  void _openNotification(BuildContext ctx, AppNotification n) {
    final c = widget.session.client;
    final nav = Navigator.of(ctx);
    if (n.dialogId != null && n.dialogId! > 0) {
      nav.push(
        MaterialPageRoute<void>(
          builder:
              (_) => QmsThreadPage(
                client: c,
                dialogId: n.dialogId!,
                title: n.dialogTitle ?? 'QMS',
              ),
        ),
      );
      return;
    }
    if (n.url != null && n.url!.isNotEmpty) {
      openLink(ctx, n.url!);
      return;
    }
    if (n.topicId != null && n.topicId! > 0) {
      nav.push(
        MaterialPageRoute<void>(
          builder:
              (_) => TopicPage(
                client: c,
                id: n.topicId!,
                title: n.body,
                postId: n.postId,
              ),
        ),
      );
      return;
    }
    if (n.kind == AppNotificationKind.qms ||
        n.kind == AppNotificationKind.system) {
      final idx = widget.layout.value.visibleItems.indexWhere(
        (i) => i.id == 'qms',
      );
      if (idx >= 0) setState(() => _index = idx);
    }
  }

  Widget _page(String id) {
    return _cachedPages.putIfAbsent(id, () {
      final c = widget.session.client;
      final auth = widget.session.authenticated;
      return switch (id) {
        'home' => NewsPage(client: c),
        'forum' => ForumIndexPage(client: c),
        'favorites' => FavoritesPage(client: c, web: widget.session.web),
        'qms' => QmsPage(
          client: c,
          authenticated: auth,
          onLogin: widget.onLogout,
        ),
        'profile' => ProfilePage(
          client: c,
          authenticated: auth,
          web: widget.session.web,
          onLogout: widget.onLogout,
        ),
        _ => Center(child: Text('«${_meta(id).label}»: скоро')),
      };
    });
  }

  Widget _tabBody(List<DockItem> items, int index) {
    _page(items[index].id);
    return IndexedStack(
      index: index,
      children: [
        for (final it in items) _cachedPages[it.id] ?? const SizedBox.shrink(),
      ],
    );
  }

  int _badgeCount(String id) {
    final nc = NotificationCenter.instance;
    if (id == 'qms') return nc.unreadQms;
    if (id == 'favorites') return nc.unreadFavorites + nc.unreadMentions;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationCenter.instance,
      builder: (context, _) {
        final nc = NotificationCenter.instance;
        final bellCount = nc.unreadInbox + nc.unreadQms + nc.unreadMentions;
        return ValueListenableBuilder<AppLayout>(
          valueListenable: widget.layout,
          builder: (context, l, _) {
            final items = l.visibleItems;
            final index = items.isEmpty ? 0 : _index.clamp(0, items.length - 1);
            final title =
                items.isEmpty
                    ? '4PDA'
                    : (items[index].label ?? _meta(items[index].id).label);
            return Scaffold(
              appBar: AppBar(
                title: Text(title),
                actions: [
                  if (widget.session.authenticated)
                    IconButton(
                      tooltip: 'Уведомления',
                      icon: Badge(
                        isLabelVisible: bellCount > 0,
                        label: Text(bellCount > 99 ? '99+' : '$bellCount'),
                        child: const Icon(Icons.notifications_outlined),
                      ),
                      onPressed:
                          () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => NotificationsPage(
                                    onOpenNotification: _openNotification,
                                  ),
                            ),
                          ),
                    ),
                  IconButton(
                    tooltip: 'Поиск',
                    icon: const Icon(Icons.search),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) =>
                                    SearchPage(client: widget.session.client),
                          ),
                        ),
                  ),
                  IconButton(
                    tooltip: 'Настройки',
                    icon: const Icon(Icons.tune),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SettingsPage(layout: widget.layout),
                          ),
                        ),
                  ),
                  IconButton(
                    tooltip: widget.session.authenticated ? 'Выйти' : 'Войти',
                    icon: Icon(
                      widget.session.authenticated ? Icons.logout : Icons.login,
                    ),
                    onPressed: widget.onLogout,
                  ),
                ],
              ),
              body: LayoutBuilder(
                builder: (context, c) {
                  if (items.length < 2) {
                    return items.isEmpty
                        ? const Center(
                          child: Text('Включите кнопки в настройках'),
                        )
                        : _page(items.first.id);
                  }
                  final p = resolveDockPlacement(
                    l,
                    width: c.maxWidth,
                    height: c.maxHeight,
                  );
                  Widget icon(DockItem it, bool selected) {
                    final m = _meta(it.id);
                    final count = _badgeCount(it.id);
                    final ic = Icon(
                      selected ? m.selected : m.icon,
                      color: it.colorArgb == null ? null : Color(it.colorArgb!),
                    );
                    return count > 0
                        ? Badge(
                          label: Text(count > 99 ? '99+' : '$count'),
                          child: ic,
                        )
                        : ic;
                  }

                  String label(DockItem it) => it.label ?? _meta(it.id).label;
                  void select(int i) => setState(() => _index = i);
                  final body = Expanded(child: _tabBody(items, index));

                  if (p.vertical) {
                    final rail = NavigationRail(
                      selectedIndex: index,
                      onDestinationSelected: select,
                      labelType:
                          p.showLabels
                              ? NavigationRailLabelType.all
                              : NavigationRailLabelType.none,
                      destinations: [
                        for (final it in items)
                          NavigationRailDestination(
                            icon: icon(it, false),
                            selectedIcon: icon(it, true),
                            label: Text(label(it)),
                          ),
                      ],
                    );
                    const divider = VerticalDivider(width: 1);
                    return Row(
                      children:
                          p.edge == DockPosition.start
                              ? [rail, divider, body]
                              : [body, divider, rail],
                    );
                  }
                  final bar = NavigationBar(
                    selectedIndex: index,
                    onDestinationSelected: select,
                    labelBehavior:
                        p.showLabels
                            ? NavigationDestinationLabelBehavior.alwaysShow
                            : NavigationDestinationLabelBehavior
                                .onlyShowSelected,
                    destinations: [
                      for (final it in items)
                        NavigationDestination(
                          icon: icon(it, false),
                          selectedIcon: icon(it, true),
                          label: label(it),
                        ),
                    ],
                  );
                  return Column(
                    children:
                        p.edge == DockPosition.top ? [bar, body] : [body, bar],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------- QMS

class QmsPage extends StatefulWidget {
  const QmsPage({
    super.key,
    required this.client,
    required this.authenticated,
    this.onLogin,
  });
  final FourpdaClient client;
  final bool authenticated;
  final VoidCallback? onLogin;

  @override
  State<QmsPage> createState() => _QmsPageState();
}

class _QmsPageState extends State<QmsPage> {
  Future<List<QmsContact>>? _future;

  @override
  void initState() {
    super.initState();
    if (widget.authenticated) _future = widget.client.qmsContacts();
  }

  Future<void> _reload() async {
    final next = widget.client.qmsContacts();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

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
                Icons.mail_outline,
                size: 56,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'Сообщения QMS доступны после входа',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (widget.onLogin != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.onLogin,
                  icon: const Icon(Icons.login),
                  label: const Text('Войти в аккаунт'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return FutureBuilder<List<QmsContact>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return ErrorView(error: snap.error!, onRetry: _reload);
        }
        final contacts = snap.data!;
        if (contacts.isEmpty) {
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('Сообщений пока нет')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: contacts.length,
            itemBuilder: (context, i) {
              final c = contacts[i];
              return ListTile(
                leading: Badge(
                  isLabelVisible: c.unread > 0,
                  label: Text('${c.unread}'),
                  child: CircleAvatar(
                    child:
                        c.isSystem
                            ? const Icon(Icons.notifications_outlined)
                            : Text(
                              c.nick.isEmpty
                                  ? '?'
                                  : String.fromCharCode(c.nick.runes.first),
                            ),
                  ),
                ),
                title: Text(c.nick),
                subtitle: Text(fmtTime(c.lastMessageTime)),
                onTap: () {
                  final Widget page =
                      c.isSystem && c.dialogs.isNotEmpty
                          ? QmsThreadPage(
                            client: widget.client,
                            dialogId: c.dialogs.first.id,
                            title: c.dialogs.first.title,
                          )
                          : QmsDialogsPage(client: widget.client, contact: c);
                  Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => page));
                },
              );
            },
          ),
        );
      },
    );
  }
}

class QmsDialogsPage extends StatefulWidget {
  const QmsDialogsPage({
    super.key,
    required this.client,
    required this.contact,
  });
  final FourpdaClient client;
  final QmsContact contact;

  @override
  State<QmsDialogsPage> createState() => _QmsDialogsPageState();
}

class _QmsDialogsPageState extends State<QmsDialogsPage> {
  late Future<List<QmsDialogSummary>> _future = widget.client.qmsDialogs(
    widget.contact.memberId,
  );

  Future<void> _reload() async {
    final next = widget.client.qmsDialogs(widget.contact.memberId);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.contact.nick),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<List<QmsDialogSummary>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final dialogs = snap.data!;
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                for (final d in dialogs)
                  ListTile(
                    title: Text(d.title),
                    subtitle: Text(
                      '${d.messageCount} сообщ. · ${fmtTime(d.lastMessageTime)}',
                    ),
                    trailing:
                        d.unread > 0 ? Badge(label: Text('${d.unread}')) : null,
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => QmsThreadPage(
                                  client: widget.client,
                                  dialogId: d.id,
                                  title: d.title,
                                ),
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

class QmsThreadPage extends StatefulWidget {
  const QmsThreadPage({
    super.key,
    required this.client,
    required this.dialogId,
    required this.title,
  });
  final FourpdaClient client;
  final int dialogId;
  final String title;

  @override
  State<QmsThreadPage> createState() => _QmsThreadPageState();
}

class _QmsThreadPageState extends State<QmsThreadPage> {
  late Future<QmsThread> _future = widget.client.qmsThread(widget.dialogId);

  Future<void> _reload() async {
    final next = widget.client.qmsThread(widget.dialogId);
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<QmsThread>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(error: snap.error!, onRetry: _reload);
          }
          final t = snap.data!;
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              itemCount: t.messages.length,
              itemBuilder: (context, i) {
                final m = t.messages[i];
                final mine = m.authorId != t.contactId;
                final inlineAttachUrls = [
                  for (final a in m.attachments)
                    if (a.imageUrl != null) a.imageUrl!,
                ];
                return Align(
                  alignment:
                      mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.85,
                    ),
                    child: Card(
                      color:
                          mine
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BbcodeView(
                              m.text,
                              attachmentUrls: inlineAttachUrls,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${mine ? 'вы' : t.contactNick} · ${fmtTime(m.time)}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            for (final a in m.attachments)
                              if (a.isImage && a.imageUrl != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: GestureDetector(
                                    onTap:
                                        () => showImageViewer(
                                          context,
                                          a.imageUrl!,
                                          downloadUrl: a.downloadUrl,
                                          filename:
                                              a.name.isEmpty
                                                  ? 'image.jpg'
                                                  : a.name,
                                        ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxHeight: 320,
                                        ),
                                        child: NetImage(
                                          a.imageUrl!,
                                          fallbackUrl: a.downloadUrl,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else if (a.downloadUrl != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: ActionChip(
                                    avatar: const Icon(
                                      Icons.download_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      a.size > 0
                                          ? '${a.name} (${fmtBytes(a.size)})'
                                          : a.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onPressed:
                                        () => openAttachmentInApp(
                                          context,
                                          a.downloadUrl!,
                                          filename: a.name,
                                        ),
                                  ),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    a.size > 0
                                        ? '📎 ${a.name} (${fmtBytes(a.size)})'
                                        : '📎 ${a.name}',
                                    style:
                                        Theme.of(context).textTheme.labelSmall,
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- настройки

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.layout});
  final ValueNotifier<AppLayout> layout;

  static const _palette = <int>[
    0xFFD32F2F,
    0xFFE65100,
    0xFF2E7D32,
    0xFF1565C0,
    0xFF6A1B9A,
    0xFFEEEEEE,
  ];
  static const _seeds = <int>[
    0xFF4355B9,
    0xFF006A60,
    0xFF984061,
    0xFF8B5000,
    0xFF5B5F00,
  ];

  void _setColor(BuildContext context, String id, int? argb) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final next = layout.value.updateItem(
      id,
      (i) =>
          argb == null
              ? i.copyWith(clearColor: true)
              : i.copyWith(colorArgb: argb),
    );
    final issues = next.validate(surfaceArgb: dark ? 0xFF1B1B1F : 0xFFFFFFFF);
    if (issues.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(issues.first.message)));
      return;
    }
    layout.value = next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки'),
        actions: [
          IconButton(
            tooltip: 'Сбросить настройки',
            icon: const Icon(Icons.restore),
            onPressed: () {
              layout.value = const AppLayout();
              snack(context, 'Настройки сброшены');
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<AppLayout>(
        valueListenable: layout,
        builder: (context, l, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Положение панели',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SegmentedButton<DockPosition>(
                segments: const [
                  ButtonSegment(
                    value: DockPosition.bottom,
                    label: Text('Снизу'),
                  ),
                  ButtonSegment(value: DockPosition.top, label: Text('Сверху')),
                  ButtonSegment(
                    value: DockPosition.start,
                    label: Text('Слева'),
                  ),
                  ButtonSegment(value: DockPosition.end, label: Text('Справа')),
                ],
                selected: {l.dock},
                onSelectionChanged:
                    (s) => layout.value = l.copyWith(dock: s.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Подписи кнопок всегда'),
                value: l.labelsAlwaysVisible,
                onChanged:
                    (v) => layout.value = l.copyWith(labelsAlwaysVisible: v),
              ),
              const SizedBox(height: 8),
              Text('Тема', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<ThemeChoice>(
                segments: const [
                  ButtonSegment(
                    value: ThemeChoice.system,
                    label: Text('Система'),
                  ),
                  ButtonSegment(
                    value: ThemeChoice.light,
                    label: Text('Светлая'),
                  ),
                  ButtonSegment(value: ThemeChoice.dark, label: Text('Тёмная')),
                ],
                selected: {l.theme},
                onSelectionChanged:
                    (s) => layout.value = l.copyWith(theme: s.first),
              ),
              const SizedBox(height: 16),
              Text(
                'Основной цвет',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                children: [
                  for (final c in _seeds)
                    GestureDetector(
                      onTap: () => layout.value = l.copyWith(seedColorArgb: c),
                      child: CircleAvatar(
                        backgroundColor: Color(c),
                        child:
                            l.seedColorArgb == c
                                ? const Icon(Icons.check, color: Colors.white)
                                : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Масштаб интерфейса',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Slider(
                min: 0.8,
                max: 1.6,
                divisions: 8,
                label: l.scale.toStringAsFixed(1),
                value: l.scale.clamp(0.8, 1.6),
                onChanged: (v) => layout.value = l.copyWith(scale: v),
              ),
              const SizedBox(height: 8),
              Text(
                'Кнопки: перетаскивайте для порядка',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: l.items.length,
                onReorderItem: (o, n) => layout.value = l.moveItem(o, n),
                itemBuilder: (context, i) {
                  final it = l.items[i];
                  final m = _meta(it.id);
                  return ListTile(
                    key: ValueKey(it.id),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      m.icon,
                      color: it.colorArgb == null ? null : Color(it.colorArgb!),
                    ),
                    title: Text(it.label ?? m.label),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<int>(
                          tooltip: 'Цвет кнопки',
                          icon: const Icon(Icons.palette_outlined),
                          onSelected:
                              (v) =>
                                  _setColor(context, it.id, v == -1 ? null : v),
                          itemBuilder:
                              (_) => [
                                const PopupMenuItem(
                                  value: -1,
                                  child: Text('Как в теме'),
                                ),
                                for (final c in _palette)
                                  PopupMenuItem(
                                    value: c,
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 10,
                                          backgroundColor: Color(c),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                        ),
                        Switch(
                          value: it.visible,
                          onChanged:
                              (v) =>
                                  layout.value = l.updateItem(
                                    it.id,
                                    (x) => x.copyWith(visible: v),
                                  ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
