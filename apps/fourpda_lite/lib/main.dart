import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// 4PDA Lite: максимально лёгкий клиент без шейдеров, движка тем, фоновых
/// таймеров и тяжёлых анимаций, с жёстким лимитом кэша изображений (8 МБ).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Жёстко ограничиваем кэш изображений в ОЗУ (по умолчанию Flutter держит 100 МБ).
  PaintingBinding.instance.imageCache.maximumSize = 18;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 8 << 20;

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (error is SocketException ||
        error is HttpException ||
        error is HandshakeException ||
        error is TransportException ||
        error is TimeoutException) {
      return true;
    }
    return false;
  };
  await _LiteStore.init();
  runApp(const FourpdaLiteApp());
}

// =========================================================================
// Минимальное локальное хранилище (только сессия + светлая/тёмная + экономия ОЗУ)
// =========================================================================

class _LiteStore {
  static Directory? _dir;

  static Future<void> init() async {
    try {
      final xdg = Platform.environment['XDG_CONFIG_HOME'];
      if (xdg != null && xdg.isNotEmpty) {
        _dir = Directory('$xdg/fourpda_lite');
      } else {
        _dir = await getApplicationSupportDirectory();
      }
      await _dir!.create(recursive: true);
    } catch (_) {
      _dir = null;
    }
  }

  static File? _file(String name) =>
      _dir == null ? null : File('${_dir!.path}/$name');

  static Future<Map<String, Object?>> loadPrefs() async {
    try {
      final f = _file('lite_prefs.json');
      if (f != null && f.existsSync()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map) return raw.cast<String, Object?>();
      }
    } catch (_) {}
    return const {};
  }

  static Future<void> savePrefs(Map<String, Object?> data) async {
    try {
      final f = _file('lite_prefs.json');
      if (f != null) await f.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  static Future<({int memberId, String loginKey})?> loadSession() async {
    try {
      final f = _file('lite_session.json');
      if (f != null && f.existsSync()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map && raw['id'] is int && raw['key'] is String) {
          return (memberId: raw['id'] as int, loginKey: raw['key'] as String);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveSession(int memberId, String loginKey) async {
    try {
      final f = _file('lite_session.json');
      if (f != null) {
        await f.writeAsString(jsonEncode({'id': memberId, 'key': loginKey}));
      }
    } catch (_) {}
  }

  static Future<void> clearSession() async {
    try {
      final f = _file('lite_session.json');
      if (f != null && f.existsSync()) await f.delete();
    } catch (_) {}
  }
}

// =========================================================================
// Корень приложения
// =========================================================================

class FourpdaLiteApp extends StatefulWidget {
  const FourpdaLiteApp({super.key});

  @override
  State<FourpdaLiteApp> createState() => _FourpdaLiteAppState();
}

class _FourpdaLiteAppState extends State<FourpdaLiteApp> {
  Session? _session;
  bool _restoring = true;
  String? _restoreError;
  ThemeMode _themeMode = ThemeMode.system;
  bool _lowRamNoFeedImages = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    final prefs = await _LiteStore.loadPrefs();
    final modeIdx = prefs['themeMode'];
    if (modeIdx is int && modeIdx >= 0 && modeIdx < ThemeMode.values.length) {
      _themeMode = ThemeMode.values[modeIdx];
    }
    if (prefs['noFeedImages'] is bool) {
      _lowRamNoFeedImages = prefs['noFeedImages'] as bool;
    }

    final saved = await _LiteStore.loadSession();
    if (saved == null) {
      if (mounted) setState(() => _restoring = false);
      return;
    }
    try {
      final s = await connectSession(
        memberId: saved.memberId,
        sessionHash: saved.loginKey,
      );
      if (!mounted) {
        await s.client.close();
        return;
      }
      setState(() {
        _session = s;
        _restoring = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _restoreError = 'Не удалось восстановить вход: $e';
          _restoring = false;
        });
      }
    }
  }

  void _updatePrefs({ThemeMode? mode, bool? noFeedImages}) {
    setState(() {
      if (mode != null) _themeMode = mode;
      if (noFeedImages != null) _lowRamNoFeedImages = noFeedImages;
    });
    _LiteStore.savePrefs({
      'themeMode': _themeMode.index,
      'noFeedImages': _lowRamNoFeedImages,
    });
  }

  void _onConnected(Session s, bool remember) {
    if (remember && s.memberId != null && s.loginKey != null) {
      _LiteStore.saveSession(s.memberId!, s.loginKey!);
    }
    setState(() {
      _session = s;
      _restoreError = null;
    });
  }

  Future<void> _logout() async {
    final wasAuth = _session?.authenticated ?? false;
    await _session?.client.close();
    if (wasAuth) await _LiteStore.clearSession();
    PaintingBinding.instance.imageCache.clear();
    if (mounted) setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '4PDA Lite',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF4355B9),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF4355B9),
        brightness: Brightness.dark,
      ),
      home:
          _restoring
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : _session == null
              ? _LiteLoginScreen(
                notice: _restoreError,
                onConnected: _onConnected,
              )
              : _LiteHomeShell(
                session: _session!,
                themeMode: _themeMode,
                noFeedImages: _lowRamNoFeedImages,
                onThemeMode: (m) => _updatePrefs(mode: m),
                onNoFeedImages: (v) => _updatePrefs(noFeedImages: v),
                onLogout: _logout,
              ),
    );
  }
}

