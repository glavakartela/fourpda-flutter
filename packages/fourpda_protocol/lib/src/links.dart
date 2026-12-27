/// Разбор ссылок 4PDA: куда они ведут внутри приложения.
library;

enum LinkKind { topic, forum, news, user, post, external }

class InternalLink {
  const InternalLink(this.kind, this.id, this.url, {this.topicId = 0});
  final LinkKind kind;

  /// Для [LinkKind.post]: id темы, если он есть в ссылке.
  final int topicId;

  /// id темы, раздела, новости или пользователя; 0 для [LinkKind.external].
  final int id;
  final String url;
}

final RegExp _host = RegExp(r'^https?://(?:www\.)?4pda\.(?:to|ru)(?=[/?#]|$)');
final RegExp _newsPath = RegExp(r'^/(\d{4})/(\d{2})/(\d{2})/(\d+)(?:/|$)');

/// Определяет, ведёт ли [url] на тему, раздел, новость или профиль 4PDA.
/// Всё остальное это [LinkKind.external] (открывается в браузере).
InternalLink classifyLink(String url) {
  final u = url.trim();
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
  final topic = num('showtopic');
  final post = num('p') ?? num('pid');
  if (topic != null && topic > 0) {
    // ссылка на пост: тема и id поста (страницу найдёт сайт)
    if (q['view'] == 'findpost' && post != null && post > 0) {
      return InternalLink(LinkKind.post, post, u, topicId: topic);
    }
    return InternalLink(LinkKind.topic, topic, u);
  }
  if (q['act'] == 'findpost' && post != null && post > 0) {
    return InternalLink(LinkKind.post, post, u);
  }
  final forum = num('showforum');
  if (forum != null && forum > 0) {
    return InternalLink(LinkKind.forum, forum, u);
  }
  final user = num('showuser');
  if (user != null && user > 0) return InternalLink(LinkKind.user, user, u);
  final m = _newsPath.firstMatch(uri.path);
  if (m != null) {
    return InternalLink(LinkKind.news, int.parse(m.group(4)!), u);
  }
  return InternalLink(LinkKind.external, 0, u);
}

/// Ссылка на профиль на сайте.
String userProfileUrl(int memberId) =>
    'https://4pda.to/forum/index.php?showuser=$memberId';

/// Короткая ссылка на новость (сайт сам перенаправляет на полный адрес с датой).
String newsArticleUrl(int id) => 'https://4pda.to/?p=$id';

/// Адреса разделов сайта, взятые со страницы профиля (на них нет команд в
/// протоколе приложения, поэтому клиент открывает их в браузере).
String reputationHistoryUrl(int memberId) =>
    'https://4pda.to/forum/index.php?act=rep&view=history&mid=$memberId';
const String favoritesUrl = 'https://4pda.to/forum/index.php?act=fav';
const String mentionsUrl = 'https://4pda.to/forum/index.php?act=mentions';

/// Поиск тем и постов пользователя на сайте. Ник уходит в адрес как есть,
/// поэтому ссылка строится только для ников из латиницы, цифр и `_-.`:
/// форум ждёт windows-1251, и с кириллицей адрес получился бы неверным.
String? userTopicsSearchUrl(String nick) =>
    _searchUrl(nick, 'top', '&result=topics');
String? userPostsSearchUrl(String nick) => _searchUrl(nick, 'pst', '');

String? _searchUrl(String nick, String source, String extra) {
  if (!RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(nick)) return null;
  return 'https://4pda.to/forum/index.php?act=search&source=$source'
      '&noform=1$extra&username=$nick';
}
