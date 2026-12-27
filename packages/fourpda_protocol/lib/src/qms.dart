import 'client.dart';
import 'topic_web.dart' show isShortImageName;

int _i(List<Object> l, int i) => i < l.length && l[i] is int ? l[i] as int : 0;
String _s(List<Object> l, int i) =>
    i < l.length && l[i] is String ? l[i] as String : '';
List<Object> _l(List<Object> l, int i) =>
    i < l.length && l[i] is List ? (l[i] as List).cast<Object>() : const [];

/// Модели QMS: раскладка полей сверена с реальными ответами `ql` и `qt`
/// (типы, числа и согласованность между ними). Время: Unix-секунды UTC.
/// Поля с вопросом в комментарии: смысл по данным вероятен, но не доказан.
class QmsDialogSummary {
  const QmsDialogSummary({
    required this.id,
    required this.created,
    required this.lastMessageTime,
    required this.title,
    required this.messageCount,
    required this.unread,
    required this.lastMessageId,
  });

  factory QmsDialogSummary.fromList(List<Object> l) => QmsDialogSummary(
    id: _i(l, 0),
    created: _i(l, 1),
    lastMessageTime: _i(l, 2),
    title: _s(l, 3),
    messageCount: _i(l, 4),
    unread: _i(l, 5), // ?
    lastMessageId: _i(l, 6),
  );

  final int id, created, lastMessageTime, messageCount, unread, lastMessageId;
  final String title;
}

class QmsContact {
  const QmsContact({
    required this.memberId,
    required this.nick,
    required this.group,
    required this.avatarUrl,
    required this.lastActivity,
    required this.lastMessageTime,
    required this.unread,
    required this.dialogs,
  });

  factory QmsContact.fromList(List<Object> l) => QmsContact(
    memberId: _i(l, 0),
    nick: _s(l, 1),
    group: _i(l, 2),
    avatarUrl: _s(l, 3),
    lastActivity: _i(l, 4), // 0 = неизвестно
    lastMessageTime: _i(l, 5),
    unread: _i(l, 6), // ?
    dialogs: [
      for (final d in _l(l, 7))
        if (d is List) QmsDialogSummary.fromList(d.cast<Object>()),
    ],
  );

  final int memberId, group, lastActivity, lastMessageTime, unread;
  final String nick, avatarUrl;

  /// Системный контакт («Сообщения 4PDA», id 0): в его единственном диалоге
  /// «Оповещения» приходят события аккаунта (по настройкам приложения, в том
  /// числе репутация). Диалог лежит прямо в ответе `ql []`; читается тем же
  /// [QmsApi.qmsThread].
  bool get isSystem => memberId == 0;

  /// В `ql []` обычно пусто; заполняется ответом на `ql [memberId]`.
  final List<QmsDialogSummary> dialogs;
}

class QmsAttachment {
  const QmsAttachment(this.raw);
  factory QmsAttachment.fromList(List<Object> l) => QmsAttachment(l);

  /// Наблюдаемая раскладка: [id, ?, имя файла, размер, ?, ?, ?]
  final List<Object> raw;
  int get id => _i(raw, 0);
  String get name => _s(raw, 2);
  int get size => _i(raw, 3);

  /// Первое «короткое имя картинки» (`3fSV...jpg`) среди полей вложения.
  /// Полный адрес: `siteImageUrl(imageName)`. Если среди полей такого нет,
  /// вложение показывается файлом (раскладка остальных полей не снята).
  String? get imageName {
    for (final v in raw) {
      if (v is String && isShortImageName(v)) return v.trim();
    }
    return null;
  }
}

class QmsMessage {
  const QmsMessage({
    required this.id,
    required this.authorId,
    required this.time,
    required this.text,
    required this.attachments,
  });

  factory QmsMessage.fromList(List<Object> l) => QmsMessage(
    id: _i(l, 0),
    authorId: _i(l, 1),
    time: _i(l, 2),
    text: _s(l, 3), // BBCode
    attachments: [
      for (final a in _l(l, 4))
        if (a is List) QmsAttachment.fromList(a.cast<Object>()),
    ],
  );

  final int id, authorId, time;
  final String text;
  final List<QmsAttachment> attachments;
}

class QmsThread {
  const QmsThread({
    required this.dialogId,
    required this.created,
    required this.lastMessageTime,
    required this.title,
    required this.contactId,
    required this.contactNick,
    required this.totalMessages,
    required this.lastMessageId,
    required this.messages,
  });

  factory QmsThread.fromBody(List<Object> b) => QmsThread(
    dialogId: _i(b, 0),
    created: _i(b, 1),
    lastMessageTime: _i(b, 2),
    title: _s(b, 3),
    contactId: _i(b, 4),
    contactNick: _s(b, 5),
    totalMessages: _i(b, 9),
    lastMessageId: _i(b, 11),
    messages: [
      for (final m in _l(b, 13))
        if (m is List) QmsMessage.fromList(m.cast<Object>()),
    ],
  );

  final int dialogId, created, lastMessageTime, contactId;
  final int totalMessages, lastMessageId;
  final String title, contactNick;
  final List<QmsMessage> messages;
}

List<Object> _ok(Response r, String what) {
  if (!r.ok) throw ProtocolException('$what: статус ${r.status}');
  return r.body;
}

/// Чтение QMS. Отправка сообщений (`qp`) пока не реализована: нужна трасса.
extension QmsApi on FourpdaClient {
  /// Список контактов (до ~20 последних).
  Future<List<QmsContact>> qmsContacts() async {
    final b = _ok(await call('ql'), 'ql');
    return [
      for (final c in _l(b, 0))
        if (c is List) QmsContact.fromList(c.cast<Object>()),
    ];
  }

  /// Диалоги одного контакта.
  Future<List<QmsDialogSummary>> qmsDialogs(int contactId) async {
    final b = _ok(await call('ql', [contactId]), 'ql');
    final rows = _l(b, 0);
    if (rows.isEmpty || rows.first is! List) return const [];
    return QmsContact.fromList((rows.first as List).cast<Object>()).dialogs;
  }

  /// Последние [last] сообщений диалога, по возрастанию id
  /// (`qt [id, 0, -last]`).
  Future<QmsThread> qmsThread(int dialogId, {int last = 60}) async {
    final b = _ok(await call('qt', [dialogId, 0, -last]), 'qt');
    return QmsThread.fromBody(b);
  }
}
