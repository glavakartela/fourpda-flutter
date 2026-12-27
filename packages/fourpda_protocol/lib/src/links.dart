import 'cp1251.dart';

/// Разбор ссылок 4PDA: куда они ведут внутри приложения.
enum LinkKind {
  topic,
  forum,
  news,
  user,
  post,
  reputation,
  favorites,
  mentions,
  qmsContact,
  devdb,
  attachment,
  search,
  sitePage,
  external,
}

class InternalLink {
  const InternalLink(this.kind, this.id, this.url, {this.topicId = 0});
  final LinkKind kind;

  /// Для [LinkKind.post]: id темы, если он есть в ссылке.
  final int topicId;

  /// id темы, раздела, новости, пользователя, вложения; 0 если не применимо.
  final int id;
  final String url;
}

final RegExp _host = RegExp(
  r'^https?://(?:[\w-]+\.)?4pda\.(?:to|ru)(?=[/?#]|$)',
  caseSensitive: false,
);
final RegExp _newsPath = RegExp(r'^/(\d{4})/(\d{2})/(\d{2})/(\d+)(?:/|$)');
final RegExp _dlPostPath = RegExp(r'^/(?:forum/)?dl/post/(\d+)(?:/|$)');
final RegExp _devdbPath = RegExp(r'^/devdb/([^/?#]+)(?:/|$)');
final RegExp _siteUserFeedPath = RegExp(r'^/pages/(?:posts|comments)/\d+');
final RegExp _cdnAttachHost = RegExp(
  r'^cs\d+(?:-\d+)?\.4pda\.(?:to|ru)$',
  caseSensitive: false,
);
final RegExp _downloadableFileExt = RegExp(
  r'\.(?:apk|apks|xapk|zip|rar|7z|tar|gz|tgz|bz2|xz|pdf|img|bin|iso|exe|msi|deb|rpm|dmg|txt|log|xml|json|cfg|ini|conf|mp3|flac|ogg|wav|mp4|mkv|epub|fb2|docx?|xlsx?|pptx?|patch|diff|sh|py|ttf|otf)$',
  caseSensitive: false,
);
const Set<String> _devdbCatalogRoots = {
  'search',
  'phones',
  'pad',
  'smartwatch',
  'ebook',
  'news',
  'reviews',
  'compare',
};

/// Нормализует относительную или http-ссылку 4PDA к `https://4pda.to/...`.
String normalizeFourpdaUrl(String url) {
  final u = url.trim().replaceAll('&amp;', '&');
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('/')) return 'https://4pda.to$u';
  if (u.startsWith('forum/')) return 'https://4pda.to/$u';
  if (u.startsWith('index.php')) return 'https://4pda.to/forum/$u';
  return u;
}

