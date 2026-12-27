import 'client.dart';
import 'topic_web.dart' show htmlUnescape;

/// Модели и вызовы для новостей, форума, объявлений и профиля.
/// Раскладка полей сверена с фикстурами `test/fixtures/server_messages.json`
/// (реальные ответы `sl`, `fs`, `fi`, `fn`) и с `docs/PROTOCOL.md`.
/// Поля с пометкой «?» читаются, но их смысл не доказан.

int _i(List<Object> l, int i) => i < l.length && l[i] is int ? l[i] as int : 0;
String _s(List<Object> l, int i) =>
    i < l.length && l[i] is String ? l[i] as String : '';
String _sh(List<Object> l, int i) => htmlUnescape(_s(l, i));
List<Object> _l(List<Object> l, int i) =>
    i < l.length && l[i] is List ? (l[i] as List).cast<Object>() : const [];
Iterable<List<Object>> _rows(List<Object> l, int i) sync* {
  for (final r in _l(l, i)) {
    if (r is List) yield r.cast<Object>();
  }
}

List<Object> _ok(Response r, String what) {
  if (!r.ok) {
    final hint = switch (r.status) {
      2 => 'объект не найден или неверный запрос',
      3 => 'нет доступа к разделу или действию',
      4 => 'требуется дополнительная проверка',
      _ => 'статус ${r.status}',
    };
    throw ProtocolException('$what: $hint');
  }
  return r.body;
}

// ------------------------------------------------------------------ новости

class NewsTag {
  const NewsTag(this.id, this.name);
  final int id;
  final String name;
}

class NewsItem {
  const NewsItem({
    required this.id,
    required this.time,
    required this.flags,
    required this.authorId,
    required this.author,
    this.commentsCount = 0,
    required this.imageUrl,
    required this.title,
    required this.lead,
    required this.tags,
  });

  /// 13 полей: `[id, ts, 0, [], флаги, author_id, автор, число_комментариев,
  /// image_url, заголовок, лид, [], теги]`.
  factory NewsItem.fromList(List<Object> l) => NewsItem(
    id: _i(l, 0),
    time: _i(l, 1),
    flags: _i(l, 4),
    authorId: _i(l, 5),
    author: _sh(l, 6),
    commentsCount: _i(l, 7),
    imageUrl: _s(l, 8),
    title: _sh(l, 9),
    lead: _sh(l, 10),
    tags: [for (final t in _rows(l, 12)) NewsTag(_i(t, 0), _sh(t, 1))],
  );

  final int id, time, flags, authorId, commentsCount;
  final String author, imageUrl, title, lead;
  final List<NewsTag> tags;

  /// Теги с префиксом `!!` служебные (`!!red`, `!!игры`): для показа
  /// людям отфильтровываем.
  List<NewsTag> get visibleTags => [
    for (final t in tags)
      if (!t.name.startsWith('!!')) t,
  ];
}

class NewsListPage {
  const NewsListPage(this.total, this.items);
  final int total;
  final List<NewsItem> items;
}

class NewsImage {
  const NewsImage(this.url, this.width, this.height);
  final String url;
  final int width, height;
}

/// Комментарий к новости из поля `#13` ответа `sa`.
///
/// Раскладка (9 полей): `[id, ts, flags, author_id, автор, parent_id, текст,
/// карма, avatar_url]`. Флаги: бит `2` = удалён, бит `32` = отредактирован.
class NewsComment {
  const NewsComment({
    required this.id,
    required this.time,
    required this.flags,
    required this.authorId,
    required this.author,
    required this.parentId,
    required this.text,
    required this.karma,
    required this.avatarUrl,
  });

  factory NewsComment.fromList(List<Object> l) => NewsComment(
    id: _i(l, 0),
    time: _i(l, 1),
    flags: _i(l, 2),
    authorId: _i(l, 3),
    author: _s(l, 4),
    parentId: _i(l, 5),
    text: _s(l, 6),
    karma: _i(l, 7),
    avatarUrl: _s(l, 8),
  );