// =========================================================================
// Вход (с авто-фоллбэком и тумблером HTTPS для 4G/LTE)
// =========================================================================

class _LiteLoginScreen extends StatefulWidget {
  const _LiteLoginScreen({this.notice, required this.onConnected});
  final String? notice;
  final void Function(Session, bool remember) onConnected;

  @override
  State<_LiteLoginScreen> createState() => _LiteLoginScreenState();
}

class _LiteLoginScreenState extends State<_LiteLoginScreen> {
  final _login = TextEditingController();
  final _pass = TextEditingController();
  bool _remember = true;
  bool _preferHttps = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _login.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<Session> _open() => connectSession(
    candidates: _preferHttps ? const [httpsWebEndpoint] : stockEndpoints,
  );

  Future<void> _connectGuest() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await _open();
      if (!mounted) {
        await s.client.close();
        return;
      }
      widget.onConnected(s, false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _connectPassword() async {
    final login = _login.text.trim();
    if (login.isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Введите логин и пароль');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await _open();
      var captcha = 0;
      while (true) {
        final out = await loginWithPassword(
          s,
          login: login,
          password: _pass.text,
          captcha: captcha,
          allowPlaintext: true,
        );
        if (!mounted) {
          await s.client.close();
          return;
        }
        switch (out) {
          case LoginSuccess():
            widget.onConnected(s, _remember);
            return;
          case LoginRejected(:final status):
            await s.client.close();
            setState(() {
              _busy = false;
              _error = 'Вход отклонён (статус $status)';
            });
            return;
          case LoginCaptchaRequired(:final challenge):
            final code = await _askCaptcha(challenge);
            if (code == null) {
              await s.client.close();
              setState(() {
                _busy = false;
                _error = 'Вход отменён';
              });
              return;
            }
            captcha = code;
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<int?> _askCaptcha(String url) {
    final c = TextEditingController();
    return showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Код с картинки'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (url.startsWith('http'))
                  Image.network(url, height: 84, cacheHeight: 168),
                TextField(
                  controller: c,
                  autofocus: true,
                  keyboardType: TextInputType.number,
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
                child: const Text('ОК'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('4PDA Lite')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: _login,
                decoration: const InputDecoration(labelText: 'Логин'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Пароль'),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _remember,
                onChanged:
                    _busy
                        ? null
                        : (v) => setState(() => _remember = v ?? false),
                title: const Text('Запомнить вход'),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _preferHttps,
                onChanged:
                    _busy ? null : (v) => setState(() => _preferHttps = v),
                title: const Text('HTTPS-режим (4pda.to)'),
                subtitle: const Text('Для 4G/LTE, если порт 993 заблокирован'),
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
                onPressed: _busy ? null : _connectPassword,
                child: Text(_busy ? 'Подключение…' : 'Войти'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _connectGuest,
                child: const Text('Гость (без входа)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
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

// =========================================================================
// Главный экран (4 вкладки, минимум виджетов и памяти)
// =========================================================================

class _LiteHomeShell extends StatefulWidget {
  const _LiteHomeShell({
    required this.session,
    required this.themeMode,
    required this.noFeedImages,
    required this.onThemeMode,
    required this.onNoFeedImages,
    required this.onLogout,
  });

  final Session session;
  final ThemeMode themeMode;
  final bool noFeedImages;
  final ValueChanged<ThemeMode> onThemeMode;
  final ValueChanged<bool> onNoFeedImages;
  final VoidCallback onLogout;

  @override
  State<_LiteHomeShell> createState() => _LiteHomeShellState();
}

class _LiteHomeShellState extends State<_LiteHomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final titles = const ['Новости', 'Форум', 'Избранное', 'Профиль / QMS'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          if (s.endpoint.kind == TransportKind.httpsWeb)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Center(
                child: Text('HTTPS', style: TextStyle(fontSize: 12)),
              ),
            ),
        ],
      ),
      body: switch (_tab) {
        0 => _LiteNewsTab(session: s, noImages: widget.noFeedImages),
        1 => _LiteForumIndexTab(session: s),
        2 => _LiteFavoritesTab(session: s),
        _ => _LiteAccountTab(
          session: s,
          themeMode: widget.themeMode,
          noFeedImages: widget.noFeedImages,
          onThemeMode: widget.onThemeMode,
          onNoFeedImages: widget.onNoFeedImages,
          onLogout: widget.onLogout,
        ),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          if (i != _tab) {
            // Сбрасываем неиспользуемый кэш картинок при смене вкладки.
            PaintingBinding.instance.imageCache.clearLiveImages();
            setState(() => _tab = i);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.article_outlined),
            selectedIcon: Icon(Icons.article),
            label: 'Новости',
          ),
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: 'Форум',
          ),
          NavigationDestination(
            icon: Icon(Icons.star_outline),
            selectedIcon: Icon(Icons.star),
            label: 'Избр.',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Меню',
          ),
        ],
      ),
    );
  }
}

// =========================================================================
// 1. Новости + статья + комментарии
// =========================================================================

class _LiteNewsTab extends StatefulWidget {
  const _LiteNewsTab({required this.session, required this.noImages});
  final Session session;
  final bool noImages;

  @override
  State<_LiteNewsTab> createState() => _LiteNewsTabState();
}

class _LiteNewsTabState extends State<_LiteNewsTab> {
  final List<NewsItem> _items = [];
  bool _loading = true;
  Object? _err;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _items.clear();
      _total = 0;
    }
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final page = await widget.session.client.newsList(
        offset: _items.length,
        limit: 20,
      );
      if (!mounted) return;
      final seen = {for (final n in _items) n.id};
      setState(() {
        _total = page.total;
        _items.addAll(page.items.where((n) => seen.add(n.id)));
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty && _err != null) {
      return _LiteError(error: _err!, onRetry: () => _load(reset: true));
    }
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == _items.length) {
            if (_loading) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            }
            if (_items.length < _total) {
              return TextButton(
                onPressed: _load,
                child: const Text('Загрузить ещё'),
              );
            }
            return const SizedBox(height: 16);
          }
          final n = _items[i];
          return ListTile(
            leading:
                (!widget.noImages && n.imageUrl.isNotEmpty)
                    ? ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(
                        n.imageUrl,
                        width: 68,
                        height: 52,
                        cacheWidth: 160,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(width: 68),
                      ),
                    )
                    : null,
            title: Text(n.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if (n.author.isNotEmpty) n.author,
                if (n.commentsCount > 0) '💬 ${n.commentsCount}',
              ].join(' · '),
              style: Theme.of(context).textTheme.labelSmall,
            ),
            onTap:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder:
                        (_) => _LiteArticlePage(
                          session: widget.session,
                          id: n.id,
                          title: n.title,
                        ),
                  ),
                ),
          );
        },
      ),
    );
  }
}

