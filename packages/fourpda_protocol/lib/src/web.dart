import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Чтение страниц сайта 4pda.to от имени пользователя.
///
/// ГИПОТЕЗА: в IPB cookie `pass_hash` равна ключу входа участника, то есть
/// `login_key` из ответа `ml` (32 символа, как в `ma`). Если это так, страницы
/// сайта можно читать, подставив `member_id` и `pass_hash`. Подходит ли ключ,
/// проверяет [WebPage.loggedIn]. Куки отправляются только на хосты 4PDA.

class WebSession {
  const WebSession(this.memberId, this.passHash);
  final int memberId;
  final String passHash;
}

class WebPage {
  const WebPage(this.status, this.html, this.finalUrl);
  final int status;
  final String html;
  final String finalUrl;

  /// На странице для вошедшего есть ссылка выхода.
  bool get loggedIn => pageLooksLoggedIn(html);
}

bool pageLooksLoggedIn(String html) =>
    html.contains('action=logout') ||
    html.contains('act=auth&amp;action=logout');

const Set<String> _hosts = {'4pda.to', '4pda.ru', 'www.4pda.to', 'www.4pda.ru'};

/// Скачать страницу. Куки отправляются, только если передан [s].
///
/// НАБЛЮДЕНИЕ (web_probe на живом сайте): Cloudflare отдаёт страницы клиенту
/// с обычным `User-Agent` Dart и без куки (включая профили), а на `User-Agent`
/// браузера отвечает `cf-mitigated=challenge` (403), потому что отпечаток TLS
/// не браузерный. Поэтому заголовок `User-Agent` не подменяется.
/// Редиректы идут вручную и только внутри хостов 4PDA.
Future<WebPage> fetchWebPage(
  WebSession? s,
  String url, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  var uri = Uri.parse(url);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    for (var hop = 0; hop < 6; hop++) {
      if (uri.scheme != 'https' || !_hosts.contains(uri.host)) {
        throw ArgumentError('запрещённый адрес: $uri');
      }
      final req = await client.getUrl(uri).timeout(timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
      if (s != null) {
        req.headers.set(
          HttpHeaders.cookieHeader,
          'member_id=${s.memberId}; pass_hash=${s.passHash}',
        );
      }
      final res = await req.close().timeout(timeout);
      final b = BytesBuilder(copy: false);
      await for (final d in res.timeout(timeout)) {
        b.add(d);
      }
      final bytes = b.takeBytes();
      final loc = res.headers.value(HttpHeaders.locationHeader);
      if (res.statusCode >= 300 && res.statusCode < 400 && loc != null) {
        uri = uri.resolve(loc);
        continue;
      }
      return WebPage(
        res.statusCode,
        decodeWebBody(bytes, res.headers.value(HttpHeaders.contentTypeHeader)),
        uri.toString(),
      );
    }
    throw const HttpException('слишком много перенаправлений');
  } finally {
    client.close(force: true);
  }
}

/// Тело ответа по `charset` из Content-Type: utf-8 как есть, иначе (как у
/// страниц форума) windows-1251.
String decodeWebBody(List<int> bytes, String? contentType) {
  final cs =
      RegExp(
        r'charset=([\w-]+)',
        caseSensitive: false,
      ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
  if (cs == 'utf-8' || cs == 'utf8')
    return utf8.decode(bytes, allowMalformed: true);
  return decodeCp1251(bytes);
}

/// windows-1251 -> строка (в dart:convert такой кодировки нет).
String decodeCp1251(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.writeCharCode(b < 0x80 ? b : _cp1251High.codeUnitAt(b - 0x80));
  }
  return sb.toString();
}

const String _cp1251High =
    'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—�™љ›њќћџ ЎўЈ¤Ґ¦§Ё©Є«¬­®Ї°±Ііґµ¶·ё№є»јЅѕїАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя';

// ------------------------------------------------------------------ профиль

class WebDevice {
  const WebDevice(this.name, this.url, this.note);
  final String name, url, note;
}

class WebAward {
  const WebAward(
    this.title,
    this.description,
    this.date,
    this.count, [
    this.url = '',
  ]);
  final String title, description, date, url;
  final int count;
}

class WebContact {
  const WebContact(this.label, this.url);
  final String label, url;
}

/// Профиль со страницы `index.php?showuser=ID`.
class WebProfile {
  const WebProfile({
    required this.nick,
    required this.title,
    required this.group,
    required this.avatarUrl,
    required this.gender,
    required this.city,
    required this.registered,
    required this.lastVisit,
    required this.warnings,
    required this.localTime,
    required this.karma,
    required this.sitePosts,
    required this.siteComments,
    required this.reputation,
    required this.topics,
    required this.forumPosts,
    required this.devices,
    required this.contacts,
    required this.about,
    required this.awards,
  });

  final String nick, title, group, avatarUrl, gender, city;
  final String registered, lastVisit, warnings, localTime;
  final int? karma, sitePosts, siteComments, reputation, topics, forumPosts;
  final List<WebDevice> devices;
  final List<WebContact> contacts;
  final String about;
  final List<WebAward> awards;