  final int id, time, flags, authorId, parentId, karma;
  final String author, text, avatarUrl;

  /// Комментарий удалён (на сайте либо скрыт, либо показан заглушкой).
  bool get isDeleted => (flags & 2) != 0;

  /// Комментарий был отредактирован автором.
  bool get isEdited => (flags & 32) != 0;

  /// Текст с подставленными HTML-сущностями (например, эмодзи `&#128514;`)
  /// и нормализованными переводами строк.
  String get decodedText =>
      htmlUnescape(text).replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
}

/// Узел дерева комментариев к новости.
class NewsCommentNode {
  const NewsCommentNode(this.comment, this.replies);
  final NewsComment comment;
  final List<NewsCommentNode> replies;

  /// Сколько всего видимых (не удалённых) комментариев в этом поддереве.
  int get visibleSubtreeCount {
    var total = comment.isDeleted ? 0 : 1;
    for (final r in replies) {
      total += r.visibleSubtreeCount;
    }
    return total;
  }
}

/// Строит дерево комментариев по `parentId`.
///
/// Удалённые комментарии без видимых ответов отбрасываются; если у удалённого
/// комментария есть живые ответы, он сохраняется как заглушка, чтобы не
/// разрывать ветку обсуждения.
List<NewsCommentNode> buildCommentTree(List<NewsComment> flat) {
  final byId = <int, NewsComment>{for (final c in flat) c.id: c};
  final children = <int, List<NewsComment>>{};
  final roots = <NewsComment>[];

  for (final c in flat) {
    if (c.parentId > 0 && c.parentId != c.id && byId.containsKey(c.parentId)) {
      (children[c.parentId] ??= []).add(c);
    } else {
      roots.add(c);
    }
  }

  NewsCommentNode? build(NewsComment c, Set<int> visited) {
    if (!visited.add(c.id)) return null;
    final kids = <NewsCommentNode>[];
    for (final child in children[c.id] ?? const <NewsComment>[]) {
      final node = build(child, visited);
      if (node != null) kids.add(node);
    }
    if (c.isDeleted && kids.isEmpty) return null;
    return NewsCommentNode(c, kids);
  }

  final out = <NewsCommentNode>[];
  final visited = <int>{};
  for (final r in roots) {
    final node = build(r, visited);
    if (node != null) out.add(node);
  }
  return out;
}

class NewsArticle {
  const NewsArticle({
    required this.id,
    required this.time,
    required this.authorId,
    required this.author,
    this.commentsCount = 0,
    required this.imageUrl,
    required this.title,
    required this.text,
    required this.images,
    required this.tags,
    this.comments = const [],
  });

  /// Тот же порядок полей, что у `sl`, но `#10` = полный текст BBCode,
  /// `#11` = картинки `[[1, url, w, h, "", ""]]`, `#13` = комментарии.
  factory NewsArticle.fromBody(List<Object> b) => NewsArticle(
    id: _i(b, 0),
    time: _i(b, 1),
    authorId: _i(b, 5),
    author: _sh(b, 6),
    commentsCount: _i(b, 7),
    imageUrl: _s(b, 8),
    title: _sh(b, 9),
    text: _s(b, 10),
    images: [
      for (final r in _rows(b, 11)) NewsImage(_s(r, 1), _i(r, 2), _i(r, 3)),
    ],
    tags: [for (final t in _rows(b, 12)) NewsTag(_i(t, 0), _sh(t, 1))],
    comments: [for (final c in _rows(b, 13)) NewsComment.fromList(c)],
  );

  final int id, time, authorId, commentsCount;
  final String author, imageUrl, title, text;
  final List<NewsImage> images;
  final List<NewsTag> tags;
  final List<NewsComment> comments;