class _LiteArticlePage extends StatelessWidget {
  const _LiteArticlePage({
    required this.session,
    required this.id,
    required this.title,
  });

  final Session session;
  final int id;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, maxLines: 1)),
      body: FutureBuilder<NewsArticle>(
        future: session.client.newsArticle(id),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _LiteError(error: snap.error!);
          }
          final art = snap.data!;
          final comments = art.comments.where((c) => !c.isDeleted).toList();
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Text(art.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              _LiteBbView(parseBbcode(art.text), session: session),
              if (comments.isNotEmpty) ...[
                const Divider(height: 28),
                Text(
                  'Комментарии (${comments.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final c in comments)
                  Padding(
                    padding: EdgeInsets.only(
                      left: c.parentId > 0 ? 16 : 0,
                      bottom: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.author,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(c.decodedText),
                      ],
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// =========================================================================
// 2. Форум -> раздел -> тема
// =========================================================================

class _LiteForumIndexTab extends StatefulWidget {
  const _LiteForumIndexTab({required this.session});
  final Session session;

  @override
  State<_LiteForumIndexTab> createState() => _LiteForumIndexTabState();
}

class _LiteForumIndexTabState extends State<_LiteForumIndexTab> {
  late Future<List<ForumIndexEntry>> _f = widget.session.client.forumIndex();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ForumIndexEntry>>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return _LiteError(
            error: snap.error!,
            onRetry:
                () => setState(() => _f = widget.session.client.forumIndex()),
          );
        }
        final all = snap.data!;
        final rows = _q.trim().isEmpty ? all : searchForumIndex(all, _q.trim());
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Фильтр разделов',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final e = rows[i];
                  if (e.isHeader && _q.trim().isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(
                        e.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    );
                  }
                  return ListTile(
                    dense: true,
                    title: Text(e.name),
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder:
                                (_) => _LiteForumPage(
                                  session: widget.session,
                                  id: e.id,
                                  title: e.name,
                                ),
                          ),
                        ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LiteForumPage extends StatefulWidget {
  const _LiteForumPage({
    required this.session,
    required this.id,
    required this.title,
  });
  final Session session;
  final int id;
  final String title;

  @override
  State<_LiteForumPage> createState() => _LiteForumPageState();
}

class _LiteForumPageState extends State<_LiteForumPage> {
  int _offset = 0;
  late Future<ForumPageData> _f = _load();

  Future<ForumPageData> _load() =>
      widget.session.client.forumPage(widget.id, offset: _offset, limit: 30);

  void _goto(int nextOffset) {
    setState(() {
      _offset = nextOffset < 0 ? 0 : nextOffset;
      _f = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1)),
      body: FutureBuilder<ForumPageData>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _LiteError(
              error: snap.error!,
              onRetry: () => setState(() => _f = _load()),
            );
          }
          final p = snap.data!;
          final pageNum = (_offset ~/ 30) + 1;
          final pages = p.totalTopics <= 0 ? 1 : (p.totalTopics + 29) ~/ 30;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => setState(() => _f = _load()),
                  child: ListView(
                    children: [
                      if (_offset == 0)
                        for (final s in p.subforums)
                          ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.folder_outlined,
                              size: 18,
                            ),
                            title: Text(s.name),
                            onTap:
                                () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder:
                                        (_) => _LiteForumPage(
                                          session: widget.session,
                                          id: s.id,
                                          title: s.name,
                                        ),
                                  ),
                                ),
                          ),
                      if (_offset == 0 &&
                          p.subforums.isNotEmpty &&
                          p.topics.isNotEmpty)
                        const Divider(height: 1),
                      for (final t in p.topics)
                        ListTile(
                          dense: true,
                          title: Text(
                            t.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle:
                              t.description.isNotEmpty ||
                                      t.lastAuthor.isNotEmpty
                                  ? Text(
                                    [
                                      if (t.description.isNotEmpty)
                                        t.description,
                                      if (t.lastAuthor.isNotEmpty) t.lastAuthor,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                  : null,
                          onTap:
                              () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) => _LiteTopicPage(
                                        session: widget.session,
                                        topicId: t.id,
                                        title: t.title,
                                      ),
                                ),
                              ),
                        ),
                      if (p.topics.isEmpty && p.subforums.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('В разделе нет тем')),
                        ),
                    ],
                  ),
                ),
              ),
              if (pages > 1)
                SafeArea(
                  top: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed:
                            _offset > 0 ? () => _goto(_offset - 30) : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('Стр. $pageNum / $pages'),
                      IconButton(
                        onPressed: p.hasMore ? () => _goto(_offset + 30) : null,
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

class _LiteTopicPage extends StatefulWidget {
  const _LiteTopicPage({
    required this.session,
    required this.topicId,
    required this.title,
    this.postId,
  });
  final Session session;
  final int topicId;
  final String title;
  final int? postId;

  @override
  State<_LiteTopicPage> createState() => _LiteTopicPageState();
}

class _LiteTopicPageState extends State<_LiteTopicPage> {
  final _reply = TextEditingController();
  int _offset = 0;
  int? _postId;
  bool _sending = false;
  late Future<WebTopicPage> _f;

  @override
  void initState() {
    super.initState();
    _postId = widget.postId;
    _f = _load();
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<WebTopicPage> _load() async {
    final p = await fetchTopicPage(
      topicId: widget.topicId,
      offset: _offset,
      postId: _postId,
      session: widget.session.web,
    );
    _offset = p.offset;
    _postId = null;
    return p;
  }

  void _gotoPage(int page) {
    setState(() {
      _offset = (page < 1 ? 0 : page - 1) * 20;
      _postId = null;
      _f = _load();
    });
  }

  Future<void> _send(WebTopicPage p) async {
    final w = widget.session.web;
    final txt = _reply.text.trim();
    if (w == null || txt.isEmpty) return;
    setState(() => _sending = true);
    try {
      await sendTopicReply(
        session: w,
        forumId: p.forumId,
        topicId: p.topicId,
        authKey: p.authKey,
        text: txt,
      );
      _reply.clear();
      setState(() => _f = _load());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1)),
      body: FutureBuilder<WebTopicPage>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _LiteError(
              error: snap.error!,
              onRetry: () => setState(() => _f = _load()),
            );
          }
          final p = snap.data!;
          final canReply =
              widget.session.web != null &&
              p.forumId > 0 &&
              p.authKey.isNotEmpty;
          return Column(
            children: [
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(10),
                  itemCount: p.posts.length,
                  separatorBuilder: (_, _) => const Divider(height: 16),
                  itemBuilder: (context, i) {
                    final post = p.posts[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${post.nick} · ${post.time}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Text(
                              '#${post.number}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _LiteBbView(post.body, session: widget.session),
                      ],
                    );
                  },
                ),
              ),
              if (canReply)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _reply,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Быстрый ответ…',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _sending ? null : () => _send(p),
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              if (p.totalPages > 1)
                SafeArea(
                  top: false,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: p.page > 1 ? () => _gotoPage(1) : null,
                        icon: const Icon(Icons.first_page),
                      ),
                      IconButton(
                        onPressed:
                            p.page > 1 ? () => _gotoPage(p.page - 1) : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('${p.page} / ${p.totalPages}'),
                      IconButton(
                        onPressed:
                            p.page < p.totalPages
                                ? () => _gotoPage(p.page + 1)
                                : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                      IconButton(
                        onPressed:
                            p.page < p.totalPages
                                ? () => _gotoPage(p.totalPages)
                                : null,
                        icon: const Icon(Icons.last_page),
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

// =========================================================================
// 3. Избранное
// =========================================================================

class _LiteFavoritesTab extends StatefulWidget {
  const _LiteFavoritesTab({required this.session});
  final Session session;

  @override
  State<_LiteFavoritesTab> createState() => _LiteFavoritesTabState();
}

class _LiteFavoritesTabState extends State<_LiteFavoritesTab> {
  List<WebFavoriteItem> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final merged = <WebFavoriteItem>[];
    final seen = <int>{};
    try {
      for (final f in await widget.session.client.memberFavorites()) {
        if (seen.add(f.topicId)) {
          merged.add(
            WebFavoriteItem(
              topicId: f.topicId,
              forumId: 0,
              title: f.title,
              subtitle: f.description,
              lastAuthor: f.lastAuthor,
              lastTime: '',
              unread: f.unread,
              pinned: f.pinned,
              isForum: false,
            ),
          );
        }
      }
    } catch (_) {}
    final w = widget.session.web;
    if (w != null) {
      try {
        final page = await fetchWebFavorites(w);
        for (final f in page.items) {
          if (!f.isForum && f.topicId > 0 && seen.add(f.topicId)) {
            merged.add(f);
          }
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _items = merged;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Избранных тем пока нет'),
            TextButton(onPressed: _load, child: const Text('Обновить')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: _items.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final f = _items[i];
          return ListTile(
            dense: true,
            leading: Icon(
              f.unread ? Icons.mark_chat_unread : Icons.chat_bubble_outline,
              size: 18,
            ),
            title: Text(f.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle:
                f.lastAuthor.isNotEmpty ? Text('Посл.: ${f.lastAuthor}') : null,
            onTap:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder:
                        (_) => _LiteTopicPage(
                          session: widget.session,
                          topicId: f.topicId,
                          title: f.title,
                        ),
                  ),
                ),
          );
        },
      ),
    );
  }
}

// =========================================================================
// 4. Профиль / QMS / Минимальные настройки
// =========================================================================

class _LiteAccountTab extends StatelessWidget {
  const _LiteAccountTab({
    required this.session,
    required this.themeMode,
    required this.noFeedImages,
    required this.onThemeMode,
    required this.onNoFeedImages,
    required this.onLogout,
  });

  final Session session;
  final ThemeMode themeMode;
  final bool noFeedImages;
  final ValueChanged<ThemeMode> onThemeMode;
  final ValueChanged<bool> onNoFeedImages;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(
            session.authenticated
                ? 'Аккаунт ID ${session.memberId}'
                : 'Гостевой режим',
          ),
          subtitle: Text('Подключение: ${session.endpoint.label}'),
        ),
        if (session.authenticated)
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: const Text('Сообщения (QMS)'),
            trailing: const Icon(Icons.chevron_right),
            onTap:
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _LiteQmsPage(session: session),
                  ),
                ),
          ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Авто')),
              ButtonSegment(value: ThemeMode.light, label: Text('Светлая')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Тёмная')),
            ],
            selected: {themeMode},
            onSelectionChanged: (s) => onThemeMode(s.first),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Без фото в ленте новостей'),
          subtitle: const Text('Минимум ОЗУ и мобильного трафика'),
          value: noFeedImages,
          onChanged: onNoFeedImages,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('Очистить кэш ОЗУ'),
          onTap: () {
            PaintingBinding.instance.imageCache.clear();
            PaintingBinding.instance.imageCache.clearLiveImages();
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Кэш ОЗУ очищен')));
          },
        ),
        const Divider(),
        FilledButton.tonalIcon(
          onPressed: onLogout,
          icon: const Icon(Icons.logout),
          label: const Text('Выйти'),
        ),
      ],
    );
  }
}

