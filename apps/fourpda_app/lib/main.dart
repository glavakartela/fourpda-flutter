import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'common.dart';
import 'downloads.dart';
import 'l10n.dart';
import 'local_store.dart';
import 'notifications.dart';
import 'pages/customization.dart';
import 'pages/favorites.dart';
import 'pages/forum.dart';
import 'pages/news.dart';
import 'pages/profile.dart';
import 'pages/search.dart';
import 'pages/themes.dart';
import 'pages/topic.dart';
import 'theme_engine.dart';
import 'translator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Защита от падения приложения на Android при резком обрыве TCP/TLS сокета
  // во время переключения Wi-Fi <-> 4G/LTE или потери сотового сигнала.
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (error is SocketException ||
        error is HttpException ||
        error is HandshakeException ||
        error is TransportException ||
        error is TimeoutException) {
      debugPrint('transient network error suppressed: $error');
      return true;
    }
    return false;
  };
  await initLocalStore();
  LocalFavorites.instance.load();
  DownloadManager.instance.load();
  await ThemeManager.instance.load();
  await LiquidGlassWidgets.initialize();
  runApp(
    LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      adaptiveQuality: true,
      theme: const GlassThemeData.ios27(),
      child: const FourpdaApp(),
    ),
  );
}

class FourpdaApp extends StatefulWidget {
  const FourpdaApp({super.key});

  @override
  State<FourpdaApp> createState() => _FourpdaAppState();
}