  /// Дерево комментариев с отфильтрованными пустыми удалёнными ветками.
  List<NewsCommentNode> get commentTree => buildCommentTree(comments);
}

// -------------------------------------------------------------------- форум

class ForumIndexEntry {
  const ForumIndexEntry(this.id, this.name, this.flags, this.link);
  final int id, flags;
  final String name;

  /// У «редиректов» есть четвёртое поле (ссылка).
  final String link;

  /// Гипотеза [?]: запись с флагами ровно 16 это заголовок группы
  /// («Android», «Административный»), остальные это сами разделы.
  bool get isHeader => flags == 16;
}

class Crumb {
  const Crumb(this.id, this.name);
  final int id;
  final String name;
}

class AnnouncementRef {
  const AnnouncementRef(this.id, this.title);
  final int id;
  final String title;
}

class SubforumRef {
  const SubforumRef(this.id, this.name, this.flags);
  final int id, flags;
  final String name;
}

class TopicRow {
  const TopicRow({
    required this.id,
    required this.title,
    required this.description,
    required this.flags,
    required this.replies,
    required this.lastTime,
    required this.lastAuthorId,
    required this.lastAuthor,
  });

  /// `[topic_id, название, описание, флаги, ? (похоже на число ответов),
  /// ts последнего поста, id последнего автора, ник]`.
  factory TopicRow.fromList(List<Object> l) => TopicRow(
    id: _i(l, 0),
    title: _sh(l, 1),
    description: _sh(l, 2),
    flags: _i(l, 3), // ?
    replies: _i(l, 4), // ?
    lastTime: _i(l, 5),
    lastAuthorId: _i(l, 6),
    lastAuthor: _sh(l, 7),
  );

  final int id, flags, replies, lastTime, lastAuthorId;
  final String title, description, lastAuthor;
}

class ForumPageData {
  const ForumPageData({
    required this.crumbs,
    required this.id,
    required this.title,
    required this.flags,
    required this.description,
    required this.announcements,
    required this.subforums,
    required this.totalTopics,
    required this.topics,
    required this.offset,
  });

  factory ForumPageData.fromBody(List<Object> b, {int offset = 0}) =>
      ForumPageData(
        crumbs: [for (final c in _rows(b, 0)) Crumb(_i(c, 1), _sh(c, 2))],
        id: _i(b, 1),
        title: _sh(b, 2),
        flags: _i(b, 3),
        description: _s(b, 4),
        announcements: [
          for (final a in _rows(b, 5)) AnnouncementRef(_i(a, 0), _sh(a, 1)),
        ],
        subforums: [
          for (final s in _rows(b, 6))
            SubforumRef(_i(s, 0), _sh(s, 1), _i(s, 2)),
        ],
        totalTopics: _i(b, 7),
        topics: [for (final t in _rows(b, 8)) TopicRow.fromList(t)],
        offset: offset,
      );

  final List<Crumb> crumbs;
  final int id, flags, totalTopics, offset;
  final String title, description;
  final List<AnnouncementRef> announcements;
  final List<SubforumRef> subforums;
  final List<TopicRow> topics;

  bool get hasMore => offset + topics.length < totalTopics;
}

class Announcement {
  const Announcement(this.title, this.text);
  final String title, text;
}

// ------------------------------------------------------------------ профиль

/// Ответ `ms`: `[member_id, ник, 8, 233, avatar_url, 20, 30, 0,0,0,0,0,0,
/// [], 0, 0]`. Смысл чисел не установлен, поэтому они отдаются как есть:
/// интерфейс показывает их под «неопознанными полями».
class ProfileSummary {
  const ProfileSummary({
    required this.memberId,
    required this.nick,
    required this.avatarUrl,
    required this.raw,
  });

  factory ProfileSummary.fromBody(List<Object> b) => ProfileSummary(
    memberId: _i(b, 0),
    nick: _s(b, 1),
    avatarUrl: _s(b, 4),
    raw: b,
  );

