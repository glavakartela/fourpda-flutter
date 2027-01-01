import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'common.dart';
import 'theme_engine.dart';

enum AppNotificationKind { qms, mention, favorite, system }

class AppNotification {
  AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.time,
    this.dialogId,
    this.dialogTitle,
    this.topicId,
    this.postId,
    this.url,
    this.read = false,
  });

  final String id;
  final AppNotificationKind kind;
  final String title;
  final String body;
  final DateTime time;
  final int? dialogId;
  final String? dialogTitle;
  final int? topicId;
  final int? postId;
  final String? url;
  bool read;
}

/// Центр уведомлений: подписка на события сокета (`ea ["u<id>"]`),
/// периодический опрос QMS, упоминаний и обновлений в избранном,
/// плюс системные уведомления ОС (Android/Linux/macOS/Windows).
class NotificationCenter extends ChangeNotifier {
  NotificationCenter._();
  static final NotificationCenter instance = NotificationCenter._();

  static const MethodChannel _androidChannel = MethodChannel(
    'com.glavakartela.fourpda/notifications',
  );

  final List<AppNotification> _items = [];
  final StreamController<AppNotification> _incoming =
      StreamController<AppNotification>.broadcast();

  Stream<AppNotification> get onNewNotification => _incoming.stream;
  List<AppNotification> get items => List.unmodifiable(_items);

  int _unreadQms = 0;
  int _unreadFavorites = 0;
  int _unreadMentions = 0;

  int get unreadQms => _unreadQms;
  int get unreadFavorites => _unreadFavorites;
  int get unreadMentions => _unreadMentions;
  int get unreadInbox => _items.where((e) => !e.read).length;

  Session? _session;
  Timer? _timer;
  StreamSubscription<List<Object>>? _unsolicitedSub;
  bool _checking = false;
  bool _baselineDone = false;

  final Map<int, int> _lastQmsTime = {};
  final Set<String> _knownMentionKeys = {};
  final Map<int, int> _lastProtoFavTime = {};
  final Map<int, String> _knownWebFavSig = {};
  final Set<int> _notifiedFavTopics = {};