class _LiteQmsPage extends StatelessWidget {
  const _LiteQmsPage({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QMS')),
      body: FutureBuilder<List<QmsContact>>(
        future: session.client.qmsContacts(),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return _LiteError(error: snap.error!);
          final list = snap.data!;
          if (list.isEmpty) {
            return const Center(child: Text('Диалогов нет'));
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final c = list[i];
              return ListTile(
                title: Text(c.nick),
                trailing: c.unread > 0 ? Badge.count(count: c.unread) : null,
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => _LiteQmsDialogsPage(
                              session: session,
                              contact: c,
                            ),
                      ),
                    ),
              );
            },
          );
        },
      ),
    );
  }
}

class _LiteQmsDialogsPage extends StatelessWidget {
  const _LiteQmsDialogsPage({required this.session, required this.contact});
  final Session session;
  final QmsContact contact;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(contact.nick)),
      body: FutureBuilder<List<QmsDialogSummary>>(
        future: session.client.qmsDialogs(contact.memberId),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return _LiteError(error: snap.error!);
          final dialogs = snap.data!;
          return ListView.separated(
            itemCount: dialogs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final d = dialogs[i];
              return ListTile(
                title: Text(d.title.isEmpty ? 'Диалог #${d.id}' : d.title),
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => _LiteQmsThreadPage(
                              session: session,
                              dialogId: d.id,
                              title: d.title,
                            ),
                      ),
                    ),
              );
            },
          );
        },
      ),
    );
  }
}