  final int memberId;
  final String nick, avatarUrl;
  final List<Object> raw;

  /// Число постов на форуме. Подтверждено сверкой с сайтом (235 = 235):
  /// поле `#3`.
  int get forumPosts => _i(raw, 3);

  /// Числовые поля, смысл которых не установлен (без id и числа постов).
  Map<int, int> get unknownNumbers => {
    for (var k = 0; k < raw.length; k++)
      if (raw[k] is int && k != 0 && k != 3) k: raw[k] as int,
  };
}

// --------------------------------------------------------------------- API

extension ContentApi on FourpdaClient {
  /// Новости: `sl [offset, limit, category (-1 = все), 0]`.
  Future<NewsListPage> newsList({
    int offset = 0,
    int limit = 30,
    int category = -1,
  }) async {
    final b = _ok(await call('sl', [offset, limit, category, 0]), 'sl');
    return NewsListPage(_i(b, 0), [
      for (final r in _rows(b, 1)) NewsItem.fromList(r),
    ]);
  }

  /// Полная новость: `sa [id]`.
  Future<NewsArticle> newsArticle(int id) async =>
      NewsArticle.fromBody(_ok(await call('sa', [id]), 'sa'));

  /// Плоский список разделов: `fi []`.
  Future<List<ForumIndexEntry>> forumIndex() async {
    final b = _ok(await call('fi'), 'fi');
    return [
      for (final r in _rows(b, 0))
        ForumIndexEntry(_i(r, 0), _sh(r, 1), _i(r, 2), _s(r, 3)),
    ];
  }

  /// Раздел: подразделы, объявления и страница тем: `fs [id, offset, limit]`.
  Future<ForumPageData> forumPage(
    int id, {
    int offset = 0,
    int limit = 30,
  }) async => ForumPageData.fromBody(
    _ok(await call('fs', [id, offset, limit]), 'fs'),
    offset: offset,
  );

  /// Объявление раздела: `fn [id]` -> `[название, BBCode]`.
  Future<Announcement> announcement(int id) async {
    final b = _ok(await call('fn', [id]), 'fn');
    return Announcement(_sh(b, 0), _s(b, 1));
  }

  /// Свой профиль: `ms []`.
  Future<ProfileSummary> profileSummary() async =>
      ProfileSummary.fromBody(_ok(await call('ms'), 'ms'));

  /// Подписка на канал событий пользователя: `ea ["u<memberId>"]`.
  Future<void> subscribeUserEvents(int memberId) async {
    await call('ea', ['u$memberId']);
  }

  /// Закладки/избранные ссылки из синхронизации: `mb [sinceTs, []]`.
  Future<List<ServerBookmark>> serverBookmarks({int sinceTs = 0}) async {
    final b = _ok(await call('mb', [sinceTs, <Object>[]]), 'mb');
    final out = <ServerBookmark>[];
    for (final row in _rows(b, 2)) {
      final title = _s(row, 6);
      final url = _s(row, 7);
      if (title.isNotEmpty && url.isNotEmpty) {
        out.add(ServerBookmark(id: _i(row, 0), title: title, url: url));
      }
    }
    return out;
  }

  /// Избранные темы аккаунта напрямую по протоколу: `mf [offset, limit]`.
  /// Работает без веб-куки (в отличие от `act=fav`).
  Future<List<ProtocolFavorite>> memberFavorites({
    int offset = 0,
    int limit = 100,
  }) async {
    final b = _ok(await call('mf', [offset, limit]), 'mf');
    final rows = _rows(b, 1).toList();
    final out = <ProtocolFavorite>[];
    for (final r in rows) {
      final fav = ProtocolFavorite.tryFromList(r);
      if (fav != null) out.add(fav);
    }
    return out;
  }