  void attach(Session? session) {
    detach();
    if (session == null || !session.authenticated) return;
    _session = session;
    _baselineDone = false;
    _lastQmsTime.clear();
    _knownMentionKeys.clear();
    _lastProtoFavTime.clear();
    _knownWebFavSig.clear();
    _notifiedFavTopics.clear();

    final uid = session.memberId;
    if (uid != null && uid > 0) {
      session.client.subscribeUserEvents(uid).catchError((_) {});
    }
    _unsolicitedSub = session.client.unsolicited.listen((_) {
      // Серверное событие (id=0 / "ev"): сразу обновляем состояние.
      checkNow();
    });
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => checkNow());
    checkNow();
  }

  void detach() {
    _timer?.cancel();
    _timer = null;
    _unsolicitedSub?.cancel();
    _unsolicitedSub = null;
    _session = null;
    _unreadQms = 0;
    _unreadFavorites = 0;
    _unreadMentions = 0;
    notifyListeners();
  }

  void markAllRead() {
    for (final n in _items) {
      n.read = true;
    }
    notifyListeners();
  }

  void markRead(String id) {
    for (final n in _items) {
      if (n.id == id) n.read = true;
    }
    notifyListeners();
  }

  Future<void> checkNow() async {
    final s = _session;
    if (s == null || !s.authenticated || !s.client.isOpen || _checking) return;
    _checking = true;
    _notifiedFavTopics.clear();
    try {
      await _checkQms(s);
      final protoFavUnread = await _checkProtocolFavorites(s);
      await _checkProtocolMentions(s);
      int? webFavUnread;
      if (s.web != null) {
        final results = await Future.wait<int?>([
          _checkMentions(s.web!),
          _checkFavorites(s.web!),
        ]);
        webFavUnread = results[1];
      }
      if (protoFavUnread != null || webFavUnread != null) {
        _unreadFavorites =
            (protoFavUnread ?? 0) > (webFavUnread ?? 0)
                ? (protoFavUnread ?? 0)
                : (webFavUnread ?? 0);
      }
      _baselineDone = true;
      notifyListeners();
    } catch (_) {
      // временная ошибка сети не прерывает цикл уведомлений
    } finally {
      _checking = false;
    }
  }

  Future<int?> _checkProtocolFavorites(Session s) async {
    try {
      final favs = await s.client.memberFavorites();
      var unread = 0;
      for (final f in favs) {
        if (f.unread) unread++;
        if (f.topicId <= 0 || f.lastTime <= 0) continue;
        final prev = _lastProtoFavTime[f.topicId];
        if (prev == null) {
          _lastProtoFavTime[f.topicId] = f.lastTime;
          continue;
        }
        // Срабатываем ТОЛЬКО при строго более новом времени последнего поста.
        if (f.lastTime > prev) {
          _lastProtoFavTime[f.topicId] = f.lastTime;
          if (f.unread && _baselineDone && _notifiedFavTopics.add(f.topicId)) {
            _emit(
              AppNotification(
                id: 'pfav_${f.topicId}_${f.lastTime}',
                kind: AppNotificationKind.favorite,
                title: 'Обновление в избранном',
                body:
                    f.lastAuthor.isNotEmpty
                        ? '${f.title} (${f.lastAuthor})'
                        : f.title,
                time: DateTime.now(),
                topicId: f.topicId,
              ),
            );
          }
        }
      }
      return unread;
    } catch (_) {
      return null;
    }
  }

  Future<void> _checkProtocolMentions(Session s) async {
    try {
      final list = await s.client.memberMentions();
      for (final m in list) {
        final key = 'mn:${m.topicId}:${m.postId}:${m.time}';
        final isNew = _knownMentionKeys.add(key);
        if (isNew && _baselineDone) {
          _emit(
            AppNotification(
              id: 'pmention_$key',
              kind: AppNotificationKind.mention,
              title: 'Вас упомянули на форуме',
              body: m.author.isNotEmpty ? '${m.author}: ${m.title}' : m.title,
              time: DateTime.now(),
              topicId: m.topicId > 0 ? m.topicId : null,
              postId: m.postId > 0 ? m.postId : null,
            ),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _checkQms(Session s) async {
    try {
      final contacts = await s.client.qmsContacts();
      var unreadCount = 0;
      for (final c in contacts) {
        if (c.unread > 0) unreadCount += c.unread;
        final prev = _lastQmsTime[c.memberId];
        if (prev == null) {
          _lastQmsTime[c.memberId] = c.lastMessageTime;
          continue;
        }
        if (c.lastMessageTime > prev) {
          _lastQmsTime[c.memberId] = c.lastMessageTime;
          if (_baselineDone) {
            final isSys = c.isSystem;
            final dialog = c.dialogs.isNotEmpty ? c.dialogs.first : null;
            _emit(
              AppNotification(
                id: 'qms_${c.memberId}_${c.lastMessageTime}',
                kind:
                    isSys
                        ? AppNotificationKind.system
                        : AppNotificationKind.qms,
                title: isSys ? 'Оповещение 4PDA' : 'Новое сообщение QMS',
                body:
                    isSys
                        ? (dialog?.title ?? 'Новое системное событие 4PDA')
                        : 'Сообщение от ${c.nick}',
                time: DateTime.now(),
                dialogId: dialog?.id,
                dialogTitle: dialog?.title ?? c.nick,
              ),
            );
          }
        }
      }
      _unreadQms = unreadCount;
    } catch (_) {}
  }

  Future<int?> _checkMentions(WebSession web) async {
    try {
      final page = await fetchWebMentions(web);
      if (!page.loggedIn) return null;
      var unread = 0;
      for (final m in page.items) {
        if (m.unread) unread++;
        final key = '${m.topicId}:${m.postId}:${m.url}';
        final isNew = _knownMentionKeys.add(key);
        if (isNew && _baselineDone) {
          _emit(
            AppNotification(
              id: 'mention_$key',
              kind: AppNotificationKind.mention,
              title: 'Вас упомянули на форуме',
              body:
                  m.authorNick.isNotEmpty
                      ? '${m.authorNick} в теме «${m.title}»'
                      : m.title,
              time: DateTime.now(),
              topicId: m.topicId > 0 ? m.topicId : null,
              postId: m.postId > 0 ? m.postId : null,
              url: m.url,
            ),
          );
        }
      }
      _unreadMentions = unread;
      return unread;
    } catch (_) {
      return null;
    }
  }

  /// Нормализует строку времени последнего поста из веб-избранного, убирая
  /// относительные «Сегодня» / «Вчера», чтобы переход через полночь не вызывал
  /// ложное уведомление о «новом» сообщении.
  String _stableWebTime(String raw) {
    final m = RegExp(r'(\d{2}:\d{2})').firstMatch(raw);
    return m?.group(1) ?? raw.trim();
  }

  Future<int?> _checkFavorites(WebSession web) async {
    try {
      final page = await fetchWebFavorites(web);
      if (!page.loggedIn) return null;
      var unread = 0;
      for (final f in page.items) {
        if (f.unread) unread++;
        if (f.topicId <= 0) continue;
        // Если тема уже отслеживается через точный протокольный timestamp (`mf`),
        // веб-опрос не дублирует и не перезаписывает её сигнатуру.
        if (_lastProtoFavTime.containsKey(f.topicId)) continue;
        final stableTime = _stableWebTime(f.lastTime);
        if (stableTime.isEmpty && f.lastAuthor.isEmpty) continue;
        final sig = '$stableTime|${f.lastAuthor}';
        final prev = _knownWebFavSig[f.topicId];
        _knownWebFavSig[f.topicId] = sig;
        if (prev != null &&
            prev != sig &&
            f.unread &&
            _baselineDone &&
            _notifiedFavTopics.add(f.topicId)) {
          _emit(
            AppNotification(
              id: 'fav_${f.topicId}_${DateTime.now().millisecondsSinceEpoch}',
              kind: AppNotificationKind.favorite,
              title: 'Обновление в избранном',
              body:
                  f.lastAuthor.isNotEmpty
                      ? '${f.title} (${f.lastAuthor})'
                      : f.title,
              time: DateTime.now(),
              topicId: f.topicId,
            ),
          );
        }
      }
      return unread;
    } catch (_) {
      return null;
    }
  }

  void _emit(AppNotification n) {
    if (_items.any((x) => x.id == n.id)) return;
    _items.insert(0, n);
    if (_items.length > 50) _items.removeLast();
    if (!_incoming.isClosed) _incoming.add(n);
    _dispatchOsNotification(n.title, n.body);
    notifyListeners();
  }

  Future<void> _dispatchOsNotification(String title, String body) async {
    try {
      if (Platform.isAndroid) {
        await _androidChannel.invokeMethod<void>('show', {
          'title': title,
          'body': body,
        });
      } else if (Platform.isLinux) {
        await Process.run('notify-send', ['-a', '4PDA', title, body]);
      } else if (Platform.isMacOS) {
        final escTitle = title.replaceAll('"', '\\"');
        final escBody = body.replaceAll('"', '\\"');
        await Process.run('osascript', [
          '-e',
          'display notification "$escBody" with title "$escTitle"',
        ]);
      } else if (Platform.isWindows) {
        final t = title.replaceAll("'", "''");
        final b = body.replaceAll("'", "''");
        final ps =
            "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null;"
            "\$xml = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02);"
            "\$nodes = \$xml.GetElementsByTagName('text');"
            "\$nodes.Item(0).AppendChild(\$xml.CreateTextNode('$t')) > \$null;"
            "\$nodes.Item(1).AppendChild(\$xml.CreateTextNode('$b')) > \$null;"
            "\$toast = [Windows.UI.Notifications.ToastNotification]::new(\$xml);"
            "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('4PDA').Show(\$toast);";
        await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          ps,
        ]);
      }
    } catch (_) {
      // Если системный демон уведомлений недоступен, остаётся внутриприложенческий баннер.
    }
  }
}

/// Экран всех входящих уведомлений (QMS, упоминания, обновления избранного).
class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key, required this.onOpenNotification});
  final void Function(BuildContext context, AppNotification n)
  onOpenNotification;

  IconData _icon(AppNotificationKind kind) => switch (kind) {
    AppNotificationKind.qms => Icons.mail_outline,
    AppNotificationKind.mention => Icons.alternate_email,
    AppNotificationKind.favorite => Icons.star_outline,
    AppNotificationKind.system => Icons.notifications_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ThemedAppBar(
        title: const Text('Уведомления'),
        actions: [
          IconButton(
            tooltip: 'Проверить сейчас',
            icon: const Icon(Icons.refresh),
            onPressed: NotificationCenter.instance.checkNow,
          ),
          IconButton(
            tooltip: 'Отметить все прочитанными',
            icon: const Icon(Icons.done_all),
            onPressed: NotificationCenter.instance.markAllRead,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: NotificationCenter.instance,
        builder: (context, _) {
          final items = NotificationCenter.instance.items;
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Новых уведомлений пока нет.\n'
                  'Когда вам напишут в QMS, упомянут в теме или обновятся избранные темы, уведомление появится здесь.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final n = items[i];
              final ts = n.time.millisecondsSinceEpoch ~/ 1000;
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      n.read
                          ? null
                          : Theme.of(context).colorScheme.primaryContainer,
                  child: Icon(_icon(n.kind)),
                ),
                title: Text(
                  n.title,
                  style:
                      n.read
                          ? null
                          : const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('${n.body}\n${fmtAgo(ts)}'),
                isThreeLine: true,
                onTap: () {
                  NotificationCenter.instance.markRead(n.id);
                  onOpenNotification(context, n);
                },
              );
            },
          );
        },
      ),
    );
  }
}