class _LiteQmsThreadPage extends StatelessWidget {
  const _LiteQmsThreadPage({
    required this.session,
    required this.dialogId,
    required this.title,
  });
  final Session session;
  final int dialogId;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title.isEmpty ? 'Диалог' : title)),
      body: FutureBuilder<QmsThread>(
        future: session.client.qmsThread(dialogId),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return _LiteError(error: snap.error!);
          final th = snap.data!;
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: th.messages.length,
            separatorBuilder: (_, _) => const Divider(height: 12),
            itemBuilder: (context, i) {
              final m = th.messages[i];
              return _LiteBbView(parseBbcode(m.text), session: session);
            },
          );
        },
      ),
    );
  }
}

// =========================================================================
// Сверхлёгкий рендер BBCode (текст, цитаты, код, спойлеры, ссылки, картинки)
// =========================================================================

class _LiteBbView extends StatelessWidget {
  const _LiteBbView(this.nodes, {required this.session});
  final List<BbNode> nodes;
  final Session session;

  String _plainOf(List<BbNode> list) {
    final sb = StringBuffer();
    for (final n in list) {
      if (n is BbText) {
        sb.write(n.text);
      } else if (n is BbTag) {
        sb.write(_plainOf(n.children));
      }
    }
    return sb.toString();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final widgets = <Widget>[];
    final buf = StringBuffer();

    void flush() {
      final t = buf.toString().trim();
      buf.clear();
      if (t.isNotEmpty) {
        widgets.add(SelectableText(t));
      }
    }

    for (final n in nodes) {
      if (n is BbText) {
        buf.write(n.text);
        continue;
      }
      if (n is! BbTag) continue;
      switch (n.name) {
        case 'quote':
          flush();
          widgets.add(
            Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                border: Border(left: BorderSide(color: cs.primary, width: 3)),
              ),
              child: _LiteBbView(n.children, session: session),
            ),
          );
        case 'code':
          flush();
          widgets.add(
            Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.all(8),
              color: cs.surfaceContainerHighest,
              child: SelectableText(
                _plainOf(n.children).trim(),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          );
        case 'spoiler':
          flush();
          widgets.add(
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text(
                (n.arg == null || n.arg!.isEmpty) ? 'Спойлер' : n.arg!,
                style: const TextStyle(fontSize: 13),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _LiteBbView(n.children, session: session),
                ),
              ],
            ),
          );
        case 'img':
          flush();
          final raw = _plainOf(n.children).trim();
          final url = siteImageUrl(raw) ?? raw;
          if (url.startsWith('http')) {
            widgets.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Image.network(
                  url,
                  cacheWidth: 720,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Text('[изображение: $url]'),
                ),
              ),
            );
          }
        case 'url':
          flush();
          final href = (n.arg ?? _plainOf(n.children)).trim();
          final label = _plainOf(n.children).trim();
          widgets.add(
            InkWell(
              onTap: () {
                final parsed = classifyLink(href);
                if (parsed.kind == LinkKind.topic ||
                    parsed.kind == LinkKind.post) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => _LiteTopicPage(
                            session: session,
                            topicId:
                                parsed.kind == LinkKind.post
                                    ? parsed.topicId
                                    : parsed.id,
                            postId:
                                parsed.kind == LinkKind.post ? parsed.id : null,
                            title: label.isEmpty ? 'Тема' : label,
                          ),
                    ),
                  );
                } else if (parsed.kind == LinkKind.forum && parsed.id > 0) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => _LiteForumPage(
                            session: session,
                            id: parsed.id,
                            title: label.isEmpty ? 'Раздел' : label,
                          ),
                    ),
                  );
                } else if (parsed.kind == LinkKind.news && parsed.id > 0) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => _LiteArticlePage(
                            session: session,
                            id: parsed.id,
                            title: label.isEmpty ? 'Новость' : label,
                          ),
                    ),
                  );
                } else {
                  final u = Uri.tryParse(parsed.url);
                  if (u != null) {
                    launchUrl(u, mode: LaunchMode.externalApplication);
                  }
                }
              },
              child: Text(
                label.isEmpty ? href : label,
                style: TextStyle(
                  color: cs.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          );
        default:
          buf.write(_plainOf(n.children));
      }
    }
    flush();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }
}

class _LiteError extends StatelessWidget {
  const _LiteError({required this.error, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$error', textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Повторить'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