  /// Разбор HTML страницы профиля. Возвращает null, если это не профиль.
  static WebProfile? parse(String html) {
    final nickM = RegExp(r'<h1>(.*?)</h1>', dotAll: true).firstMatch(html);
    if (nickM == null || !html.contains('user-box')) return null;
    String t(String? s) => _text(s ?? '');
    final afterH1 = html.substring(nickM.end);
    final title = RegExp(
      r'^\s*<span class="title">(.*?)</span>',
      dotAll: true,
    ).firstMatch(afterH1)?.group(1);
    final group = RegExp(
      r'<h2>(.*?)</h2>',
      dotAll: true,
    ).firstMatch(afterH1)?.group(1);
    final avatar = RegExp(
      r'<div class="photo">\s*<img src="(.*?)"',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    final pairs = _pairs(html);

    String? block(String heading) => RegExp(
      '<h3>$heading</h3>(.*?)</ul>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    final site = _pairs(block('Сайт:') ?? '');
    final forum = _pairs(block('Форум:') ?? '');
    int? n(String? s) =>
        s == null ? null : int.tryParse(s.replaceAll(RegExp(r'\s'), ''));

    final gender = RegExp(
      r'<span class="title">(Мужчина|Женщина)</span>',
    ).firstMatch(html)?.group(1);

    final devices = <WebDevice>[];
    final devList = RegExp(
      r'id="user-profile-\d+-device-list">(.*?)</ul>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    if (devList != null) {
      for (final m in RegExp(
        r'<li>\s*<a href="(.*?)"[^>]*>(.*?)</a>\s*(?:\((.*?)\))?\s*</li>',
        dotAll: true,
      ).allMatches(devList)) {
        devices.add(
          WebDevice(t(m.group(2)), _unescape(m.group(1)!), t(m.group(3))),
        );
      }
    }

    final contacts = <WebContact>[];
    final social = RegExp(
      r'<ul class="social-link">(.*?)</ul>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    if (social != null) {
      for (final m in RegExp(
        r'<a href="(.*?)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).allMatches(social)) {
        contacts.add(WebContact(t(m.group(2)), _unescape(m.group(1)!)));
      }
    }

    final awards = <WebAward>[];
    for (final m in RegExp(
      r'<a class="showuser-reward".*?</a>',
      dotAll: true,
    ).allMatches(html)) {
      final a = m.group(0)!;
      awards.add(
        WebAward(
          t(
            RegExp(
              r'class="reward-title"[^>]*>(.*?)</h3>',
              dotAll: true,
            ).firstMatch(a)?.group(1),
          ),
          t(
            RegExp(
              r'class="reward-desc"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(a)?.group(1),
          ),
          t(
            RegExp(
              r'class="reward-date"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(a)?.group(1),
          ),
          int.tryParse(
                RegExp(
                      r'class="reward-count"[^>]*>(\d+)</div>',
                    ).firstMatch(a)?.group(1) ??
                    '1',
              ) ??
              1,
          _awardUrl(a),
        ),
      );
    }

    return WebProfile(
      nick: t(nickM.group(1)),
      title: t(title),
      group: t(group),
      avatarUrl: _unescape(avatar ?? ''),
      gender: gender ?? '',
      city: pairs['Город:'] ?? '',
      registered: pairs['Регистрация:'] ?? '',
      lastVisit: pairs['Последнее посещение:'] ?? '',
      warnings: pairs['Предупреждения:'] ?? '',
      localTime: pairs['Время у юзера:'] ?? '',
      karma: n(site['Карма:']),
      sitePosts: n(site['Постов:']),
      siteComments: n(site['Комментов:']),
      reputation: n(forum['Репутация:']),
      topics: n(forum['Тем:']),
      forumPosts: n(forum['Постов:']),
      devices: devices,
      contacts: contacts,
      about: t(
        RegExp(
          r'<div class="div-custom-about">(.*?)</div>',
          dotAll: true,
        ).firstMatch(html)?.group(1),
      ),
      awards: awards,
    );
  }
}

String _awardUrl(String anchor) {
  final h = RegExp(r'href="([^"]*)"').firstMatch(anchor)?.group(1);
  if (h == null || h.isEmpty) return '';
  final u = _unescape(h);
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('/')) return 'https://4pda.to$u';
  return u;
}

/// Пары «заголовок: значение» из `<span class="title">..</span><div class="area">..</div>`.
Map<String, String> _pairs(String html) {
  final out = <String, String>{};
  for (final m in RegExp(
    r'<span class="title">([^<]*)</span>\s*<div class="area"[^>]*>(.*?)</div>',
    dotAll: true,
  ).allMatches(html)) {
    out.putIfAbsent(_text(m.group(1)!), () => _text(m.group(2)!));
  }
  return out;
}

String _text(String html) =>
    _unescape(
      html
          .replaceAll(RegExp(r'<br\s*/?>'), '\n')
          .replaceAll(RegExp(r'<[^>]*>'), ''),
    ).trim();

String _unescape(String s) => s
    .replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    )
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&');
