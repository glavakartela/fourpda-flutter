import 'client.dart';
import 'topic_web.dart' show isShortImageName, siteImageUrl;

int _i(List<Object> l, int i) => i < l.length && l[i] is int ? l[i] as int : 0;
String _s(List<Object> l, int i) =>
    i < l.length && l[i] is String ? l[i] as String : '';
List<Object> _l(List<Object> l, int i) =>
    i < l.length && l[i] is List ? (l[i] as List).cast<Object>() : const [];

final RegExp _imageExtRe = RegExp(
  r'\.(?:jpe?g|png|gif|webp|bmp|heic|svg)(?:$|\?)',
  caseSensitive: false,
);

/// QMS models matching `ql` and `qt` responses. Timestamps are UTC Unix seconds.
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
    unread: _i(l, 5),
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
    lastActivity: _i(l, 4),
    lastMessageTime: _i(l, 5),
    unread: _i(l, 6),
    dialogs: [
      for (final d in _l(l, 7))
        if (d is List) QmsDialogSummary.fromList(d.cast<Object>()),
    ],
  );

  final int memberId, group, lastActivity, lastMessageTime, unread;
  final String nick, avatarUrl;

  /// System contact (id 0) delivering account notifications.
  bool get isSystem => memberId == 0;

  /// Usually empty in `ql []`; populated by `ql [memberId]`.
  final List<QmsDialogSummary> dialogs;
}

class QmsAttachment {
  const QmsAttachment(this.raw);
  factory QmsAttachment.fromList(List<Object> l) => QmsAttachment(l);

  /// Field layout: `[id, kind, name, size, preview_or_url, width, height]`.
  final List<Object> raw;
  int get id => _i(raw, 0);
  int get kind => _i(raw, 1);
  String get name => _s(raw, 2);
  int get size => _i(raw, 3);
  int get width => _i(raw, 5);
  int get height => _i(raw, 6);

  /// Preview image token or URL extracted from attachment fields.
  String? get imageName {
    // Check fields other than filename first (typically index 4).
    for (var i = 0; i < raw.length; i++) {
      if (i == 2) continue;
      final v = raw[i];
      if (v is! String) continue;
      final t = v.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('http://') ||
          t.startsWith('https://') ||
          t.startsWith('//') ||
          t.startsWith('/')) {
        return t;
      }
      if (isShortImageName(t)) return t;
    }
    if (isShortImageName(name)) return name.trim();
    return null;
  }

  /// Full preview URL if present in the response fields.
  String? get previewUrl {
    final token = imageName;
    return token == null ? null : siteImageUrl(token);
  }

  /// Direct 4PDA attachment download URL.
  String? get downloadUrl {
    if (id > 0) {
      final safeName = Uri.encodeComponent(name.isEmpty ? 'file' : name);
      return 'https://4pda.to/forum/dl/post/$id/$safeName';
    }
    return previewUrl;
  }

  /// Whether this attachment is an image (by extension, dimensions, or preview).
  bool get isImage =>
      previewUrl != null ||
      _imageExtRe.hasMatch(name) ||
      (width > 0 && height > 0);

  /// Best URL to display the image (preview or download fallback).
  String? get imageUrl => previewUrl ?? (isImage ? downloadUrl : null);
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

/// QMS read API.
extension QmsApi on FourpdaClient {
  /// Recent QMS contacts (up to ~20).
  Future<List<QmsContact>> qmsContacts() async {
    final b = _ok(await call('ql'), 'ql');
    return [
      for (final c in _l(b, 0))
        if (c is List) QmsContact.fromList(c.cast<Object>()),
    ];
  }

  /// Dialogs for a single contact.
  Future<List<QmsDialogSummary>> qmsDialogs(int contactId) async {
    final b = _ok(await call('ql', [contactId]), 'ql');
    final rows = _l(b, 0);
    if (rows.isEmpty || rows.first is! List) return const [];
    return QmsContact.fromList((rows.first as List).cast<Object>()).dialogs;
  }

  /// Last [last] messages of a dialog ordered by ascending id (`qt [id, 0, -last]`).
  Future<QmsThread> qmsThread(int dialogId, {int last = 60}) async {
    final b = _ok(await call('qt', [dialogId, 0, -last]), 'qt');
    return QmsThread.fromBody(b);
  }
}