  /// Упоминания аккаунта по протоколу: `mn [sinceTs, 0, 0]`.
  Future<List<ProtocolMention>> memberMentions({int sinceTs = 0}) async {
    final b = _ok(await call('mn', [sinceTs, 0, 0]), 'mn');
    final out = <ProtocolMention>[];
    for (final r in _rows(b, 4)) {
      final m = ProtocolMention.tryFromList(r);
      if (m != null) out.add(m);
    }
    return out;
  }
}

/// Закладка из протокольной синхронизации `mb`.
class ServerBookmark {
  const ServerBookmark({
    required this.id,
    required this.title,
    required this.url,
  });
  final int id;
  final String title;
  final String url;
}

/// Избранная тема из протокольного ответа `mf`.
class ProtocolFavorite {
  const ProtocolFavorite({
    required this.topicId,
    required this.title,
    required this.description,
    required this.lastAuthor,
    required this.lastTime,
    required this.unread,
    required this.pinned,
  });

  final int topicId, lastTime;
  final String title, description, lastAuthor;
  final bool unread, pinned;

  static ProtocolFavorite? tryFromList(List<Object> r) {
    if (r.length < 2) return null;
    // Вариант A (как TopicRow из `fs`): [topicId, title, desc, flags, replies, lastTs, lastAuthorId, lastAuthor]
    if (r[0] is int && r[1] is String && (r[1] as String).isNotEmpty) {
      final flags = _i(r, 3);
      return ProtocolFavorite(
        topicId: r[0] as int,
        title: r[1] as String,
        description: _s(r, 2),
        lastAuthor: _s(r, 7),
        lastTime: _i(r, 5),
        unread: (flags & 1) != 0,
        pinned: (flags & 2) != 0,
      );
    }
    // Вариант B: [favId, topicId, title, ...] — ищем id темы и заголовок.
    int topicId = 0;
    String title = '';
    String lastAuthor = '';
    int lastTime = 0;
    for (var i = 0; i < r.length; i++) {
      final v = r[i];
      if (v is int && topicId == 0 && v > 0 && v < 100000000) {
        // Если первых два числа — второе обычно topicId.
        topicId =
            (i == 0 && r.length > 1 && r[1] is int && (r[1] as int) > 0)
                ? r[1] as int
                : v;
      } else if (v is int && v >= 1000000000 && v <= 4000000000) {
        if (v > lastTime) lastTime = v;
      } else if (v is String && v.trim().isNotEmpty) {
        if (title.isEmpty) {
          title = v.trim();
        } else {
          lastAuthor = v.trim();
        }
      }
    }
    if (topicId <= 0 || title.isEmpty) return null;
    return ProtocolFavorite(
      topicId: topicId,
      title: title,
      description: '',
      lastAuthor: lastAuthor,
      lastTime: lastTime,
      unread: false,
      pinned: false,
    );
  }
}

/// Упоминание из протокольного ответа `mn`.
class ProtocolMention {
  const ProtocolMention({
    required this.topicId,
    required this.postId,
    required this.title,
    required this.author,
    required this.time,
  });

  final int topicId, postId, time;
  final String title, author;

  static ProtocolMention? tryFromList(List<Object> r) {
    if (r.isEmpty) return null;
    int topicId = 0, postId = 0, time = 0;
    final strings = <String>[];
    final smallInts = <int>[];
    for (final v in r) {
      if (v is int) {
        if (v >= 1000000000 && v <= 4000000000) {
          time = v;
        } else if (v > 0) {
          smallInts.add(v);
        }
      } else if (v is String && v.trim().isNotEmpty) {
        strings.add(v.trim());
      }
    }
    if (strings.isEmpty && smallInts.isEmpty) return null;
    if (smallInts.isNotEmpty) topicId = smallInts.first;
    if (smallInts.length >= 2) postId = smallInts[1];
    return ProtocolMention(
      topicId: topicId,
      postId: postId,
      title: strings.isNotEmpty ? strings.first : 'Упоминание',
      author: strings.length > 1 ? strings.last : '',
      time: time,
    );
  }
}
