import 'client.dart';
import 'topic_web.dart' show htmlUnescape;

/// Models and API calls for news, forums, announcements, and profiles.
/// Field layouts verified against `test/fixtures/server_messages.json`
/// (actual `sl`, `fs`, `fi`, `fn` responses) and `docs/PROTOCOL.md`.
/// Fields marked `?` are parsed, though their meaning is unverified.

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

// ------------------------------------------------------------------ news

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

  /// 13 fields: `[id, ts, 0, [], flags, author_id, author, comments_count,
  /// image_url, title, lead, [], tags]`.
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

  /// Internal tags prefixed with `!!` (e.g. `!!red`) are filtered out.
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

/// News comment from field `#13` of the `sa` response.
///
/// Layout (9 fields): `[id, ts, flags, author_id, author, parent_id, text,
/// karma, avatar_url]`. Flags: bit `2` = deleted, bit `32` = edited.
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

  /// Comment is deleted (hidden or shown as a placeholder on the site).
  bool get isDeleted => (flags & 2) != 0;

  /// Comment was edited by its author.
  bool get isEdited => (flags & 32) != 0;

  /// Text with decoded HTML entities (e.g. emoji `&#128514;`) and normalized newlines.
  String get decodedText =>
      htmlUnescape(text).replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
}

/// Node in the news comment tree.
class NewsCommentNode {
  const NewsCommentNode(this.comment, this.replies);
  final NewsComment comment;
  final List<NewsCommentNode> replies;

  /// Total number of visible (non-deleted) comments in this subtree.
  int get visibleSubtreeCount {
    var total = comment.isDeleted ? 0 : 1;
    for (final r in replies) {
      total += r.visibleSubtreeCount;
    }
    return total;
  }
}

/// Builds a comment tree by `parentId`.
///
/// Deleted comments without visible replies are dropped; deleted comments
/// with live replies are kept as placeholders to preserve the thread.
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

  /// Same field order as `sl`, with `#10` = full BBCode text,
  /// `#11` = images `[[1, url, w, h, "", ""]]`, `#13` = comments.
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

  /// Comment tree with empty deleted branches pruned.
  List<NewsCommentNode> get commentTree => buildCommentTree(comments);
}

// -------------------------------------------------------------------- forum

class ForumIndexEntry {
  const ForumIndexEntry(this.id, this.name, this.flags, this.link);
  final int id, flags;
  final String name;

  /// Redirect entries include a fourth field (target URL).
  final String link;

  /// Hypothesis [?]: entries with `flags == 16` are category headers;
  /// all other entries are forum sections.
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

  /// `[topic_id, title, description, flags, ? (likely reply count),
  /// last_post_ts, last_author_id, nick]`.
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

// ------------------------------------------------------------------ profile

/// `ms` response: `[member_id, nick, 8, 233, avatar_url, 20, 30, 0,0,0,0,0,0,
/// [], 0, 0]`. Unidentified numbers are exposed as raw values.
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

  /// Forum post count (field `#3`), verified against the website.
  int get forumPosts => _i(raw, 3);

  /// Numeric fields with unknown meaning (excluding id and post count).
  Map<int, int> get unknownNumbers => {
    for (var k = 0; k < raw.length; k++)
      if (raw[k] is int && k != 0 && k != 3) k: raw[k] as int,
  };
}

// --------------------------------------------------------------------- API

extension ContentApi on FourpdaClient {
  /// News feed: `sl [offset, limit, category (-1 = all), 0]`.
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

  /// Full news article: `sa [id]`.
  Future<NewsArticle> newsArticle(int id) async =>
      NewsArticle.fromBody(_ok(await call('sa', [id]), 'sa'));

  /// Flat forum section index: `fi []`.
  Future<List<ForumIndexEntry>> forumIndex() async {
    final b = _ok(await call('fi'), 'fi');
    return [
      for (final r in _rows(b, 0))
        ForumIndexEntry(_i(r, 0), _sh(r, 1), _i(r, 2), _s(r, 3)),
    ];
  }

  /// Forum page (subforums, announcements, topics): `fs [id, offset, limit]`.
  Future<ForumPageData> forumPage(
    int id, {
    int offset = 0,
    int limit = 30,
  }) async => ForumPageData.fromBody(
    _ok(await call('fs', [id, offset, limit]), 'fs'),
    offset: offset,
  );

  /// Forum announcement: `fn [id]` -> `[title, BBCode]`.
  Future<Announcement> announcement(int id) async {
    final b = _ok(await call('fn', [id]), 'fn');
    return Announcement(_sh(b, 0), _s(b, 1));
  }

  /// Current user profile: `ms []`.
  Future<ProfileSummary> profileSummary() async =>
      ProfileSummary.fromBody(_ok(await call('ms'), 'ms'));

  /// Subscribe to user event channel: `ea ["u<memberId>"]`.
  Future<void> subscribeUserEvents(int memberId) async {
    await call('ea', ['u$memberId']);
  }

  /// Synced bookmarks/favorite links: `mb [sinceTs, []]`.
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

  /// Account favorite topics via protocol: `mf [offset, limit]`.
  /// Works without web cookies (unlike `act=fav`).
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

  /// Account mentions via protocol: `mn [sinceTs, 0, 0]`.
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

/// Bookmark from protocol sync `mb`.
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

/// Favorite topic from protocol response `mf`.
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
    // Variant A (same as TopicRow from `fs`): [topicId, title, desc, flags, replies, lastTs, lastAuthorId, lastAuthor]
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
    // Variant B: [favId, topicId, title, ...] — extract topic ID and title.
    int topicId = 0;
    String title = '';
    String lastAuthor = '';
    int lastTime = 0;
    for (var i = 0; i < r.length; i++) {
      final v = r[i];
      if (v is int && topicId == 0 && v > 0 && v < 100000000) {
        // When two leading ints appear, the second is usually topicId.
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

/// Mention from protocol response `mn`.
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