/// Определяет, куда ведёт [url] внутри приложения 4PDA.
/// Ссылки на внешние домены имеют тип [LinkKind.external].
InternalLink classifyLink(String url) {
  final u = normalizeFourpdaUrl(url);
  final h = _host.firstMatch(u);
  if (h == null) return InternalLink(LinkKind.external, 0, u);
  Uri? uri;
  try {
    uri = Uri.parse(u);
  } on FormatException {
    return InternalLink(LinkKind.external, 0, u);
  }
  final q = uri.queryParameters;
  int? num(String k) => int.tryParse(q[k] ?? '');

  // Разворачиваем служебный редиректор 4PDA `/stat/go?u=...`, чтобы файлы и
  // внутренние ссылки не открывались как HTML-страница сайта.
  if (uri.path == '/stat/go' && (q['u'] ?? '').isNotEmpty) {
    final target = q['u']!.trim();
    if (target != u) return classifyLink(target);
  }

  final dlM = _dlPostPath.firstMatch(uri.path);
  if (dlM != null) {
    return InternalLink(LinkKind.attachment, int.parse(dlM.group(1)!), u);
  }
  final act = (q['act'] ?? '').toLowerCase();
  if (act == 'attach') {
    return InternalLink(LinkKind.attachment, num('id') ?? 0, u);
  }
  if (_cdnAttachHost.hasMatch(uri.host) ||
      _downloadableFileExt.hasMatch(uri.path)) {
    final idM = RegExp(r'/(\d+)/').firstMatch(uri.path);
    return InternalLink(
      LinkKind.attachment,
      int.tryParse(idM?.group(1) ?? '') ?? 0,
      u,
    );
  }

  final topic = num('showtopic');
  final post = num('p') ?? num('pid');
  if (topic != null && topic > 0) {
    if (q['view'] == 'findpost' && post != null && post > 0) {
      return InternalLink(LinkKind.post, post, u, topicId: topic);
    }
    return InternalLink(LinkKind.topic, topic, u);
  }
  if (act == 'findpost' && post != null && post > 0) {
    return InternalLink(LinkKind.post, post, u);
  }
  final forum = num('showforum');
  if (forum != null && forum > 0) {
    return InternalLink(LinkKind.forum, forum, u);
  }
  final user = num('showuser');
  if (user != null && user > 0) return InternalLink(LinkKind.user, user, u);

  if (act == 'rep') {
    final mid = num('mid') ?? 0;
    if (mid > 0) return InternalLink(LinkKind.reputation, mid, u);
  }
  if (act == 'qms') {
    final mid = num('mid') ?? 0;
    if (mid > 0) return InternalLink(LinkKind.qmsContact, mid, u);
  }
  if (act == 'fav') return InternalLink(LinkKind.favorites, 0, u);
  if (act == 'mentions') return InternalLink(LinkKind.mentions, 0, u);
  if (act == 'search') return InternalLink(LinkKind.search, 0, u);
  if (_siteUserFeedPath.hasMatch(uri.path)) {
    return InternalLink(LinkKind.search, 0, u);
  }

  final devM = _devdbPath.firstMatch(uri.path);
  if (devM != null &&
      !_devdbCatalogRoots.contains(devM.group(1)!.toLowerCase())) {
    return InternalLink(LinkKind.devdb, 0, u);
  }

  final m = _newsPath.firstMatch(uri.path);
  if (m != null) {
    return InternalLink(LinkKind.news, int.parse(m.group(4)!), u);
  }
  // Короткая ссылка на новость `https://4pda.to/?p=ID`
  if ((uri.path.isEmpty || uri.path == '/') && post != null && post > 0) {
    return InternalLink(LinkKind.news, post, u);
  }
  return InternalLink(LinkKind.sitePage, 0, u);
}

/// Ссылка на профиль на сайте.
String userProfileUrl(int memberId) =>
    'https://4pda.to/forum/index.php?showuser=$memberId';

/// Короткая ссылка на новость (сайт сам перенаправляет на полный адрес с датой).
String newsArticleUrl(int id) => 'https://4pda.to/?p=$id';

/// История репутации пользователя.
String reputationHistoryUrl(int memberId, {int offset = 0}) =>
    offset > 0
        ? 'https://4pda.to/forum/index.php?act=rep&view=history&mid=$memberId&st=$offset'
        : 'https://4pda.to/forum/index.php?act=rep&view=history&mid=$memberId';

const String favoritesUrl = 'https://4pda.to/forum/index.php?act=fav';
const String mentionsUrl = 'https://4pda.to/forum/index.php?act=mentions';

/// Статьи пользователя на главной странице сайта (работает без Cloudflare).
String userSitePostsUrl(int memberId) =>
    'https://4pda.to/pages/posts/$memberId';

/// Комментарии пользователя к новостям сайта (работает без Cloudflare).
String userSiteCommentsUrl(int memberId) =>
    'https://4pda.to/pages/comments/$memberId/';

/// Поиск тем и постов пользователя на сайте (поддерживает и кириллицу через
/// кодирование windows-1251, как ожидает IPB форума 4PDA).
String? userTopicsSearchUrl(String nick) =>
    _searchUrl(nick, 'top', '&result=topics');
String? userPostsSearchUrl(String nick) => _searchUrl(nick, 'pst', '');

String? _searchUrl(String nick, String source, String extra) {
  final t = nick.trim();
  if (t.isEmpty || t.contains('&') || t.contains('=')) return null;
  final encoded = _encodeQueryCp1251(t);
  if (encoded == null) return null;
  return 'https://4pda.to/forum/index.php?act=search&source=$source'
      '&noform=1$extra&username=$encoded';
}

String? _encodeQueryCp1251(String s) {
  final sb = StringBuffer();
  for (final r in s.runes) {
    int? b;
    if (r < 0x80) {
      b = r;
    } else {
      final idx = cp1251High.indexOf(r);
      if (idx >= 0) b = 0x80 + idx;
    }
    if (b == null) return null;
    if ((b >= 0x30 && b <= 0x39) ||
        (b >= 0x41 && b <= 0x5A) ||
        (b >= 0x61 && b <= 0x7A) ||
        b == 0x2D ||
        b == 0x2E ||
        b == 0x5F) {
      sb.writeCharCode(b);
    } else if (b == 0x20) {
      sb.write('%20');
    } else {
      sb.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return sb.isEmpty ? null : sb.toString();
}