class _FourpdaAppState extends State<FourpdaApp> with WidgetsBindingObserver {
  final ValueNotifier<AppLayout> layout = ValueNotifier(const AppLayout());
  Session? session;
  Endpoint? _preferredEndpoint;
  bool _restoring = true;
  bool _layoutLoaded = false;
  bool _reconnecting = false;
  bool _hasSavedSession = false;
  String? _restoreError;
  Timer? _healthTimer;
  int _healthTicks = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    layout.addListener(_persistLayout);
    AppL10n.instance.applyFromLayout(layout.value);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _healthTimer?.cancel();
    NotificationCenter.instance.detach();
    layout.removeListener(_persistLayout);
    layout.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _ensureConnected();
    }
  }

  void _persistLayout() {
    AppL10n.instance.applyFromLayout(layout.value);
    if (_layoutLoaded) LayoutStore.save(layout.value);
  }

  void _startHealthMonitor() {
    _healthTimer?.cancel();
    _healthTicks = 0;
    _healthTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _healthTicks++;
      final cur = session;
      if (cur != null && cur.client.isOpen) {
        if (_healthTicks % 3 == 0) cur.client.ping();
      } else {
        _ensureConnected();
      }
    });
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
      if (fresh.endpoint.kind != TransportKind.httpsWeb) {
        EndpointStore.save(fresh.endpoint);
        _preferredEndpoint = fresh.endpoint;
      }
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
      if (mounted) {
        setState(() {
          _hasSavedSession = false;
          _restoring = false;
        });
      }
      return;
    }
    _hasSavedSession = true;
    await _trySavedLogin(saved.memberId, saved.loginKey);
  }

  Future<void> _trySavedLogin(int memberId, String loginKey) async {
    try {
      final s = await connectSession(
        memberId: memberId,
        sessionHash: loginKey,
        preferred: _preferredEndpoint,
      );
      if (!mounted) {
        await s.client.close();
        return;
      }
      if (s.endpoint.kind != TransportKind.httpsWeb) {
        EndpointStore.save(s.endpoint);
        _preferredEndpoint = s.endpoint;
      }
      NotificationCenter.instance.attach(s);
      _startHealthMonitor();
      setState(() {
        session = s;
        _restoreError = null;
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

  Future<void> _retrySavedLogin() async {
    final saved = await SessionStore.load();
    if (saved == null) return;
    if (mounted) {
      setState(() {
        _restoring = true;
        _restoreError = null;
      });
    }
    await _trySavedLogin(saved.memberId, saved.loginKey);
  }

  void _onConnected(Session s, bool remember) {
    if (s.endpoint.kind != TransportKind.httpsWeb) {
      EndpointStore.save(s.endpoint);
      _preferredEndpoint = s.endpoint;
    }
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
    return ListenableBuilder(
      listenable: Listenable.merge([AppL10n.instance, ThemeManager.instance]),
      builder: (context, _) {
        return ValueListenableBuilder<AppLayout>(
          valueListenable: layout,
          builder: (context, l, _) {
            final tm = ThemeManager.instance;
            return MaterialApp(
              title: '4PDA',
              debugShowCheckedModeBanner: false,
              themeMode: _mode(l.theme),
              theme: tm.buildTheme(Brightness.light, l),
              darkTheme: tm.buildTheme(Brightness.dark, l),
              builder:
                  (context, child) => ClientScope(
                    client: session?.client,
                    web: session?.web,
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.linear(l.scale)),
                      child: ThemeBackdropCanvas(child: child!),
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
                        onRetrySaved:
                            _hasSavedSession ? _retrySavedLogin : null,
                      )
                      : HomeShell(
                        session: session!,
                        layout: layout,
                        onLogout: _logout,
                      ),
            );
          },
        );
      },
    );
  }
}

/// Вход по логину и паролю (с капчей) или в гостевом режиме.
/// Пароль нигде не хранится; при включённом «Запомнить вход» на диск
/// записывается только ключ входа (`SessionStore`).
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.onConnected,
    this.notice,
    this.preferredEndpoint,
    this.onRetrySaved,
  });
  final void Function(Session, bool remember) onConnected;
  final String? notice;
  final Endpoint? preferredEndpoint;
  final Future<void> Function()? onRetrySaved;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _login = TextEditingController();
  final _pass = TextEditingController();
  bool _hidden = false;
  bool _remember = true;
  bool _obscurePass = true;
  bool _preferHttps = false;
  bool _busy = false;
  String? _error;

  void _fail(String m) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = m;
    });
  }

  Future<Session> _openSession() => connectSession(
    candidates: _preferHttps ? const [httpsWebEndpoint] : stockEndpoints,
    preferred: _preferHttps ? null : widget.preferredEndpoint,
  );

  Future<void> _connectGuest() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await _openSession();
      if (!mounted) {
        await s.client.close();
        return;
      }
      widget.onConnected(s, false);
    } on ConnectException catch (e) {
      _fail(e.toString());
    } catch (e) {
      _fail(formatUserError(e));
    }
  }

  Future<void> _connectByPassword() async {
    final login = _login.text.trim();
    if (login.isEmpty || _pass.text.isEmpty) {
      _fail('Введите логин и пароль');
      return;
    }
    final s = await _openSession();
    var captcha = 0;
    while (true) {
      // Основной мобильный сервер 4PDA (`app.4pda.to:993`) работает по
      // raw TCP без TLS (как и официальный клиент).
      final outcome = await loginWithPassword(
        s,
        login: login,
        password: _pass.text,
        hidden: _hidden,
        captcha: captcha,
        allowPlaintext: true,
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
                  NetImage(challenge, height: 90, fit: BoxFit.contain)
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
      await _connectByPassword();
    } on AuthException catch (e) {
      _fail('Вход отклонён, статус ${e.status}');
    } on ConnectException catch (e) {
      _fail(e.toString());
    } catch (e) {
      _fail(formatUserError(e));
    }
  }

  @override
  void dispose() {
    _login.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('login_title'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: _login,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: tr('login_label')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pass,
                obscureText: _obscurePass,
                textInputAction: TextInputAction.done,
                onSubmitted: _busy ? null : (_) => _connect(),
                decoration: InputDecoration(
                  labelText: tr('password_label'),
                  suffixIcon: IconButton(
                    tooltip: _obscurePass ? 'Show' : 'Hide',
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
                title: Text(tr('hidden_login')),
                value: _hidden,
                onChanged: (v) => setState(() => _hidden = v),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _remember,
                onChanged:
                    _busy
                        ? null
                        : (v) => setState(() => _remember = v ?? false),
                title: Text(tr('remember_login')),
                subtitle: Text(tr('remember_login_sub')),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Режим HTTPS (4pda.to)'),
                subtitle: const Text(
                  'Для мобильных данных 4G/LTE, если порт 993 заблокирован',
                ),
                value: _preferHttps,
                onChanged:
                    _busy ? null : (v) => setState(() => _preferHttps = v),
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
              if (widget.onRetrySaved != null && widget.notice != null) ...[
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => widget.onRetrySaved!(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Повторить автовход'),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: _busy ? null : _connect,
                child: Text(_busy ? tr('connecting') : tr('login')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _connectGuest,
                icon: const Icon(Icons.explore_outlined),
                label: Text(tr('continue_guest')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed:
                    () => openExternal(
                      context,
                      'https://4pda.to/forum/index.php?act=auth',
                    ),
                child: Text(tr('register_web')),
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

({IconData icon, IconData selected, String label}) _meta(String id) =>
    switch (id) {
      'home' => (
        icon: Icons.home_outlined,
        selected: Icons.home,
        label: tr('tab_home'),
      ),
      'forum' => (
        icon: Icons.forum_outlined,
        selected: Icons.forum,
        label: tr('tab_forum'),
      ),
      'favorites' => (
        icon: Icons.star_outline,
        selected: Icons.star,
        label: tr('tab_favorites'),
      ),
      'qms' => (
        icon: Icons.mail_outline,
        selected: Icons.mail,
        label: tr('tab_qms'),
      ),
      'profile' => (
        icon: Icons.person_outline,
        selected: Icons.person,
        label: tr('tab_profile'),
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
    final stack = IndexedStack(
      index: index,
      children: [
        for (final it in items) _cachedPages[it.id] ?? const SizedBox.shrink(),
      ],
    );
    return ThemedTabSwitcher(activeKey: items[index].id, child: stack);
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
            final ext = FourpdaThemeExt.of(context);
            return Scaffold(
              appBar: AppBar(
                backgroundColor: ext.isGlass ? Colors.transparent : null,
                flexibleSpace: const GlassAppBarBackdrop(),
                title: Text(title),
                actions: [
                  const DownloadsActionButton(),
                  if (widget.session.authenticated)
                    IconButton(
                      tooltip: tr('notifications'),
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
                    tooltip: tr('search'),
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
                    tooltip: tr('settings'),
                    icon: const Icon(Icons.tune),
                    onPressed:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SettingsPage(layout: widget.layout),
                          ),
                        ),
                  ),
                  IconButton(
                    tooltip:
                        widget.session.authenticated
                            ? tr('logout')
                            : tr('login'),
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
                  final dockAtTop = !p.vertical && p.edge == DockPosition.top;
                  final body = Expanded(
                    child: Column(
                      children: [
                        if (!dockAtTop) const ActiveDownloadsBar(),
                        Expanded(child: _tabBody(items, index)),
                        if (dockAtTop) const ActiveDownloadsBar(),
                      ],
                    ),
                  );

                  if (p.vertical) {
                    final rail = GlassDockFrame(
                      vertical: true,
                      child: NavigationRail(
                        backgroundColor:
                            ext.isGlass ? Colors.transparent : null,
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
                      ),
                    );
                    const divider = VerticalDivider(width: 1);
                    return Row(
                      children:
                          p.edge == DockPosition.start
                              ? [rail, if (!ext.floatingDock) divider, body]
                              : [body, if (!ext.floatingDock) divider, rail],
                    );
                  }

                  // В режиме Liquid Glass, кастомной поверхности или плавающего
                  // дока используем настраиваемую панель навигации.
                  final useCustomDock =
                      ext.hasCustomSurface ||
                      ext.floatingDock ||
                      ext.chrome.dockIndicator != ThemeDockIndicator.pill ||
                      ext.geometry.dockRadius != null;
                  if (useCustomDock) {
                    final glassDests = [
                      for (final it in items)
                        GlassNavDestination(
                          icon: _meta(it.id).icon,
                          selectedIcon: _meta(it.id).selected,
                          label: label(it),
                          badgeCount: _badgeCount(it.id),
                          accentColor:
                              it.colorArgb == null
                                  ? null
                                  : Color(it.colorArgb!),
                        ),
                    ];
                    final navBar = LiquidGlassNavBar(
                      destinations: glassDests,
                      selectedIndex: index,
                      onSelected: select,
                      showLabels: p.showLabels,
                      floating: ext.floatingDock,
                      atTop: dockAtTop,
                    );
                    if (ext.floatingDock && !dockAtTop) {
                      final mq = MediaQuery.of(context);
                      final extraBottom =
                          ext.resolvedDockHeight +
                          (ext.geometry.dockMarginBottom ?? 10) +
                          12;
                      return Stack(
                        children: [
                          MediaQuery(
                            data: mq.copyWith(
                              padding: mq.padding.copyWith(
                                bottom: mq.padding.bottom + extraBottom,
                              ),
                            ),
                            child: Column(
                              children: [
                                const ActiveDownloadsBar(),
                                Expanded(child: _tabBody(items, index)),
                              ],
                            ),
                          ),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: navBar,
                          ),
                        ],
                      );
                    }
                    return Column(
                      children: dockAtTop ? [navBar, body] : [body, navBar],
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
              void openContactProfile() {
                if (c.isSystem || c.memberId <= 0) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileViewPage(memberId: c.memberId),
                  ),
                );
              }

              return ListTile(
                leading: Badge(
                  isLabelVisible: c.unread > 0,
                  label: Text('${c.unread}'),
                  child:
                      c.isSystem
                          ? const CircleAvatar(
                            child: Icon(Icons.notifications_outlined),
                          )
                          : InkWell(
                            customBorder: const CircleBorder(),
                            onTap: openContactProfile,
                            child: ProfileAvatar(
                              memberId: c.memberId,
                              fallbackUrl: c.avatarUrl,
                              nick: c.nick,
                              radius: 20,
                            ),
                          ),
                ),
                title: Text(c.nick),
                subtitle: Text(fmtTime(c.lastMessageTime)),
                trailing:
                    !c.isSystem && c.memberId > 0
                        ? IconButton(
                          tooltip: tr('open_profile'),
                          icon: const Icon(Icons.person_outline, size: 20),
                          onPressed: openContactProfile,
                        )
                        : null,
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
    final canProfile = !widget.contact.isSystem && widget.contact.memberId > 0;
    void openProfile() {
      if (!canProfile) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileViewPage(memberId: widget.contact.memberId),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: canProfile ? openProfile : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canProfile) ...[
                ProfileAvatar(
                  memberId: widget.contact.memberId,
                  fallbackUrl: widget.contact.avatarUrl,
                  nick: widget.contact.nick,
                  radius: 14,
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  widget.contact.nick,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (canProfile)
            IconButton(
              tooltip: tr('open_profile'),
              icon: const Icon(Icons.person_outline),
              onPressed: openProfile,
            ),
          IconButton(
            tooltip: tr('refresh'),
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
                                  contactId:
                                      canProfile
                                          ? widget.contact.memberId
                                          : null,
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
    this.contactId,
  });
  final FourpdaClient client;
  final int dialogId;
  final String title;
  final int? contactId;

  @override
  State<QmsThreadPage> createState() => _QmsThreadPageState();
}

class _QmsThreadPageState extends State<QmsThreadPage> {
  late Future<QmsThread> _future = _load();
  int _contactId = 0;

  @override
  void initState() {
    super.initState();
    _contactId = widget.contactId ?? 0;
  }

  Future<QmsThread> _load() async {
    final t = await widget.client.qmsThread(widget.dialogId);
    if (mounted && t.contactId > 0 && _contactId != t.contactId) {
      setState(() => _contactId = t.contactId);
    }
    return t;
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  void _openContactProfile() {
    if (_contactId <= 0) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileViewPage(memberId: _contactId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (_contactId > 0)
            IconButton(
              tooltip: tr('open_profile'),
              icon: const Icon(Icons.person_outline),
              onPressed: _openContactProfile,
            ),
          IconButton(
            tooltip: tr('refresh'),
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
                            TranslatableBbcodeView(
                              source: m.text,
                              attachmentUrls: inlineAttachUrls,
                            ),
                            const SizedBox(height: 4),
                            InkWell(
                              onTap:
                                  !mine && t.contactId > 0
                                      ? () => Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder:
                                              (_) => ProfileViewPage(
                                                memberId: t.contactId,
                                              ),
                                        ),
                                      )
                                      : null,
                              child: Text(
                                '${mine ? 'вы' : t.contactNick} · ${fmtTime(m.time)}',
                                style: Theme.of(
                                  context,
                                ).textTheme.labelSmall?.copyWith(
                                  color:
                                      !mine && t.contactId > 0
                                          ? Theme.of(
                                            context,
                                          ).colorScheme.primary
                                          : null,
                                ),
                              ),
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

  Future<String?> _pickLanguageSheet(
    BuildContext context, {
    required String title,
    required String current,
    required String defaultCode,
    required String defaultLabel,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (ctx, scrollCtrl) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    title,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    controller: scrollCtrl,
                    children: [
                      ListTile(
                        leading: Icon(
                          current == defaultCode
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color:
                              current == defaultCode
                                  ? Theme.of(ctx).colorScheme.primary
                                  : null,
                        ),
                        title: Text(defaultLabel),
                        onTap: () => Navigator.of(ctx).pop(defaultCode),
                      ),
                      const Divider(height: 1),
                      for (final lang in supportedAppLanguages)
                        ListTile(
                          leading: Icon(
                            current == lang.code
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color:
                                current == lang.code
                                    ? Theme.of(ctx).colorScheme.primary
                                    : null,
                          ),
                          title: Text(lang.nativeName),
                          subtitle: Text(lang.englishName),
                          trailing: Text(
                            lang.code.toUpperCase(),
                            style: Theme.of(ctx).textTheme.labelSmall,
                          ),
                          onTap: () => Navigator.of(ctx).pop(lang.code),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('settings')),
        actions: [
          IconButton(
            tooltip: tr('reset_settings'),
            icon: const Icon(Icons.restore),
            onPressed: () {
              layout.value = const AppLayout();
              snack(context, tr('settings_reset'));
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
                tr('lang_section'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.language),
                      title: Text(tr('app_language')),
                      subtitle: Text(
                        AppL10n.instance.languageName(l.localeCode),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final picked = await _pickLanguageSheet(
                          context,
                          title: tr('app_language'),
                          current: l.localeCode,
                          defaultCode: 'system',
                          defaultLabel: tr('system_lang'),
                        );
                        if (picked != null) {
                          layout.value = l.copyWith(localeCode: picked);
                        }
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.translate),
                      title: Text(tr('auto_translate')),
                      subtitle: Text(tr('auto_translate_sub')),
                      value: l.autoTranslate,
                      onChanged:
                          (v) => layout.value = l.copyWith(autoTranslate: v),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.g_translate),
                      title: Text(tr('translate_target')),
                      subtitle: Text(
                        AppL10n.instance.languageName(l.translateTarget),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final picked = await _pickLanguageSheet(
                          context,
                          title: tr('translate_target'),
                          current: l.translateTarget,
                          defaultCode: 'auto',
                          defaultLabel: tr('same_as_ui'),
                        );
                        if (picked != null) {
                          layout.value = l.copyWith(translateTarget: picked);
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: ThemeManager.instance,
                builder: (context, _) {
                  final pack = ThemeManager.instance.effectivePack;
                  return Column(
                    children: [
                      Card(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Icon(
                            pack.effect == ThemeEffect.liquidGlass
                                ? Icons.blur_on
                                : Icons.palette_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text('Темы'),
                          subtitle: Text(
                            '${pack.name} · Импорт .zip, Flutter (.dart), GitHub и JSON',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) => ThemesStudioPage(layout: layout),
                                ),
                              ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Card(
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Icon(
                            Icons.auto_fix_high_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text('Движок кастомизации'),
                          subtitle: Text(
                            'Интеракции (${pack.interaction.buttonFeedback.name} / ${pack.interaction.neighborReaction.name}), пружины, линза и геометрия',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) => CustomizationEnginePage(
                                        layout: layout,
                                      ),
                                ),
                              ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(
                tr('dock_position'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SegmentedButton<DockPosition>(
                segments: [
                  ButtonSegment(
                    value: DockPosition.bottom,
                    label: Text(tr('dock_bottom')),
                  ),
                  ButtonSegment(
                    value: DockPosition.top,
                    label: Text(tr('dock_top')),
                  ),
                  ButtonSegment(
                    value: DockPosition.start,
                    label: Text(tr('dock_start')),
                  ),
                  ButtonSegment(
                    value: DockPosition.end,
                    label: Text(tr('dock_end')),
                  ),
                ],
                selected: {l.dock},
                onSelectionChanged:
                    (s) => layout.value = l.copyWith(dock: s.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('labels_always')),
                value: l.labelsAlwaysVisible,
                onChanged:
                    (v) => layout.value = l.copyWith(labelsAlwaysVisible: v),
              ),
              const SizedBox(height: 8),
              Text(tr('theme'), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<ThemeChoice>(
                segments: [
                  ButtonSegment(
                    value: ThemeChoice.system,
                    label: Text(tr('theme_system')),
                  ),
                  ButtonSegment(
                    value: ThemeChoice.light,
                    label: Text(tr('theme_light')),
                  ),
                  ButtonSegment(
                    value: ThemeChoice.dark,
                    label: Text(tr('theme_dark')),
                  ),
                ],
                selected: {l.theme},
                onSelectionChanged:
                    (s) => layout.value = l.copyWith(theme: s.first),
              ),
              const SizedBox(height: 16),
              Text(
                tr('accent_color'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                children: [
                  for (final c in _seeds)
                    GestureDetector(
                      onTap: () {
                        layout.value = l.copyWith(seedColorArgb: c);
                        ThemeManager.instance.updateOverrides(
                          ThemeManager.instance.overrides.copyWith(
                            customSeedArgb: c,
                          ),
                        );
                      },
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
                tr('ui_scale'),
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
                tr('dock_buttons'),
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
