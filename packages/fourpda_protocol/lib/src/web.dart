import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'bbcode.dart';
import 'topic_web.dart'
    show
        encodeFormCp1251,
        htmlPlainText,
        htmlToBb,
        htmlUnescape,
        isBlankAvatarUrl,
        parseHtmlFragment,
        siteImageUrl;

/// Чтение страниц и вложений сайта 4pda.to.
///
/// При передаче [WebSession] куки `member_id` и `pass_hash` отправляются
/// только на хосты 4PDA. Заголовок User-Agent не подменяется под браузер,
/// чтобы Cloudflare не включал JS-челлендж.

class WebSession {
  const WebSession(this.memberId, this.passHash);
  final int memberId;
  final String passHash;
}

/// Читаемая ошибка при загрузке или разборе страницы 4PDA (без префикса
/// `Bad state:` от [StateError]).
class WebSiteException implements Exception {
  const WebSiteException(
    this.message, {
    this.statusCode,
    this.isCloudflare = false,
  });

  final String message;
  final int? statusCode;
  final bool isCloudflare;

  @override
  String toString() => message;
}

class WebPage {
  const WebPage(this.status, this.html, this.finalUrl);
  final int status;
  final String html;
  final String finalUrl;

  /// На странице для вошедшего есть ссылка выхода.
  bool get loggedIn => pageLooksLoggedIn(html);
}

class DownloadedFile {
  const DownloadedFile({
    required this.status,
    required this.bytes,
    required this.contentType,
    required this.filename,
    required this.finalUrl,
  });

  final int status;
  final Uint8List bytes;
  final String contentType;
  final String filename;
  final String finalUrl;

  bool get ok => status == 200 && bytes.isNotEmpty;
  bool get isImage => contentType.toLowerCase().startsWith('image/');
  bool get isText =>
      contentType.toLowerCase().startsWith('text/') ||
      contentType.toLowerCase().contains('json') ||
      contentType.toLowerCase().contains('xml');
}

bool pageLooksLoggedIn(String html) =>
    html.contains('action=logout') ||
    html.contains('act=auth&amp;action=logout');

bool isFourpdaHost(String host) {
  final h = host.toLowerCase();
  return h == '4pda.to' ||
      h.endsWith('.4pda.to') ||
      h == '4pda.ru' ||
      h.endsWith('.4pda.ru');
}

Uri _normalizeUri(String url) {
  var u = htmlUnescape(url).trim();
  if (u.startsWith('//')) u = 'https:$u';
  if (u.startsWith('/')) u = 'https://4pda.to$u';
  if (u.startsWith('forum/')) u = 'https://4pda.to/$u';
  if (u.startsWith('index.php')) u = 'https://4pda.to/forum/$u';
  // Экранируем одиночные `%`, за которыми нет двух hex-цифр, чтобы избежать
  // FormatException и HTTP 400 Bad Request на сервере.
  u = u.replaceAllMapped(RegExp(r'%(?![0-9A-Fa-f]{2})'), (_) => '%25');
  // Кодируем пробелы, кириллицу и спецсимволы, не трогая уже закодированные %XX.
  u = u.replaceAllMapped(
    RegExp(r'[\s\[\]{}|\\^<>"`]|[^\x20-\x7E]'),
    (m) => Uri.encodeComponent(m.group(0)!),
  );
  var uri = Uri.parse(u);
  if (isFourpdaHost(uri.host)) {
    // 4pda.ru нередко заблокирован/недоступен у мобильных операторов —
    // прозрачно перенаправляем веб-запросы на актуальный домен 4pda.to.
    final lowHost = uri.host.toLowerCase();
    final fixedHost =
        lowHost == '4pda.ru'
            ? '4pda.to'
            : lowHost.endsWith('.4pda.ru')
            ? '${lowHost.substring(0, lowHost.length - 3)}.to'
            : uri.host;
    uri = uri.replace(
      scheme: uri.scheme == 'http' ? 'https' : uri.scheme,
      host: fixedHost,
    );
  }
  return uri;
}

String _sanitizeLocation(String loc) {
  var s = htmlUnescape(loc).trim();
  s = s.replaceAllMapped(RegExp(r'%(?![0-9A-Fa-f]{2})'), (_) => '%25');
  s = s.replaceAllMapped(
    RegExp(r'[\s\[\]{}|\\^<>"`]|[^\x20-\x7E]'),
    (m) => Uri.encodeComponent(m.group(0)!),
  );
  return s;
}

/// Проверяет, является ли HTML страницей проверки Cloudflare.
bool isCloudflareChallenge(String html) =>
    html.contains('_cf_chl_opt') ||
    html.contains('Enable JavaScript and cookies to continue') ||
    (html.contains('Кто здесь?') && html.contains('Всё в порядке, но'));

/// Извлекает текст ошибки со служебной страницы 4PDA (`html-err-doc-content`)
/// или заглушки Cloudflare. Возвращает null, если страница не похожа на ошибку.
String? extractSiteErrorMessage(String html) {
  if (isCloudflareChallenge(html)) {
    return 'Страница защищена проверкой Cloudflare (HTTP 403).';
  }
  if (!html.contains('html-err-doc-content')) return null;
  final contentM = RegExp(
    r'<div class="content"[^>]*>(.*?)</div>',
    dotAll: true,
  ).firstMatch(html);
  if (contentM != null) {
    final cleaned = contentM
        .group(1)!
        .replaceAll(
          RegExp(
            r'<script\b[^>]*>.*?</script>',
            dotAll: true,
            caseSensitive: false,
          ),
          '',
        );
    final msg = _text(cleaned).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (msg.isNotEmpty) return msg;
  }
  final titleM = RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(html);
  final title = _text(titleM?.group(1) ?? '').trim();
  if (title.isNotEmpty && title != '4PDA' && title != 'Ошибка') {
    return title;
  }
  return null;
}

/// Извлекает URL автоматического перенаправления из HTML:
/// - ссылка `zfp_proceed` (удалённый пост -> ближайший пост в теме),
/// - `<meta http-equiv="refresh" content="...; url=...">`.
String? extractRedirectUrl(String html) {
  final zfp =
      RegExp(
        r'''<a\b[^>]*\bid=["']zfp_proceed["'][^>]*\bhref=["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(html) ??
      RegExp(
        r'''<a\b[^>]*\bhref=["']([^"']+)["'][^>]*\bid=["']zfp_proceed["']''',
        caseSensitive: false,
      ).firstMatch(html);
  if (zfp != null) {
    final u = _abs4pdaUrl(_unescape(zfp.group(1)!));
    if (u.isNotEmpty) return u;
  }
  final meta = RegExp(
    r'''<meta[^>]+http-equiv=["']refresh["'][^>]+content=["'][^"']*url\s*=\s*([^"'\s;]+)''',
    caseSensitive: false,
  ).firstMatch(html);
  if (meta != null) {
    final u = _abs4pdaUrl(_unescape(meta.group(1)!));
    if (u.isNotEmpty) return u;
  }
  return null;
}

bool _isCdnPath(String path) =>
    path.startsWith('/s/') || path.startsWith('/static/');

bool _cookieWasCleared(HttpHeaders headers) {
  final cookies = headers[HttpHeaders.setCookieHeader];
  if (cookies == null) return false;
  for (final c in cookies) {
    final low = c.toLowerCase();
    if (low.contains('pass_hash=deleted') ||
        low.contains('member_id=deleted')) {
      return true;
    }
  }
  return false;
}

HttpClient? _sharedWebClient;

HttpClient _getWebClient(Duration timeout) {
  final existing = _sharedWebClient;
  if (existing != null) return existing;
  final c =
      HttpClient()
        ..connectionTimeout = timeout
        ..idleTimeout = const Duration(seconds: 10)
        ..maxConnectionsPerHost = 6
        ..autoUncompress = true;
  _sharedWebClient = c;
  return c;
}

void _resetWebClient() {
  final c = _sharedWebClient;
  _sharedWebClient = null;
  c?.close(force: true);
}

/// Закрывает общий HTTP-пул (для завершения тестов или очистки ресурсов).
void closeWebHttpPool() => _resetWebClient();

/// Скачать сырые байты со страницы 4PDA с поддержкой редиректов, куки,
/// переиспользования соединений и повторных попыток при сетевых обрывах.
///
/// Если сайт отклонил куки (`Set-Cookie: pass_hash=deleted` + `302` на тот же
/// адрес, или `400`/`403` с куками), куки сбрасываются, чтобы публичные
/// страницы открывались без бесконечного цикла редиректов.
Future<
  ({
    int status,
    Uint8List bytes,
    String contentType,
    String? disposition,
    String finalUrl,
  })
>
_fetchRaw(
  WebSession? s,
  String url, {
  Duration timeout = const Duration(seconds: 22),
  String? referer,
  void Function(int received, int total)? onProgress,
}) async {
  Object? lastError;
  for (var attempt = 0; attempt < 3; attempt++) {
    var uri = _normalizeUri(url);
    var useCookies = s != null && !_isCdnPath(uri.path);
    final visited = <String>{};
    final client = _getWebClient(timeout);
    try {
      for (var hop = 0; hop < 8; hop++) {
        visited.add(uri.toString());
        if ((uri.scheme != 'https' && uri.scheme != 'http') ||
            !isFourpdaHost(uri.host)) {
          throw ArgumentError('запрещённый адрес: $uri');
        }
        final req = await client.getUrl(uri).timeout(timeout);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
        if (referer != null) {
          final safeRef = _sanitizeLocation(referer);
          if (safeRef.isNotEmpty) {
            req.headers.set(HttpHeaders.refererHeader, safeRef);
          }
        }
        final cleanHash = s?.passHash.trim() ?? '';
        final validHash =
            cleanHash.isNotEmpty && !RegExp(r'[\s;,]').hasMatch(cleanHash);
        if (useCookies && s != null && validHash && !_isCdnPath(uri.path)) {
          req.headers.set(
            HttpHeaders.cookieHeader,
            'member_id=${s.memberId}; pass_hash=$cleanHash',
          );
        }
        final res = await req.close().timeout(timeout);
        final total = res.contentLength;
        final isRedirect = res.statusCode >= 300 && res.statusCode < 400;
        final b = BytesBuilder(copy: false);
        var received = 0;
        await for (final d in res.timeout(timeout)) {
          b.add(d);
          received += d.length;
          if (!isRedirect && onProgress != null) {
            onProgress(received, total);
          }
        }
        final bytes = b.takeBytes();
        final loc = res.headers.value(HttpHeaders.locationHeader);
        if (res.statusCode >= 300 && res.statusCode < 400 && loc != null) {
          var next = uri.resolve(_sanitizeLocation(loc));
          if (next.scheme == 'http' && isFourpdaHost(next.host)) {
            next = next.replace(scheme: 'https');
          }
          if (_cookieWasCleared(res.headers) ||
              (useCookies && visited.contains(next.toString()))) {
            useCookies = false;
          }
          uri = next;
          continue;
        }
        // Если сайт вернул 400/403 с куками, пробуем один раз без куки.
        if (useCookies && (res.statusCode == 400 || res.statusCode == 403)) {
          useCookies = false;
          continue;
        }
        return (
          status: res.statusCode,
          bytes: bytes,
          contentType: res.headers.value(HttpHeaders.contentTypeHeader) ?? '',
          disposition: res.headers.value('content-disposition'),
          finalUrl: uri.toString(),
        );
      }
      throw const HttpException('слишком много перенаправлений');
    } on ArgumentError {
      rethrow;
    } on Object catch (e) {
      lastError = e;
      // Сбрасываем общий HTTP-пул при сетевых/TLS-ошибках (часто залипает
      // keep-alive сокет после сна телефона или переключения Wi-Fi/LTE).
      _resetWebClient();
      if (attempt < 2) {
        await Future<void>.delayed(
          Duration(milliseconds: attempt == 0 ? 300 : 900),
        );
        continue;
      }
      rethrow;
    }
  }
  throw lastError ?? const HttpException('ошибка загрузки');
}

/// Скачать HTML-страницу 4PDA. Куки отправляются, только если передан [s].
Future<WebPage> fetchWebPage(
  WebSession? s,
  String url, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  var current = url;
  for (var hop = 0; hop < 3; hop++) {
    final r = await _fetchRaw(s, current, timeout: timeout);
    final html = decodeWebBody(r.bytes, r.contentType);
    if (r.status == 200 && html.length < 6000) {
      final redir = extractRedirectUrl(html);
      if (redir != null && redir != r.finalUrl && redir != current) {
        final redirUri = Uri.tryParse(redir);
        if (redirUri != null && isFourpdaHost(redirUri.host)) {
          current = redir;
          continue;
        }
      }
    }
    return WebPage(r.status, html, r.finalUrl);
  }
  final r = await _fetchRaw(s, current, timeout: timeout);
  return WebPage(r.status, decodeWebBody(r.bytes, r.contentType), r.finalUrl);
}

/// Скачать вложение (картинку или файл) с 4PDA.
///
/// Если сайт отдал промежуточную HTML-страницу скачивания
/// (`/forum/dl/post/<id>/<name>`), автоматически извлекает прямую ссылку
/// `index.php?act=attach&id=...&dlsess=...` (или CDN `cs*.4pda.to`) и
/// скачивает сам файл с передачей прогресса в [onProgress].
Future<DownloadedFile> downloadAttachment(
  WebSession? s,
  String url, {
  String fallbackName = '',
  Duration timeout = const Duration(seconds: 60),
  void Function(int received, int total)? onProgress,
}) async {
  var r = await _fetchRaw(
    s,
    url,
    timeout: timeout,
    referer: 'https://4pda.to/',
    onProgress: onProgress,
  );
  if (r.status == 200 && r.contentType.toLowerCase().contains('text/html')) {
    final html = decodeWebBody(r.bytes, r.contentType);
    final direct = extractDirectAttachUrl(html) ?? extractRedirectUrl(html);
    if (direct != null && direct != r.finalUrl) {
      r = await _fetchRaw(
        s,
        direct,
        timeout: timeout,
        referer: r.finalUrl,
        onProgress: onProgress,
      );
    }
  }
  final name = _extractFilename(r.disposition, r.finalUrl, fallbackName);
  return DownloadedFile(
    status: r.status,
    bytes: r.bytes,
    contentType: r.contentType,
    filename: name,
    finalUrl: r.finalUrl,
  );
}

/// Извлекает прямую ссылку скачивания (`act=attach&...&dlsess=...` или
/// `cs*.4pda.to/...`) со страницы вложения 4PDA.
String? extractDirectAttachUrl(String html) {
  final m =
      RegExp(
        r'''(?:href|src)\s*=\s*["']([^"']*index\.php\?[^"']*act=attach[^"']*dlsess=[^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(html) ??
      RegExp(
        r'''(?:href|src)\s*=\s*["'](https?://cs\d+(?:-\d+)?\.4pda\.(?:to|ru)/[^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(html);
  if (m == null) return null;
  final raw = htmlUnescape(m.group(1)!).trim();
  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    return raw.replaceFirst(
      RegExp(r'^http://', caseSensitive: false),
      'https://',
    );
  }
  if (raw.startsWith('//')) return 'https:$raw';
  if (raw.startsWith('/')) return 'https://4pda.to$raw';
  return 'https://4pda.to/forum/$raw';
}

String _extractFilename(String? disposition, String url, String fallback) {
  if (disposition != null) {
    final star = RegExp(
      r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;\s]+)",
    ).firstMatch(disposition);
    if (star != null) {
      try {
        return Uri.decodeComponent(star.group(1)!);
      } catch (_) {}
    }
    final q = RegExp(r'filename\s*=\s*"([^"]+)"').firstMatch(disposition);
    if (q != null && q.group(1)!.trim().isNotEmpty) return q.group(1)!.trim();
    final plain = RegExp(r'filename\s*=\s*([^;\s]+)').firstMatch(disposition);
    if (plain != null && plain.group(1)!.trim().isNotEmpty) {
      return plain.group(1)!.trim();
    }
  }
  if (fallback.trim().isNotEmpty) return fallback.trim();
  final uri = Uri.tryParse(url);
  if (uri != null && uri.pathSegments.isNotEmpty) {
    final last = uri.pathSegments.last.trim();
    if (last.isNotEmpty && last != 'index.php') {
      try {
        return Uri.decodeComponent(last);
      } catch (_) {
        return last;
      }
    }
  }
  return 'attachment';
}

/// Тело ответа по `charset` из Content-Type: utf-8 как есть, иначе (как у
/// страниц форума) windows-1251.
String decodeWebBody(List<int> bytes, String? contentType) {
  final cs =
      RegExp(
        r'charset=([\w-]+)',
        caseSensitive: false,
      ).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
  if (cs == 'utf-8' || cs == 'utf8') {
    return utf8.decode(bytes, allowMalformed: true);
  }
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
    'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\uFFFD™љ›њќћџ\u00A0ЎўЈ¤Ґ¦§Ё©Є«¬\u00AD®Ї°±Ііґµ¶·ё№є»јЅѕїАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя';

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
    this.aboutNodes = const [],
    required this.awards,
  });

  final String nick, title, group, avatarUrl, gender, city;
  final String registered, lastVisit, warnings, localTime;
  final int? karma, sitePosts, siteComments, reputation, topics, forumPosts;
  final List<WebDevice> devices;
  final List<WebContact> contacts;
  final String about;

  /// Блок «О себе» в виде дерева [BbNode] с кликабельными ссылками, спойлерами и BBCode.
  final List<BbNode> aboutNodes;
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
      r'''<div[^>]+class="[^"]*photo[^"]*"[^>]*>.*?<img\b[^>]+(?:data-src|src)=["']([^"']+)["']''',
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
      r'id="user-profile-\d+-device-list"[^>]*>(.*?)</ul>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    if (devList != null) {
      for (final m in RegExp(
        r'<li>\s*<a href="(.*?)"[^>]*>(.*?)</a>\s*(?:\((.*?)\))?\s*</li>',
        dotAll: true,
      ).allMatches(devList)) {
        final name = t(m.group(2));
        final url = _abs4pdaUrl(_unescape(m.group(1)!));
        // Пропускаем пустые заглушки `<a href="https://4pda.to/devdb/"></a>`.
        if (name.isEmpty) continue;
        devices.add(WebDevice(name, url, t(m.group(3))));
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

    String aboutRaw = '';
    final aboutOpen = RegExp(
      r'<div\b[^>]*class="[^"]*div-custom-about[^"]*"[^>]*>',
      caseSensitive: false,
    ).firstMatch(html);
    if (aboutOpen != null) {
      final aboutEnd = _findBalancedDivEnd(html, aboutOpen.end);
      aboutRaw = html.substring(
        aboutOpen.end,
        aboutEnd >= 6 ? aboutEnd - 6 : aboutEnd,
      );
    }
    final aboutPlain = t(aboutRaw);
    final List<BbNode> aboutNodes;
    if (aboutRaw.trim().isEmpty) {
      aboutNodes = const [];
    } else if (aboutRaw.contains('<')) {
      aboutNodes = htmlToBb(parseHtmlFragment(aboutRaw));
    } else {
      aboutNodes = parseBbcode(aboutPlain);
    }

    return WebProfile(
      nick: t(nickM.group(1)),
      title: t(title),
      group: t(group),
      avatarUrl: () {
        final u = siteImageUrl(_unescape(avatar ?? '')) ?? '';
        return isBlankAvatarUrl(u) ? '' : u;
      }(),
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
      about: aboutPlain,
      aboutNodes: aboutNodes,
      awards: awards,
    );
  }
}

// --------------------------------------------------- редактирование профиля

enum ProfileFieldKind { text, password, multiline, select, checkbox }

class ProfileSelectOption {
  const ProfileSelectOption(this.value, this.label);
  final String value, label;
}

class ProfileFormField {
  const ProfileFormField({
    required this.name,
    required this.label,
    required this.value,
    required this.kind,
    this.options = const [],
    this.checkedValue = '1',
    this.checked = false,
  });

  final String name, label, value, checkedValue;
  final ProfileFieldKind kind;
  final List<ProfileSelectOption> options;
  final bool checked;
}

/// Форма редактирования профиля, подписи или смены пароля из `act=UserCP`.
class ProfileEditForm {
  const ProfileEditForm({
    required this.code,
    required this.actionUrl,
    required this.hiddenFields,
    required this.fields,
    this.title = '',
  });

  final String code, actionUrl, title;
  final Map<String, String> hiddenFields;
  final List<ProfileFormField> fields;

  /// Ключ набора полей для обнаружения дублирующихся форм (например, если
  /// `CODE=22` перенаправил на ту же страницу, что и `CODE=01`).
  String get fieldSignature => fields.map((f) => f.name).join(',');

  static String? _attr(String attrs, String name) {
    final m = RegExp(
      '(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
      caseSensitive: false,
    ).firstMatch(attrs);
    if (m == null) return null;
    return _unescape(m.group(1) ?? m.group(2) ?? m.group(3) ?? '');
  }

  /// Ищет подпись поля перед позицией [pos] в HTML формы (работает и с
  /// вложенными IPB-таблицами `<td>`, и с `<dl><dt>`, и с `<ul><li><span class="title">`).
  static String _labelBefore(
    String formHtml,
    int pos,
    String? id,
    Map<String, String> labelsById,
    String placeholder,
  ) {
    if (id != null && id.isNotEmpty) {
      final byId = labelsById[id];
      if (byId != null && byId.isNotEmpty) return byId;
    }
    final start = (pos - 900).clamp(0, pos);
    final before = formHtml.substring(start, pos);

    // 1. Последний `<label>...</label>` или `<span class="title">...</span>` или `<dt>...</dt>`
    final explicit =
        RegExp(
          r'<(?:label|dt)\b[^>]*>(.*?)</(?:label|dt)>|<span\b[^>]*class=["\x27][^"\x27]*title[^"\x27]*["\x27][^>]*>(.*?)</span>',
          dotAll: true,
          caseSensitive: false,
        ).allMatches(before).toList();
    if (explicit.isNotEmpty) {
      final last = explicit.last;
      // Только если между подписью и нашим полем нет другого input/select/textarea
      final between = before.substring(last.end);
      if (!RegExp(
        r'<(?:input|select|textarea)\b',
        caseSensitive: false,
      ).hasMatch(between)) {
        final raw = last.group(1) ?? last.group(2) ?? '';
        final cleaned = _cleanLabel(_text(raw));
        if (cleaned.isNotEmpty) return cleaned;
      }
    }

    // 2. Предыдущая ячейка таблицы `<td>Подпись</td><td><input ...>`
    final tdMatches =
        RegExp(
          r'<td\b[^>]*>(.*?)</td>',
          dotAll: true,
          caseSensitive: false,
        ).allMatches(before).toList();
    if (tdMatches.isNotEmpty) {
      final lastTd = tdMatches.last;
      final between = before.substring(lastTd.end);
      if (!RegExp(
        r'<(?:input|select|textarea)\b',
        caseSensitive: false,
      ).hasMatch(between)) {
        final inner = lastTd.group(1)!;
        if (!RegExp(
          r'<(?:input|select|textarea|table)\b',
          caseSensitive: false,
        ).hasMatch(inner)) {
          final cleaned = _cleanLabel(_text(inner));
          if (cleaned.isNotEmpty) return cleaned;
        }
      }
    }

    if (placeholder.isNotEmpty) return _cleanLabel(placeholder);
    return '';
  }

  static String _cleanLabel(String raw) {
    final s =
        raw
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAll(RegExp(r'[:*]+\s*$'), '')
            .trim();
    if (s.length <= 72) return s;
    return '${s.substring(0, 72)}…';
  }

  static ProfileEditForm? parse(String html, {required String code}) {
    final forms = parseAll(html, code: code);
    if (forms.isEmpty) return null;
    // Предпочитаем форму с наибольшим числом редактируемых полей (а не форму поиска/блокнота).
    forms.sort((a, b) => b.fields.length.compareTo(a.fields.length));
    return forms.first;
  }

  /// Разбирает все POST-формы `UserCP` на странице (независимо от вложенности
  /// таблиц `<table>`, списков `<ul>` или `<div>`).
  static List<ProfileEditForm> parseAll(String html, {required String code}) {
    final out = <ProfileEditForm>[];
    for (final fm in RegExp(
      r'<form\b([^>]*)>(.*?)</form>',
      dotAll: true,
      caseSensitive: false,
    ).allMatches(html)) {
      final fAttrs = fm.group(1)!;
      final formHtml = fm.group(2)!;
      final method = (_attr(fAttrs, 'method') ?? '').toLowerCase();
      final actionRaw = _attr(fAttrs, 'action') ?? '';
      final lowForm = '$fAttrs $formHtml'.toLowerCase();
      if (method == 'get' || lowForm.contains('act=search')) continue;
      final looksProfileForm =
          lowForm.contains('usercp') ||
          lowForm.contains('auth_key') ||
          lowForm.contains('location') ||
          lowForm.contains('member_title') ||
          lowForm.contains('current_pass') ||
          lowForm.contains('new_pass') ||
          lowForm.contains('interests') ||
          lowForm.contains('signature') ||
          lowForm.contains('bday') ||
          lowForm.contains('field_');
      if (!looksProfileForm) continue;

      final actionUrl = _abs4pdaUrl(
        actionRaw.isEmpty ? 'https://4pda.to/forum/index.php' : actionRaw,
      );

      final hidden = <String, String>{};
      final labelsById = <String, String>{};
      for (final lm in RegExp(
        r'<label\b([^>]*)>(.*?)</label>',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(formHtml)) {
        final forId = _attr(lm.group(1)!, 'for');
        if (forId != null && forId.isNotEmpty) {
          final txt = _cleanLabel(_text(lm.group(2)!));
          if (txt.isNotEmpty) labelsById[forId] = txt;
        }
      }

      final fields = <ProfileFormField>[];
      final seenNames = <String>{};
      final radioGroups = <String, List<ProfileSelectOption>>{};
      final radioSelected = <String, String>{};
      final radioLabels = <String, String>{};
      final radioOrder = <String>[];

      // Обходим ВСЕ контролы формы в точном порядке документа!
      final controlRe = RegExp(
        r'<textarea\b([^>]*)>(.*?)</textarea>|<select\b([^>]*)>(.*?)</select>|<input\b([^>]*)>',
        dotAll: true,
        caseSensitive: false,
      );
      for (final cm in controlRe.allMatches(formHtml)) {
        // 1. <textarea>
        if (cm.group(1) != null) {
          final attrs = cm.group(1)!;
          final name = _attr(attrs, 'name') ?? '';
          if (name.isEmpty || !seenNames.add(name)) continue;
          final id = _attr(attrs, 'id');
          final ph = _attr(attrs, 'placeholder') ?? _attr(attrs, 'title') ?? '';
          final lbl = _labelBefore(formHtml, cm.start, id, labelsById, ph);
          fields.add(
            ProfileFormField(
              name: name,
              label: _friendlyProfileLabel(name, lbl),
              value: _unescape(cm.group(2)!),
              kind: ProfileFieldKind.multiline,
            ),
          );
          continue;
        }

        // 2. <select>
        if (cm.group(3) != null) {
          final attrs = cm.group(3)!;
          final name = _attr(attrs, 'name') ?? '';
          if (name.isEmpty || !seenNames.add(name)) continue;
          final id = _attr(attrs, 'id');
          final ph = _attr(attrs, 'title') ?? '';
          final lbl = _labelBefore(formHtml, cm.start, id, labelsById, ph);
          final options = <ProfileSelectOption>[];
          var selected = '';
          for (final opt in RegExp(
            r'<option\b([^>]*)>(.*?)</option>',
            dotAll: true,
            caseSensitive: false,
          ).allMatches(cm.group(4)!)) {
            final oa = opt.group(1)!;
            final v = _attr(oa, 'value') ?? _text(opt.group(2)!);
            final optLbl = _text(opt.group(2)!);
            options.add(ProfileSelectOption(v, optLbl));
            if (oa.toLowerCase().contains('selected')) {
              selected = v;
            }
          }
          if (selected.isEmpty && options.isNotEmpty) {
            selected = options.first.value;
          }
          if (options.isNotEmpty) {
            fields.add(
              ProfileFormField(
                name: name,
                label: _friendlyProfileLabel(name, lbl),
                value: selected,
                kind: ProfileFieldKind.select,
                options: options,
              ),
            );
          }
          continue;
        }

        // 3. <input>
        final attrs = cm.group(5) ?? '';
        final type = (_attr(attrs, 'type') ?? 'text').toLowerCase();
        final name = _attr(attrs, 'name') ?? '';
        if (name.isEmpty) continue;
        final val = _attr(attrs, 'value') ?? '';
        if (type == 'hidden') {
          hidden[name] = val;
          continue;
        }
        if (type == 'submit' ||
            type == 'button' ||
            type == 'image' ||
            type == 'reset' ||
            type == 'file') {
          continue;
        }
        final id = _attr(attrs, 'id');
        final ph = _attr(attrs, 'placeholder') ?? _attr(attrs, 'title') ?? '';

        if (type == 'radio') {
          if (!radioGroups.containsKey(name)) {
            radioGroups[name] = [];
            radioOrder.add(name);
            radioLabels[name] = _labelBefore(
              formHtml,
              cm.start,
              id,
              labelsById,
              ph,
            );
          }
          final optLabel =
              (id != null ? labelsById[id] : null) ??
              (ph.isNotEmpty ? ph : val);
          radioGroups[name]!.add(ProfileSelectOption(val, optLabel));
          if (attrs.toLowerCase().contains('checked')) {
            radioSelected[name] = val;
          }
          continue;
        }

        if (!seenNames.add(name)) continue;
        final lbl = _labelBefore(formHtml, cm.start, id, labelsById, ph);

        if (type == 'checkbox') {
          final isChecked = attrs.toLowerCase().contains('checked');
          fields.add(
            ProfileFormField(
              name: name,
              label: _friendlyProfileLabel(name, lbl),
              value: isChecked ? (val.isEmpty ? '1' : val) : '',
              checkedValue: val.isEmpty ? '1' : val,
              checked: isChecked,
              kind: ProfileFieldKind.checkbox,
            ),
          );
          continue;
        }

        if (type == 'password') {
          fields.add(
            ProfileFormField(
              name: name,
              label: _friendlyProfileLabel(name, lbl),
              value: '',
              kind: ProfileFieldKind.password,
            ),
          );
          continue;
        }

        if (type == 'text' ||
            type == 'url' ||
            type == 'email' ||
            type == 'number' ||
            type == 'tel' ||
            type == 'date') {
          fields.add(
            ProfileFormField(
              name: name,
              label: _friendlyProfileLabel(name, lbl),
              value: val,
              kind: ProfileFieldKind.text,
            ),
          );
        }
      }

      for (final name in radioOrder) {
        final opts = radioGroups[name]!;
        if (opts.isEmpty || !seenNames.add(name)) continue;
        fields.add(
          ProfileFormField(
            name: name,
            label: _friendlyProfileLabel(name, radioLabels[name] ?? ''),
            value: radioSelected[name] ?? opts.first.value,
            kind: ProfileFieldKind.select,
            options: opts,
          ),
        );
      }

      if (fields.isEmpty) continue;
      final formTitle = _text(
        RegExp(
              r'<(?:h2|h3|div[^>]*class="[^"]*(?:maintitle|formsubtitle)[^"]*")[^>]*>(.*?)</(?:h2|h3|div)>',
              dotAll: true,
              caseSensitive: false,
            ).firstMatch(formHtml)?.group(1) ??
            '',
      );
      out.add(
        ProfileEditForm(
          code: hidden['CODE'] ?? code,
          actionUrl: actionUrl,
          hiddenFields: hidden,
          fields: fields,
          title: formTitle,
        ),
      );
    }
    return out;
  }
}

/// Набор форм редактирования профиля (личные данные + опционально отдельная
/// подпись + смена пароля). Дублирующиеся формы автоматически отбрасываются.
class UserProfileForms {
  const UserProfileForms({
    this.personalInfo,
    this.signature,
    this.password,
    this.extraForms = const [],
  });

  final ProfileEditForm? personalInfo;
  final ProfileEditForm? signature;
  final ProfileEditForm? password;
  final List<ProfileEditForm> extraForms;

  bool get isEmpty =>
      personalInfo == null &&
      signature == null &&
      password == null &&
      extraForms.isEmpty;
}

String _friendlyProfileLabel(String name, String rowLabel) {
  final known = switch (name.toLowerCase()) {
    'post' || 'signature' || 'sig' => 'Подпись',
    'notes' => 'Личный блокнот',
    'member_title' || 'title' => 'Звание / статус',
    'location' || 'city' || 'gorod' => 'Город / местоположение',
    'website' || 'site' || 'url' => 'Веб-сайт',
    'interests' || 'about' || 'aboutme' || 'custom_about' => 'О себе',
    'day' || 'bday_day' => 'День рождения (число)',
    'month' || 'bday_month' => 'Месяц рождения',
    'year' || 'bday_year' => 'Год рождения',
    'gender' || 'sex' => 'Пол',
    'time_offset' || 'timezone' || 'u_timezone' => 'Часовой пояс',
    'dst' || 'dst_correction' => 'Летнее время (DST)',
    'icq_number' || 'icq' => 'ICQ',
    'aim_name' || 'telegram' => 'Telegram / AIM',
    'yahoo' => 'Yahoo',
    'msnname' || 'jabber' => 'Jabber / MSN',
    'current_pass' || 'cur_pass' || 'old_pass' => 'Текущий пароль',
    'new_pass_1' || 'new_pass' || 'pass1' => 'Новый пароль',
    'new_pass_2' || 'pass2' => 'Подтверждение нового пароля',
    'in_email_1' || 'email' => 'Новый E-mail',
    'in_email_2' => 'Подтверждение E-mail',
    _ => null,
  };
  if (known != null) return known;
  if (rowLabel.isNotEmpty) return rowLabel;
  return name;
}

/// Загрузить форму редактирования профиля (`code: '01'` — личные данные,
/// `code: '22'` — подпись, `code: '28'` — смена пароля).
Future<ProfileEditForm> fetchUserCpForm(
  WebSession s, {
  String code = '01',
}) async {
  final url = 'https://4pda.to/forum/index.php?act=UserCP&CODE=$code';
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    throw WebSiteException(
      extractSiteErrorMessage(page.html) ?? 'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  if (!page.loggedIn) {
    throw const WebSiteException(
      'Веб-сессия не авторизована на сайте. Перезайдите в аккаунт.',
    );
  }
  final form = ProfileEditForm.parse(page.html, code: code);
  if (form == null) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(
      err ?? 'Не удалось загрузить форму редактирования профиля',
    );
  }
  return form;
}

/// Загрузить объединённый набор форм редактирования профиля (личные данные,
/// подпись — только если она отличается от личных данных, и смена пароля).
Future<UserProfileForms> fetchUserProfileForms(WebSession s) async {
  Future<List<ProfileEditForm>> load(String code) async {
    try {
      final page = await fetchWebPage(
        s,
        'https://4pda.to/forum/index.php?act=UserCP&CODE=$code',
      );
      if (page.status != 200 || !page.loggedIn) return const [];
      return ProfileEditForm.parseAll(page.html, code: code);
    } catch (_) {
      return const [];
    }
  }

  final results = await Future.wait([load('01'), load('22'), load('28')]);
  final seenSigs = <String>{};

  ProfileEditForm? pickFirst(List<ProfileEditForm> list) {
    final sorted = [...list]
      ..sort((a, b) => b.fields.length.compareTo(a.fields.length));
    for (final f in sorted) {
      if (seenSigs.add(f.fieldSignature)) return f;
    }
    return null;
  }

  final personal = pickFirst(results[0]);
  final sig = pickFirst(results[1]);
  final pass = pickFirst(results[2]);
  final extras = <ProfileEditForm>[
    for (final f in [...results[0], ...results[1]])
      if (seenSigs.add(f.fieldSignature)) f,
  ];

  final bundle = UserProfileForms(
    personalInfo: personal,
    signature: sig,
    password: pass,
    extraForms: extras,
  );
  if (bundle.isEmpty) {
    throw const WebSiteException(
      'Не удалось загрузить настройки профиля. Проверьте вход в аккаунт.',
    );
  }
  return bundle;
}

/// Сохранить изменения профиля (`act=UserCP`) на сервере 4PDA в Windows-1251.
Future<void> submitUserCpForm(
  WebSession s,
  ProfileEditForm form,
  Map<String, String> values, {
  Duration timeout = const Duration(seconds: 22),
}) async {
  final merged = <String, String>{...form.hiddenFields};
  for (final e in values.entries) {
    merged[e.key] = e.value;
  }
  final parts = <String>[];
  for (final e in merged.entries) {
    parts.add(
      '${Uri.encodeQueryComponent(e.key)}=${encodeFormCp1251(e.value)}',
    );
  }
  final payload = parts.join('&');
  final uri = _normalizeUri(form.actionUrl);
  if (!isFourpdaHost(uri.host)) {
    throw ArgumentError('запрещённый адрес: $uri');
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.postUrl(uri).timeout(timeout);
    req.followRedirects = false;
    req.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/x-www-form-urlencoded',
    );
    req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
    req.headers.set(
      HttpHeaders.refererHeader,
      'https://4pda.to/forum/index.php?act=UserCP&CODE=${form.code}',
    );
    req.headers.set(
      HttpHeaders.cookieHeader,
      'member_id=${s.memberId}; pass_hash=${s.passHash.trim()}',
    );
    req.write(payload);
    final res = await req.close().timeout(timeout);
    final raw = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      raw.addAll(chunk);
    }
    if (res.statusCode >= 300 && res.statusCode < 400) return;
    final html = decodeWebBody(
      raw,
      res.headers.value(HttpHeaders.contentTypeHeader),
    );
    final err = extractSiteErrorMessage(html);
    if (err != null) {
      throw WebSiteException(
        err,
        statusCode: res.statusCode,
        isCloudflare: isCloudflareChallenge(html),
      );
    }
    if (res.statusCode != 200) {
      throw WebSiteException(
        'Не удалось сохранить профиль (HTTP ${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
  } finally {
    client.close(force: true);
  }
}

// ---------------------------------------------------------------- репутация

class WebReputationEntry {
  const WebReputationEntry({
    required this.id,
    required this.authorId,
    required this.authorNick,
    required this.whereTitle,
    required this.whereUrl,
    required this.reason,
    this.reasonNodes = const [],
    required this.isPositive,
    required this.iconUrl,
    required this.date,
  });

  final int id, authorId;
  final String authorNick, whereTitle, whereUrl, reason, iconUrl, date;
  final List<BbNode> reasonNodes;
  final bool? isPositive;
}

class WebReputationPage {
  const WebReputationPage({
    required this.title,
    required this.offset,
    required this.pageSize,
    required this.totalPages,
    required this.entries,
    this.positiveTotal,
    this.negativeTotal,
    this.mode = 'to',
  });

  final String title, mode;
  final int offset, pageSize, totalPages;
  final int? positiveTotal, negativeTotal;
  final List<WebReputationEntry> entries;

  int get page => offset ~/ pageSize + 1;
  bool get hasNext => page < totalPages;

  /// Общее количество плюсов (из заголовка `[+N/-M]` или по записям страницы).
  int get positiveCount =>
      positiveTotal ?? entries.where((e) => e.isPositive == true).length;

  /// Общее количество минусов (из заголовка `[+N/-M]` или по записям страницы).
  int get negativeCount =>
      negativeTotal ?? entries.where((e) => e.isPositive == false).length;

  /// Разбор страницы `index.php?act=rep&view=history&mid=ID`.
  static WebReputationPage? parse(
    String html, {
    int offset = 0,
    String mode = 'to',
  }) {
    final rows =
        RegExp(
          r'<tr id="rep-row-(\d+)">(.*?)</tr>',
          dotAll: true,
        ).allMatches(html).toList();
    if (rows.isEmpty &&
        !html.contains('ipbtable') &&
        !html.contains('borderwrap') &&
        !html.contains('История репутации')) {
      return null;
    }

    final title =
        _text(
          RegExp(
                r'<title>(.*?)</title>',
                dotAll: true,
              ).firstMatch(html)?.group(1) ??
              '',
        ).replaceAll(RegExp(r'\s*-\s*4PDA\s*$'), '').trim();

    // Итоги плюсов/минусов в заголовке таблицы: `[+6157/-20]`
    final totalsM = RegExp(r'\[\s*\+(\d+)\s*/\s*-(\d+)\s*\]').firstMatch(html);
    final positiveTotal = int.tryParse(totalsM?.group(1) ?? '');
    final negativeTotal = int.tryParse(totalsM?.group(2) ?? '');

    const pageSize = 100;
    var maxOffset = offset;
    for (final m in RegExp(r'''act=rep[^"']*?st=(\d+)''').allMatches(html)) {
      final v = int.tryParse(m.group(1)!) ?? 0;
      if (v > maxOffset) maxOffset = v;
    }
    final totalPages = maxOffset ~/ pageSize + 1;

    final entries = <WebReputationEntry>[];
    for (final row in rows) {
      final id = int.tryParse(row.group(1)!) ?? 0;
      final cells = [
        for (final c in RegExp(
          r'<td[^>]*>(.*?)</td>',
          dotAll: true,
        ).allMatches(row.group(2)!))
          c.group(1)!,
      ];
      if (cells.length < 5) continue;

      final authorM = RegExp(
        r'showuser=(\d+)[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(cells[0]);
      final authorId = int.tryParse(authorM?.group(1) ?? '') ?? 0;
      final authorNick =
          authorM != null ? _text(authorM.group(2)!) : _text(cells[0]);

      final whereLink = RegExp(
        r'href="([^"]+)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(cells[1]);
      final whereUrl =
          whereLink != null ? _abs4pdaUrl(_unescape(whereLink.group(1)!)) : '';
      final whereTitle =
          whereLink != null ? _text(whereLink.group(2)!) : _text(cells[1]);

      final reason = _text(cells[2]);
      final reasonNodes =
          cells[2].trim().isEmpty
              ? const <BbNode>[]
              : htmlToBb(parseHtmlFragment(cells[2]));
      final iconRaw =
          RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(cells[3])?.group(1) ??
          '';
      final iconUrl = _abs4pdaUrl(_unescape(iconRaw));
      bool? positive;
      if (iconUrl.contains('as6yyv94W6OwShX3vkKDjype1cLohJOm7mf') ||
          iconUrl.contains('up') ||
          iconUrl.contains('plus')) {
        positive = true;
      } else if (iconUrl.contains('as6yYDz23HsWsWPr0Lbsa0RAXDSO10s0nTqwgqI') ||
          iconUrl.contains('down') ||
          iconUrl.contains('minus')) {
        positive = false;
      }
      final date = _text(cells[4]);
      entries.add(
        WebReputationEntry(
          id: id,
          authorId: authorId,
          authorNick: authorNick,
          whereTitle: whereTitle,
          whereUrl: whereUrl,
          reason: reason,
          reasonNodes: reasonNodes,
          isPositive: positive,
          iconUrl: iconUrl,
          date: date,
        ),
      );
    }
    return WebReputationPage(
      title: title,
      offset: offset,
      pageSize: pageSize,
      totalPages: totalPages,
      entries: entries,
      positiveTotal: positiveTotal,
      negativeTotal: negativeTotal,
      mode: mode,
    );
  }
}

Future<WebReputationPage> fetchReputationPage(
  WebSession? s,
  int memberId, {
  int offset = 0,
  String mode = 'to',
  String order = 'desc',
}) async {
  final buf = StringBuffer(
    'https://4pda.to/forum/index.php?act=rep&view=history&mid=$memberId',
  );
  if (mode == 'from') buf.write('&mode=from');
  if (order == 'asc') buf.write('&order=asc');
  if (offset > 0) buf.write('&st=$offset');
  final page = await fetchWebPage(s, buf.toString());
  if (page.status != 200) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(
      err ?? 'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  final parsed = WebReputationPage.parse(page.html, offset: offset, mode: mode);
  if (parsed == null) {
    final err = extractSiteErrorMessage(page.html);
    if (err != null) throw WebSiteException(err, statusCode: page.status);
    return WebReputationPage(
      title: 'Репутация',
      offset: offset,
      pageSize: 100,
      totalPages: 1,
      entries: const [],
      positiveTotal: 0,
      negativeTotal: 0,
      mode: mode,
    );
  }
  return parsed;
}

/// Поиск только плюсов (`positive: true`) или только минусов (`positive: false`)
/// по нескольким страницам истории репутации (4PDA не фильтрует +/- на сервере).
Future<WebReputationPage> fetchReputationFiltered(
  WebSession? s,
  int memberId, {
  required bool positive,
  String mode = 'to',
  String order = 'desc',
  int startPage = 1,
  int maxPages = 10,
  void Function(int scanned, int total)? onProgress,
}) async {
  final first = await fetchReputationPage(
    s,
    memberId,
    offset: (startPage - 1) * 100,
    mode: mode,
    order: order,
  );
  final matched = <WebReputationEntry>[
    for (final e in first.entries)
      if (e.isPositive == positive) e,
  ];
  final targetTotal = positive ? first.positiveTotal : first.negativeTotal;
  final pagesToScan = (first.totalPages - startPage + 1).clamp(1, maxPages);
  onProgress?.call(1, pagesToScan);

  var scanned = 1;
  var curPage = startPage + 1;
  while (scanned < pagesToScan &&
      curPage <= first.totalPages &&
      matched.length < 100 &&
      (targetTotal == null || matched.length < targetTotal)) {
    try {
      final next = await fetchReputationPage(
        s,
        memberId,
        offset: (curPage - 1) * 100,
        mode: mode,
        order: order,
      );
      for (final e in next.entries) {
        if (e.isPositive == positive) matched.add(e);
      }
      scanned++;
      curPage++;
      onProgress?.call(scanned, pagesToScan);
    } catch (_) {
      break;
    }
  }

  return WebReputationPage(
    title: first.title,
    offset: (startPage - 1) * 100,
    pageSize: first.pageSize,
    totalPages: first.totalPages,
    entries: matched,
    positiveTotal: first.positiveTotal,
    negativeTotal: first.negativeTotal,
    mode: mode,
  );
}

/// Поднять ([positive] = true) или понизить ([positive] = false) репутацию
/// пользователя [memberId] (опционально за конкретный пост [postId]).
Future<String> voteReputation({
  required WebSession session,
  required int memberId,
  required bool positive,
  required String reason,
  int? postId,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final msg = reason.trim();
  if (msg.isEmpty) {
    throw const WebSiteException('Укажите причину изменения репутации');
  }
  if (memberId <= 0) {
    throw const WebSiteException('Неверный ID пользователя');
  }
  if (memberId == session.memberId) {
    throw const WebSiteException('Нельзя изменять репутацию самому себе');
  }

  final winType = positive ? 'win_add' : 'win_minus';
  final voteType = positive ? 'add' : 'minus';
  final postQuery = (postId != null && postId > 0) ? '&p=$postId' : '';

  // 1. Загружаем окно голосования (`view=win_add|win_minus`), чтобы проверить
  // права и получить скрытые поля формы (`auth_key` и т. д.).
  final winUrl =
      'https://4pda.to/forum/index.php?act=rep&view=$winType&mid=$memberId$postQuery';
  var winPage = await fetchWebPage(session, winUrl, timeout: timeout);
  if (winPage.status != 200) {
    winPage = await fetchWebPage(
      session,
      'https://4pda.to/forum/index.php?act=rep&type=$winType&mid=$memberId$postQuery',
      timeout: timeout,
    );
  }
  final winErr = extractSiteErrorMessage(winPage.html);
  if (winErr != null) {
    throw WebSiteException(
      winErr,
      statusCode: winPage.status,
      isCloudflare: isCloudflareChallenge(winPage.html),
    );
  }

  final formM =
      RegExp(
        r'<form\b([^>]*)>(.*?)</form>',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(winPage.html).where((m) {
        final body = m.group(0)!.toLowerCase();
        return body.contains('act=rep') ||
            body.contains('name="act"') ||
            body.contains('message');
      }).firstOrNull;

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    late HttpClientResponse res;
    if (formM != null) {
      final formHtml = formM.group(0)!;
      final actionRaw =
          RegExp(
            r'action=["\x27]([^"\x27]+)["\x27]',
            caseSensitive: false,
          ).firstMatch(formHtml)?.group(1) ??
          'https://4pda.to/forum/index.php';
      final fields = <String, String>{};
      for (final hm in RegExp(
        r'<input\b[^>]*type=["\x27]hidden["\x27][^>]*>',
        caseSensitive: false,
      ).allMatches(formHtml)) {
        final tag = hm.group(0)!;
        final n = RegExp(
          r'name=["\x27]([^"\x27]+)["\x27]',
          caseSensitive: false,
        ).firstMatch(tag)?.group(1);
        final v =
            RegExp(
              r'value=["\x27]([^"\x27]*)["\x27]',
              caseSensitive: false,
            ).firstMatch(tag)?.group(1) ??
            '';
        if (n != null && n.isNotEmpty) fields[n] = _unescape(v);
      }
      fields.putIfAbsent('act', () => 'rep');
      fields.putIfAbsent('type', () => voteType);
      fields.putIfAbsent('mid', () => '$memberId');
      if (postId != null && postId > 0) {
        fields.putIfAbsent('p', () => '$postId');
      }
      fields['message'] = msg;
      final payload = [
        for (final e in fields.entries)
          '${Uri.encodeQueryComponent(e.key)}=${encodeFormCp1251(e.value)}',
      ].join('&');
      final req = await client
          .postUrl(_normalizeUri(_abs4pdaUrl(_unescape(actionRaw))))
          .timeout(timeout);
      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded',
      );
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
      req.headers.set(HttpHeaders.refererHeader, winUrl);
      req.headers.set(
        HttpHeaders.cookieHeader,
        'member_id=${session.memberId}; pass_hash=${session.passHash.trim()}',
      );
      req.write(payload);
      res = await req.close().timeout(timeout);
    } else {
      // 2. Прямой AJAX-запрос 4PDA: `act=rep&type=add|minus&mid=ID&p=PID&message=...`
      final directUrl =
          'https://4pda.to/forum/index.php?act=rep&type=$voteType&mid=$memberId$postQuery&message=${encodeFormCp1251(msg)}&xhr=1';
      final req = await client.getUrl(Uri.parse(directUrl)).timeout(timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
      req.headers.set('X-Requested-With', 'XMLHttpRequest');
      req.headers.set(
        HttpHeaders.refererHeader,
        postId != null && postId > 0
            ? 'https://4pda.to/forum/index.php?act=findpost&pid=$postId'
            : 'https://4pda.to/forum/index.php?showuser=$memberId',
      );
      req.headers.set(
        HttpHeaders.cookieHeader,
        'member_id=${session.memberId}; pass_hash=${session.passHash.trim()}',
      );
      res = await req.close().timeout(timeout);
    }

    final raw = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      raw.addAll(chunk);
    }
    if (res.statusCode >= 300 && res.statusCode < 400) {
      return positive ? 'Репутация повышена' : 'Репутация понижена';
    }
    final html = decodeWebBody(
      raw,
      res.headers.value(HttpHeaders.contentTypeHeader),
    );
    final err = extractSiteErrorMessage(html);
    if (err != null) {
      throw WebSiteException(
        err,
        statusCode: res.statusCode,
        isCloudflare: isCloudflareChallenge(html),
      );
    }
    final low = html.toLowerCase();
    if (low.contains('уже меняли') ||
        low.contains('нельзя') ||
        low.contains('недостаточно') ||
        low.contains('ошибка')) {
      final cleaned = _text(html).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isNotEmpty && cleaned.length < 300) {
        throw WebSiteException(cleaned, statusCode: res.statusCode);
      }
    }
    if (res.statusCode != 200) {
      throw WebSiteException(
        'Не удалось изменить репутацию (HTTP ${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    return positive ? 'Репутация повышена' : 'Репутация понижена';
  } finally {
    client.close(force: true);
  }
}

// -------------------------------------------------------------------- DevDB

class DevDbSpecRow {
  const DevDbSpecRow(this.label, this.value);
  final String label, value;
}

class DevDbSection {
  const DevDbSection(this.title, this.rows);
  final String title;
  final List<DevDbSpecRow> rows;
}

class DevDbLink {
  const DevDbLink(this.title, this.url);
  final String title, url;
}

class DevDbPhoto {
  const DevDbPhoto({required this.thumbUrl, required this.fullUrl});
  final String thumbUrl, fullUrl;
}

class DevDbRatingCriterion {
  const DevDbRatingCriterion({
    required this.name,
    required this.score,
    required this.label,
    this.votes = 0,
  });
  final String name, label;
  final int score, votes;
}

class DevDbReview {
  const DevDbReview({
    required this.author,
    required this.authorId,
    required this.date,
    required this.score,
    required this.text,
    this.likes = 0,
    this.dislikes = 0,
    this.criteria = const [],
  });
  final String author, date, score, text;
  final int authorId, likes, dislikes;
  final List<DevDbRatingCriterion> criteria;
}

class DevDbArticleItem {
  const DevDbArticleItem({
    required this.title,
    required this.url,
    this.updated = '',
    this.description = '',
  });
  final String title, url, updated, description;
}

/// Карточка устройства со страницы `https://4pda.to/devdb/<slug>`, включая
/// вкладки: характеристики, фотогалерея, отзывы, обсуждения, прошивки и публикации.
class WebDevDbDevice {
  const WebDevDbDevice({
    required this.name,
    required this.rating,
    required this.ratingText,
    required this.imageUrl,
    required this.sections,
    required this.topics,
    this.gallery = const [],
    this.ratingCriteria = const [],
    this.reviews = const [],
    this.discussions = const [],
    this.firmware = const [],
    this.publications = const [],
    this.wantCount,
    this.reviewsTotal = 0,
    this.addCommentUrl = '',
  });

  final String name, rating, ratingText, imageUrl, addCommentUrl;
  final List<DevDbSection> sections;
  final List<DevDbLink> topics;
  final List<DevDbPhoto> gallery;
  final List<DevDbRatingCriterion> ratingCriteria;
  final List<DevDbReview> reviews;
  final List<DevDbArticleItem> discussions;
  final List<DevDbArticleItem> firmware;
  final List<DevDbArticleItem> publications;
  final int? wantCount;
  final int reviewsTotal;

  static String _tabSlice(String html, String id) {
    final open = RegExp(
      '<div\\b[^>]*\\bid="$id"[^>]*>',
      caseSensitive: false,
    ).firstMatch(html);
    if (open == null) return '';
    final end = _findBalancedDivEnd(html, open.end);
    return html.substring(open.end, end);
  }

  static List<DevDbArticleItem> _parseArticleList(String slice) {
    if (slice.isEmpty) return const [];
    final out = <DevDbArticleItem>[];
    final seen = <String>{};
    final ul = RegExp(
      r'<ul\b[^>]*class="[^"]*article-list[^"]*"[^>]*>(.*?)</ul>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(slice)?.group(1);
    if (ul == null) return const [];
    for (final li in RegExp(
      r'<li\b[^>]*>(.*?)</li>',
      dotAll: true,
      caseSensitive: false,
    ).allMatches(ul)) {
      final chunk = li.group(1)!;
      final a = RegExp(
        r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(chunk);
      if (a == null) continue;
      final url = _abs4pdaUrl(_unescape(a.group(1)!));
      final title = _text(a.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty || !seen.add(url)) continue;
      final upd = _text(
        RegExp(
              r'<div class="upd"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(chunk)?.group(1) ??
            '',
      );
      final desc = _text(
        RegExp(
              r'<div class="description"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(chunk)?.group(1) ??
            '',
      );
      out.add(
        DevDbArticleItem(
          title: title,
          url: url,
          updated: upd,
          description: desc,
        ),
      );
    }
    return out;
  }

  static List<DevDbRatingCriterion> _parseCriteria(String ulHtml) {
    final out = <DevDbRatingCriterion>[];
    for (final li in RegExp(
      r'<li\b[^>]*>(.*?)</li>',
      dotAll: true,
      caseSensitive: false,
    ).allMatches(ulHtml)) {
      final c = li.group(1)!;
      final name = _text(
        RegExp(
              r'<div class="name"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(c)?.group(1) ??
            '',
      );
      if (name.isEmpty) continue;
      final votes =
          int.tryParse(
            RegExp(
                  r'<div class="num"[^>]*>\s*\[?(\d+)\]?\s*</div>',
                ).firstMatch(c)?.group(1) ??
                '',
          ) ??
          0;
      final lineM = RegExp(
        r'<div class="line r(\d)"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(c);
      final score = int.tryParse(lineM?.group(1) ?? '') ?? 0;
      final label = _text(lineM?.group(2) ?? '');
      out.add(
        DevDbRatingCriterion(
          name: name,
          score: score,
          label: label,
          votes: votes,
        ),
      );
    }
    return out;
  }

  static WebDevDbDevice? parse(String html) {
    if (extractSiteErrorMessage(html) != null) return null;
    final hasProduct = html.contains('product-name');
    final hasSpecs =
        html.contains('specifications-list') ||
        html.contains('specifications-row');
    if (!hasProduct && !hasSpecs) return null;

    final h1 =
        RegExp(
          r'<h1[^>]*class="product-name"[^>]*>(.*?)</h1>',
          dotAll: true,
        ).firstMatch(html) ??
        RegExp(r'<h1[^>]*>(.*?)</h1>', dotAll: true).firstMatch(html);
    if (h1 == null) return null;
    final name = _text(h1.group(1)!).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return null;

    final ratingBlock = RegExp(
      r'<div class="rating[^"]*">.*?<div class="num">(.*?)</div>.*?<div class="text">(.*?)</div>',
      dotAll: true,
    ).firstMatch(html);
    final rating = _text(ratingBlock?.group(1) ?? '');
    final ratingText = _text(ratingBlock?.group(2) ?? '');

    final img =
        RegExp(r'IMG\s*:\s*"(https?://[^"]+)"').firstMatch(html)?.group(1) ??
        RegExp(
          r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
        ).firstMatch(html)?.group(1) ??
        '';

    // Фотогалерея устройства
    final gallery = <DevDbPhoto>[];
    final seenPhotos = <String>{};
    for (final gm in RegExp(
      r'<div[^>]*class="[^"]*item-gallery[^"]*"[^>]*>(.*?)</div>',
      dotAll: true,
    ).allMatches(html)) {
      for (final a in RegExp(
        r'<a[^>]+href="(https?://[^"]+)"[^>]*>.*?<img[^>]+src="(https?://[^"]+)"',
        dotAll: true,
      ).allMatches(gm.group(1)!)) {
        final full = _unescape(a.group(1)!);
        final thumb = _unescape(a.group(2)!);
        if (seenPhotos.add(full)) {
          gallery.add(DevDbPhoto(thumbUrl: thumb, fullUrl: full));
        }
      }
    }

    final sections = <DevDbSection>[];
    for (final sec in RegExp(
      r'<div class="specifications-list">\s*<h3 class="specifications-title">(.*?)</h3>(.*?)</div>',
      dotAll: true,
    ).allMatches(html)) {
      final title = _text(sec.group(1)!);
      final rows = <DevDbSpecRow>[];
      for (final r in RegExp(
        r'<dl class="specifications-row[^"]*">\s*<dt>(.*?)</dt>\s*<dd>(.*?)</dd>\s*</dl>',
        dotAll: true,
      ).allMatches(sec.group(2)!)) {
        final k = _text(r.group(1)!).replaceAll(RegExp(r':\s*$'), '').trim();
        final v = _text(r.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (k.isNotEmpty || v.isNotEmpty) rows.add(DevDbSpecRow(k, v));
      }
      if (rows.isNotEmpty) sections.add(DevDbSection(title, rows));
    }

    // Если подробных секций нет, забираем краткий список характеристик.
    if (sections.isEmpty) {
      final rows = <DevDbSpecRow>[];
      for (final r in RegExp(
        r'<dl class="specifications-row[^"]*">\s*<dt>(.*?)</dt>\s*<dd>(.*?)</dd>\s*</dl>',
        dotAll: true,
      ).allMatches(html)) {
        final k = _text(r.group(1)!).replaceAll(RegExp(r':\s*$'), '').trim();
        final v = _text(r.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (k.isNotEmpty || v.isNotEmpty) rows.add(DevDbSpecRow(k, v));
      }
      if (rows.isNotEmpty) sections.add(DevDbSection('Характеристики', rows));
    }

    // Вкладка «Отзывы» (`#comments`): сводка оценок + сами отзывы
    final commentsSlice = _tabSlice(html, 'comments');
    final summaryUl = RegExp(
      r'<ul class="reviews-list">(.*?)</ul>',
      dotAll: true,
    ).firstMatch(commentsSlice)?.group(1);
    final ratingCriteria =
        summaryUl == null
            ? const <DevDbRatingCriterion>[]
            : _parseCriteria(summaryUl);

    final reviews = <DevDbReview>[];
    final revListM = RegExp(
      r'<ul class="reviews">(.*?)</ul>\s*</div>',
      dotAll: true,
    ).firstMatch(commentsSlice);
    final revSource = revListM?.group(1) ?? commentsSlice;
    final revStarts =
        RegExp(
          r'<div class="frame toggle-box"[^>]*id="comment-(\d+)"[^>]*>',
          caseSensitive: false,
        ).allMatches(revSource).toList();
    for (var i = 0; i < revStarts.length; i++) {
      final beforeStart = i == 0 ? 0 : revStarts[i - 1].end;
      final prefix = revSource.substring(beforeStart, revStarts[i].start);
      final score = _text(
        RegExp(
              r'<div class="rating[^"]*">\s*<span class="num">(.*?)</span>',
              dotAll: true,
            ).allMatches(prefix).lastOrNull?.group(1) ??
            '',
      );
      final end =
          i + 1 < revStarts.length ? revStarts[i + 1].start : revSource.length;
      final block = revSource.substring(revStarts[i].end, end);
      final authorM = RegExp(
        r'<div class="name"[^>]*>\s*<a[^>]+showuser=(\d+)[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(block);
      final authorId = int.tryParse(authorM?.group(1) ?? '') ?? 0;
      final author =
          authorM != null
              ? _text(authorM.group(2)!)
              : _text(
                RegExp(
                      r'<div class="name"[^>]*>(.*?)</div>',
                      dotAll: true,
                    ).firstMatch(block)?.group(1) ??
                    '',
              );
      final date = _text(
        RegExp(
              r'<div class="date"[^>]*>(.*?)</div>',
              dotAll: true,
            ).firstMatch(block)?.group(1) ??
            '',
      );
      final textBox = RegExp(
        r'<div class="text-box"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(block)?.group(1);
      final bodyText = _text(textBox ?? '');
      final likes =
          int.tryParse(
            RegExp(
                  r'class="text-green"[^>]*>\s*да\s+(\d+)',
                ).firstMatch(block)?.group(1) ??
                '',
          ) ??
          0;
      final dislikes =
          int.tryParse(
            RegExp(
                  r'dislike/\d+[^>]*>\s*(\d+)\s+нет',
                ).firstMatch(block)?.group(1) ??
                '',
          ) ??
          0;
      final critUl = RegExp(
        r'<ul class="reviews-list w-toggle"[^>]*>(.*?)</ul>',
        dotAll: true,
      ).firstMatch(block)?.group(1);
      if (bodyText.isNotEmpty || author.isNotEmpty) {
        reviews.add(
          DevDbReview(
            author: author,
            authorId: authorId,
            date: date,
            score: score,
            text: bodyText,
            likes: likes,
            dislikes: dislikes,
            criteria: critUl == null ? const [] : _parseCriteria(critUl),
          ),
        );
      }
    }

    // Вкладки «Обсуждения», «Прошивки», «Публикации»
    final discussions = _parseArticleList(_tabSlice(html, 'discussions'));
    final firmware = _parseArticleList(_tabSlice(html, 'firmware'));
    final publications = _parseArticleList(_tabSlice(html, 'reviews'));

    final wantCount = int.tryParse(
      RegExp(r'Я его хочу\s*\((\d+)\)').firstMatch(html)?.group(1) ?? '',
    );
    final reviewsTotal =
        int.tryParse(
          RegExp(
                r'href="#comments"[^>]*>Отзывы\s*<span>(\d+)</span>',
              ).firstMatch(html)?.group(1) ??
              '',
        ) ??
        reviews.length;
    final addCommentUrl = _abs4pdaUrl(
      _unescape(
        RegExp(r'href="([^"]*/addcomment)"').firstMatch(html)?.group(1) ?? '',
      ),
    );

    final topics = <DevDbLink>[];
    final seenUrls = <String>{};
    for (final m in RegExp(
      r'<a[^>]+href="(https?://4pda\.(?:to|ru)/forum/index\.php\?showtopic=\d+[^"]*)"[^>]*>(.*?)</a>',
      dotAll: true,
    ).allMatches(html)) {
      final url = _unescape(m.group(1)!);
      final title = _text(m.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isNotEmpty && seenUrls.add(url)) {
        topics.add(DevDbLink(title, url));
      }
    }

    return WebDevDbDevice(
      name: name,
      rating: rating,
      ratingText: ratingText,
      imageUrl: _unescape(img),
      sections: sections,
      topics: topics,
      gallery: gallery,
      ratingCriteria: ratingCriteria,
      reviews: reviews,
      discussions: discussions,
      firmware: firmware,
      publications: publications,
      wantCount: wantCount,
      reviewsTotal: reviewsTotal,
      addCommentUrl: addCommentUrl,
    );
  }
}

Future<WebDevDbDevice> fetchDevDbDevice(WebSession? s, String url) async {
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(
      err ?? 'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  final dev = WebDevDbDevice.parse(page.html);
  if (dev == null) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(err ?? 'Не удалось разобрать карточку устройства');
  }
  return dev;
}

// -------------------------------------------------- избранное и упоминания

class WebFavoriteItem {
  const WebFavoriteItem({
    required this.topicId,
    required this.forumId,
    required this.title,
    required this.subtitle,
    required this.lastAuthor,
    required this.lastTime,
    required this.unread,
    required this.pinned,
    required this.isForum,
  });

  final int topicId, forumId;
  final String title, subtitle, lastAuthor, lastTime;
  final bool unread, pinned, isForum;
}

/// Глобальное объявление форума (из блока `<div class="globalmesscontent">`).
class SiteAnnouncement {
  const SiteAnnouncement(this.title, this.url);
  final String title, url;
}

/// Находит индекс конца сбалансированного `<div>...</div>`, начиная с [openEnd]
/// (позиции сразу после открывающего тега `<div ...>`).
int _findBalancedDivEnd(String html, int openEnd) {
  var depth = 1;
  for (final m in RegExp(
    r'<(/?)div\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html, openEnd)) {
    depth += m.group(1) == '/' ? -1 : 1;
    if (depth == 0) return m.end;
  }
  return html.length;
}

String _stripBalancedDivs(String html, RegExp openTag) {
  final sb = StringBuffer();
  var cursor = 0;
  for (final m in openTag.allMatches(html)) {
    if (m.start < cursor) continue;
    sb.write(html.substring(cursor, m.start));
    cursor = _findBalancedDivEnd(html, m.end);
  }
  if (cursor < html.length) sb.write(html.substring(cursor));
  return sb.toString();
}

/// Извлекает глобальные объявления сайта из шапки страницы 4PDA, чтобы
/// показывать их отдельно и не смешивать с темами пользователя / избранным.
List<SiteAnnouncement> extractGlobalAnnouncements(String html) {
  final out = <SiteAnnouncement>[];
  final seen = <String>{};
  for (final b in RegExp(
    r'<div\b[^>]*class="[^"]*globalmesscontent[^"]*"[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final end = _findBalancedDivEnd(html, b.end);
    final inner = html.substring(b.end, end);
    for (final a in RegExp(
      r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
      dotAll: true,
    ).allMatches(inner)) {
      final url = _abs4pdaUrl(_unescape(a.group(1)!));
      final title = _text(a.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (url.isNotEmpty && title.isNotEmpty && seen.add('$url|$title')) {
        out.add(SiteAnnouncement(title, url));
      }
    }
  }
  return out;
}

/// Вырезает шапку сайта, глобальные объявления (`globalmesscontent`, `go_1`)
/// и подвал, оставляя только основное содержимое страницы.
String stripPageChrome(String html) {
  var body = html;
  final navIdx = body.indexOf('<div id="navstrip"');
  if (navIdx >= 0) {
    final navEnd = body.indexOf('</div>', navIdx);
    if (navEnd > navIdx) body = body.substring(navEnd + 6);
  }
  // Убираем глобальные объявления с учётом вложенных <div>.
  body = _stripBalancedDivs(
    body,
    RegExp(r'<div\b[^>]*\bid="go_\d+"[^>]*>', caseSensitive: false),
  );
  body = _stripBalancedDivs(
    body,
    RegExp(
      r'<div\b[^>]*class="[^"]*globalmesscontent[^"]*"[^>]*>',
      caseSensitive: false,
    ),
  );
  final foIdx = body.indexOf('<div id="fo"');
  if (foIdx > 0) body = body.substring(0, foIdx);
  final footerIdx = body.indexOf('<footer');
  if (footerIdx > 0) body = body.substring(0, footerIdx);
  return body;
}

class WebFavoritesPage {
  const WebFavoritesPage({
    required this.items,
    required this.loggedIn,
    required this.hasMore,
  });
  final List<WebFavoriteItem> items;
  final bool loggedIn;
  final bool hasMore;

  /// Разбор `https://4pda.to/forum/index.php?act=fav`.
  static WebFavoritesPage parse(String html) {
    final content = stripPageChrome(html);
    final items = <WebFavoriteItem>[];
    final seenTopics = <int>{};
    final seenForums = <int>{};

    // Вариант 1: строки избранного с `data-item-fid` (актуальная разметка 4PDA).
    final favBlocks =
        RegExp(
          r'<(?:tr|div|li)[^>]+data-item-fid="(\d+)"[^>]*>(.*?)</(?:tr|div|li)>',
          dotAll: true,
        ).allMatches(content).toList();

    for (final m in favBlocks) {
      final chunk = m.group(2)!;
      final item = _parseFavoriteChunk(chunk);
      if (item == null) continue;
      if (item.isForum) {
        if (seenForums.add(item.forumId)) items.add(item);
      } else {
        if (seenTopics.add(item.topicId)) items.add(item);
      }
    }

    // Вариант 2: табличные строки `<tr>` с `showtopic=` / `showforum=`.
    if (items.isEmpty) {
      for (final row in RegExp(
        r'<tr\b[^>]*>(.*?)</tr>',
        dotAll: true,
      ).allMatches(content)) {
        final chunk = row.group(1)!;
        if (!chunk.contains('showtopic=') && !chunk.contains('showforum=')) {
          continue;
        }
        final item = _parseFavoriteChunk(chunk);
        if (item == null) continue;
        if (item.isForum) {
          if (seenForums.add(item.forumId)) items.add(item);
        } else {
          if (seenTopics.add(item.topicId)) items.add(item);
        }
      }
    }

    // Вариант 3: прямые ссылки `showtopic=ID` внутри очищенного контента.
    if (items.isEmpty) {
      for (final m in RegExp(
        r'<a[^>]+href="([^"]*showtopic=(\d+)[^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).allMatches(content)) {
        final tid = int.tryParse(m.group(2)!) ?? 0;
        final href = _unescape(m.group(1)!);
        final title = _text(m.group(3)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (tid <= 0 ||
            title.isEmpty ||
            title.length < 2 ||
            RegExp(r'^\d+$').hasMatch(title) ||
            href.contains('view=getlastpost') ||
            href.contains('view=getnewpost')) {
          continue;
        }
        if (seenTopics.add(tid)) {
          items.add(
            WebFavoriteItem(
              topicId: tid,
              forumId: 0,
              title: title,
              subtitle: '',
              lastAuthor: '',
              lastTime: '',
              unread:
                  content.contains('showtopic=$tid&amp;view=getnewpost') ||
                  content.contains('showtopic=$tid&view=getnewpost'),
              pinned: false,
              isForum: false,
            ),
          );
        }
      }
    }

    final hasMore = RegExp(r'''act=fav[^"']*st=\d+''').hasMatch(content);
    return WebFavoritesPage(
      items: items,
      loggedIn: pageLooksLoggedIn(html),
      hasMore: hasMore,
    );
  }
}

WebFavoriteItem? _parseFavoriteChunk(String chunk) {
  final topicMatches =
      RegExp(
        r'<a[^>]+href="([^"]*showtopic=(\d+)[^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).allMatches(chunk).toList();
  for (final tm in topicMatches) {
    final href = _unescape(tm.group(1)!);
    final tid = int.tryParse(tm.group(2)!) ?? 0;
    final title = _text(tm.group(3)!).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (tid <= 0 ||
        title.isEmpty ||
        RegExp(r'^\d+$').hasMatch(title) ||
        href.contains('view=getlastpost') ||
        href.contains('view=getnewpost')) {
      continue;
    }
    final unread =
        chunk.contains('view=getnewpost') ||
        chunk.contains('class="unread"') ||
        chunk.contains('<b>') ||
        chunk.contains('<strong>');
    final pinned =
        chunk.contains('fav_pin') ||
        chunk.contains('data-item-pin="1"') ||
        chunk.contains('Закреп');
    final lastUserM =
        RegExp(
          r'showuser=\d+[^>]*>(.*?)</a>',
          dotAll: true,
        ).allMatches(chunk).toList();
    final lastAuthor = lastUserM.isEmpty ? '' : _text(lastUserM.last.group(1)!);
    final timeM = RegExp(
      r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
    ).firstMatch(chunk);
    final descM = RegExp(
      r'class="[^"]*desc[^"]*"[^>]*>(.*?)</(?:span|div)>',
      dotAll: true,
    ).firstMatch(chunk);
    return WebFavoriteItem(
      topicId: tid,
      forumId: 0,
      title: title,
      subtitle: descM == null ? '' : _text(descM.group(1)!),
      lastAuthor: lastAuthor,
      lastTime: timeM?.group(1) ?? '',
      unread: unread,
      pinned: pinned,
      isForum: false,
    );
  }

  final forumM = RegExp(
    r'<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).firstMatch(chunk);
  if (forumM != null) {
    final fid = int.tryParse(forumM.group(1)!) ?? 0;
    final title =
        _text(forumM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (fid > 0 && title.isNotEmpty) {
      return WebFavoriteItem(
        topicId: 0,
        forumId: fid,
        title: title,
        subtitle: 'Раздел',
        lastAuthor: '',
        lastTime: '',
        unread: chunk.contains('unread'),
        pinned: false,
        isForum: true,
      );
    }
  }
  return null;
}

Future<WebFavoritesPage> fetchWebFavorites(
  WebSession s, {
  int offset = 0,
}) async {
  final url =
      offset > 0
          ? 'https://4pda.to/forum/index.php?act=fav&st=$offset'
          : 'https://4pda.to/forum/index.php?act=fav';
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    throw WebSiteException(
      page.status == 404
          ? 'Нужна авторизация на сайте (HTTP 404)'
          : extractSiteErrorMessage(page.html) ??
              'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  return WebFavoritesPage.parse(page.html);
}

class WebMentionItem {
  const WebMentionItem({
    required this.postId,
    required this.topicId,
    required this.title,
    required this.url,
    required this.authorId,
    required this.authorNick,
    required this.date,
    required this.snippet,
    required this.unread,
  });

  final int postId, topicId, authorId;
  final String title, url, authorNick, date, snippet;
  final bool unread;
}

class WebMentionsPage {
  const WebMentionsPage({required this.items, required this.loggedIn});
  final List<WebMentionItem> items;
  final bool loggedIn;

  /// Разбор `https://4pda.to/forum/index.php?act=mentions`.
  static WebMentionsPage parse(String html) {
    final content = stripPageChrome(html);
    final items = <WebMentionItem>[];
    final seen = <String>{};

    final blocks =
        RegExp(
          r'<(?:div|tr|li)[^>]+class="[^"]*mention[^"]*"[^>]*>(.*?)</(?:div|tr|li)>',
          dotAll: true,
        ).allMatches(content).toList();

    Iterable<String> candidates = [for (final b in blocks) b.group(0)!];
    if (blocks.isEmpty) {
      candidates = [
        for (final r in RegExp(
          r'<tr\b[^>]*>(.*?)</tr>',
          dotAll: true,
        ).allMatches(content))
          r.group(0)!,
      ];
    }

    for (final chunk in candidates) {
      final linkM = RegExp(
        r'<a[^>]+href="([^"]*(?:findpost|showtopic=|/\d{4}/\d{2}/\d{2}/\d+)[^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(chunk);
      if (linkM == null) continue;
      final url = _abs4pdaUrl(_unescape(linkM.group(1)!));
      final title =
          _text(linkM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty || !seen.add('$url|$title')) continue;

      final tid =
          int.tryParse(
            RegExp(r'showtopic=(\d+)').firstMatch(url)?.group(1) ?? '',
          ) ??
          0;
      final pid =
          int.tryParse(
            RegExp(r'(?:pid|[?&]p)=(\d+)').firstMatch(url)?.group(1) ?? '',
          ) ??
          0;
      final userM = RegExp(
        r'showuser=(\d+)[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(chunk);
      final authorId = int.tryParse(userM?.group(1) ?? '') ?? 0;
      final authorNick = userM == null ? '' : _text(userM.group(2)!);
      final timeM = RegExp(
        r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
      ).firstMatch(chunk);
      final rawText = _text(chunk).replaceAll(RegExp(r'\s+'), ' ').trim();
      final snippet =
          rawText.length > 220 ? '${rawText.substring(0, 220)}…' : rawText;

      items.add(
        WebMentionItem(
          postId: pid,
          topicId: tid,
          title: title,
          url: url,
          authorId: authorId,
          authorNick: authorNick,
          date: timeM?.group(1) ?? '',
          snippet: snippet,
          unread: chunk.contains('unread') || chunk.contains('new'),
        ),
      );
    }

    return WebMentionsPage(items: items, loggedIn: pageLooksLoggedIn(html));
  }
}

Future<WebMentionsPage> fetchWebMentions(WebSession s, {int offset = 0}) async {
  final url =
      offset > 0
          ? 'https://4pda.to/forum/index.php?act=mentions&st=$offset'
          : 'https://4pda.to/forum/index.php?act=mentions';
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    throw WebSiteException(
      page.status == 404
          ? 'Нужна авторизация на сайте (HTTP 404)'
          : extractSiteErrorMessage(page.html) ??
              'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  return WebMentionsPage.parse(page.html);
}

// -------------------------------------------------- поиск и общие страницы

class WebSearchHit {
  const WebSearchHit({
    required this.title,
    required this.url,
    required this.snippet,
    required this.meta,
    this.author = '',
    this.body = const [],
  });

  final String title, url, snippet, meta, author;
  final List<BbNode> body;
}

class WebSearchPageData {
  const WebSearchPageData({
    required this.title,
    required this.hits,
    this.announcements = const [],
    this.prevUrl,
    this.nextUrl,
  });
  final String title;
  final List<WebSearchHit> hits;

  /// Глобальные объявления сайта вынесены отдельно и никогда не попадают в [hits].
  final List<SiteAnnouncement> announcements;
  final String? prevUrl, nextUrl;

  static WebSearchPageData parse(String html) {
    final title =
        _text(
          RegExp(
                r'<title>(.*?)</title>',
                dotAll: true,
              ).firstMatch(html)?.group(1) ??
              'Поиск',
        ).replaceAll(RegExp(r'\s*-\s*4PDA\s*$'), '').trim();
    final announcements = extractGlobalAnnouncements(html);
    final content = stripPageChrome(html);
    final hits = <WebSearchHit>[];
    final seen = <String>{};

    // Пагинация (для страниц поиска форума и `/pages/posts|comments/`).
    String? nextUrl;
    String? prevUrl;
    final nextM =
        RegExp(
          r'''<a[^>]+rel=["']next["'][^>]+href=["']([^"']+)["']''',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'''<a[^>]+href=["']([^"']+)["'][^>]*rel=["']next["']''',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'''<a[^>]+href=["']([^"']*(?:act=search[^"']*st=\d+|/page/\d+/?)[^"']*)["'][^>]*>(?:\s*&gt;\s*|\s*»\s*|Следующая|Вперёд)</a>''',
          caseSensitive: false,
        ).firstMatch(html);
    if (nextM != null) nextUrl = _abs4pdaUrl(_unescape(nextM.group(1)!));

    final prevM =
        RegExp(
          r'''<a[^>]+rel=["']prev["'][^>]+href=["']([^"']+)["']''',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'''<a[^>]+href=["']([^"']+)["'][^>]*rel=["']prev["']''',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'''<a[^>]+href=["']([^"']*(?:act=search[^"']*st=\d+|/page/\d+/?)[^"']*)["'][^>]*>(?:\s*&lt;\s*|\s*«\s*|Предыдущая|Назад)</a>''',
          caseSensitive: false,
        ).firstMatch(html);
    if (prevM != null) prevUrl = _abs4pdaUrl(_unescape(prevM.group(1)!));

    // 0a. Комментарии пользователя на сайте (`/pages/comments/<id>/`).
    if (content.contains('class="comment-list')) {
      for (final m in RegExp(
        r'<div\b[^>]*\bid="comment-(\d+)"[^>]*>',
      ).allMatches(content)) {
        final end = _findBalancedDivEnd(content, m.end);
        final chunk = content.substring(m.end, end);
        final linkM = RegExp(
          r'<a[^>]+class="nickname"[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
          dotAll: true,
        ).firstMatch(chunk);
        if (linkM == null) continue;
        final url = _abs4pdaUrl(_unescape(linkM.group(1)!));
        final text =
            _text(linkM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isEmpty || !seen.add('$url#${m.group(1)}')) continue;
        final metaM = RegExp(
          r'<span class="h-meta">(.*?)<span class="more-meta"',
          dotAll: true,
        ).firstMatch(chunk);
        final bodyOpen = RegExp(
          r'<div\b[^>]*class="content"[^>]*>',
        ).firstMatch(chunk);
        var snippet = '';
        List<BbNode> bodyNodes = const [];
        if (bodyOpen != null) {
          final bodyEnd = _findBalancedDivEnd(chunk, bodyOpen.end);
          final rawBody = chunk.substring(
            bodyOpen.end,
            bodyEnd > 6 ? bodyEnd - 6 : bodyEnd,
          );
          bodyNodes = htmlToBb(parseHtmlFragment(rawBody));
          snippet = _text(rawBody).replaceAll(RegExp(r'\s+'), ' ').trim();
        }
        hits.add(
          WebSearchHit(
            title: text,
            url: url,
            snippet:
                snippet.length > 260
                    ? '${snippet.substring(0, 260)}…'
                    : snippet,
            meta: metaM == null ? '' : _text(metaM.group(1)!),
            body: bodyNodes,
          ),
        );
      }
    }

    // 0b. Статьи/посты пользователя на сайте (`/pages/posts/<id>`).
    if (hits.isEmpty && content.contains('schema.org/Article')) {
      for (final art in RegExp(
        r'<article\b[^>]*schema\.org/Article[^>]*>(.*?)</article>',
        dotAll: true,
      ).allMatches(content)) {
        final chunk = art.group(1)!;
        final linkM = RegExp(
          r'<a[^>]+href="(https?://4pda\.(?:to|ru)/\d{4}/\d{2}/\d{2}/\d+[^"]*)"[^>]*title="([^"]+)"',
          dotAll: true,
        ).firstMatch(chunk);
        if (linkM == null) continue;
        final url = _abs4pdaUrl(_unescape(linkM.group(1)!));
        final text = _unescape(linkM.group(2)!).trim();
        if (text.isEmpty || !seen.add(url)) continue;
        final descM = RegExp(
          r'itemprop="description"[^>]*>(.*?)</(?:p|div)>',
          dotAll: true,
        ).firstMatch(chunk);
        final dateM = RegExp(
          r'<em class="date"[^>]*>(.*?)</em>',
          dotAll: true,
        ).firstMatch(chunk);
        final snippet =
            descM == null
                ? ''
                : _text(descM.group(1)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        hits.add(
          WebSearchHit(
            title: text,
            url: url,
            snippet:
                snippet.length > 260
                    ? '${snippet.substring(0, 260)}…'
                    : snippet,
            meta: dateM == null ? '' : _text(dateM.group(1)!),
          ),
        );
      }
    }

    // 1. Посты в выдаче поиска форума (`data-post="ID"` или `borderwrap` с `post_body`/`postcolor`).
    if (hits.isEmpty) {
      final starts =
          RegExp(
            r'<(?:div|table)\b[^>]*\bdata-post="(\d+)"[^>]*>',
            caseSensitive: false,
          ).allMatches(content).toList();
      for (var i = 0; i < starts.length; i++) {
        final pid = starts[i].group(1)!;
        final end =
            i + 1 < starts.length ? starts[i + 1].start : content.length;
        final chunk = content.substring(starts[i].start, end);

        // Ищем ссылку на тему/пост (из заголовка блока, а не из тела поста).
        final bodyOpen =
            RegExp(
              r'<div\b[^>]*class="post_body[^"]*"[^>]*>',
            ).firstMatch(chunk) ??
            RegExp(
              r'<div\b[^>]*class="postcolor[^"]*"[^>]*>',
              caseSensitive: false,
            ).firstMatch(chunk);
        final head =
            bodyOpen == null ? chunk : chunk.substring(0, bodyOpen.start);
        final postLinkM =
            RegExp(
              r'<a[^>]+href="([^"]*(?:showtopic=\d+[^"]*findpost[^"]*|act=findpost[^"]*))"[^>]*>(.*?)</a>',
              dotAll: true,
            ).firstMatch(head) ??
            RegExp(
              r'<a[^>]+href="([^"]*showtopic=\d+[^"]*)"[^>]*>(.*?)</a>',
              dotAll: true,
            ).firstMatch(head) ??
            RegExp(
              r'<a[^>]+href="([^"]*(?:showtopic=\d+[^"]*findpost[^"]*|act=findpost[^"]*|showtopic=\d+[^"]*))"[^>]*>(.*?)</a>',
              dotAll: true,
            ).firstMatch(chunk);
        if (postLinkM == null) continue;
        var url = _abs4pdaUrl(_unescape(postLinkM.group(1)!));
        // Если в ссылке нет findpost, но известен pid — формируем точную ссылку на пост.
        if (!url.contains('findpost') && pid.isNotEmpty) {
          final tidM = RegExp(r'showtopic=(\d+)').firstMatch(url);
          if (tidM != null) {
            url =
                'https://4pda.to/forum/index.php?showtopic=${tidM.group(1)}&view=findpost&p=$pid';
          }
        }
        var postTitle =
            _text(postLinkM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        // Если ссылка на пост имела текст вроде `#123` или `Перейти`, берём название темы из заголовка.
        if (postTitle.length < 3 ||
            postTitle.startsWith('#') ||
            RegExp(r'^\d+$').hasMatch(postTitle)) {
          final topicTitleM = RegExp(
            r'<a[^>]+href="[^"]*showtopic=\d+[^"]*"[^>]*>([^<]{3,})</a>',
          ).firstMatch(head);
          if (topicTitleM != null) {
            postTitle =
                _text(
                  topicTitleM.group(1)!,
                ).replaceAll(RegExp(r'\s+'), ' ').trim();
          }
        }
        if (postTitle.isEmpty || !seen.add('$url|$pid')) continue;

        var snippet = '';
        List<BbNode> bodyNodes = const [];
        if (bodyOpen != null) {
          final bodyEnd = _findBalancedDivEnd(chunk, bodyOpen.end);
          final rawBody = chunk.substring(
            bodyOpen.end,
            bodyEnd > 6 ? bodyEnd - 6 : bodyEnd,
          );
          bodyNodes = htmlToBb(parseHtmlFragment(rawBody));
          snippet = _text(rawBody).replaceAll(RegExp(r'\s+'), ' ').trim();
        }
        final authorM = RegExp(
          r'showuser=\d+[^>]*>(.*?)</a>',
          dotAll: true,
        ).firstMatch(head);
        final author =
            authorM == null
                ? ''
                : _text(
                  authorM.group(1)!,
                ).replaceAll(RegExp(r'\s+'), ' ').trim();
        final timeM = RegExp(
          r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
        ).firstMatch(head);
        hits.add(
          WebSearchHit(
            title: postTitle,
            url: url,
            snippet:
                snippet.length > 260
                    ? '${snippet.substring(0, 260)}…'
                    : snippet,
            meta: timeM?.group(1) ?? '',
            author: author,
            body: bodyNodes,
          ),
        );
      }
    }

    // 1b. Посты в классической IPB-выдаче поиска (`<div class="borderwrap">` + `postcolor`).
    if (hits.isEmpty && content.contains('class="postcolor')) {
      for (final m in RegExp(
        r'<div\b[^>]*class="borderwrap[^"]*"[^>]*>',
      ).allMatches(content)) {
        final end = _findBalancedDivEnd(content, m.end);
        final chunk = content.substring(m.end, end);
        final bodyOpen = RegExp(
          r'<div\b[^>]*class="postcolor[^"]*"[^>]*>',
        ).firstMatch(chunk);
        if (bodyOpen == null) continue;
        final head = chunk.substring(0, bodyOpen.start);
        final linkM = RegExp(
          r'<a[^>]+href="([^"]*showtopic=\d+[^"]*)"[^>]*>(.*?)</a>',
          dotAll: true,
        ).firstMatch(head);
        if (linkM == null) continue;
        var url = _abs4pdaUrl(_unescape(linkM.group(1)!));
        final postTitle =
            _text(linkM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        final pidM = RegExp(
          r'(?:findpost&(?:amp;)?p|pid)=(\d+)',
        ).firstMatch(chunk);
        if (pidM != null && !url.contains('findpost')) {
          final tidM = RegExp(r'showtopic=(\d+)').firstMatch(url);
          if (tidM != null) {
            url =
                'https://4pda.to/forum/index.php?showtopic=${tidM.group(1)}&view=findpost&p=${pidM.group(1)}';
          }
        }
        if (postTitle.length < 2 || !seen.add(url)) continue;
        final bodyEnd = _findBalancedDivEnd(chunk, bodyOpen.end);
        final rawBody = chunk.substring(
          bodyOpen.end,
          bodyEnd > 6 ? bodyEnd - 6 : bodyEnd,
        );
        final bodyNodes = htmlToBb(parseHtmlFragment(rawBody));
        final snippet = _text(rawBody).replaceAll(RegExp(r'\s+'), ' ').trim();
        final authorM = RegExp(
          r'showuser=\d+[^>]*>(.*?)</a>',
          dotAll: true,
        ).firstMatch(chunk);
        final timeM = RegExp(
          r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
        ).firstMatch(chunk);
        hits.add(
          WebSearchHit(
            title: postTitle,
            url: url,
            snippet:
                snippet.length > 260
                    ? '${snippet.substring(0, 260)}…'
                    : snippet,
            meta: timeM?.group(1) ?? '',
            author:
                authorM == null
                    ? ''
                    : _text(
                      authorM.group(1)!,
                    ).replaceAll(RegExp(r'\s+'), ' ').trim(),
            body: bodyNodes,
          ),
        );
      }
    }

    // 2. Темы в таблице результатов поиска (`<tr>` внутри очищенного контента).
    if (hits.isEmpty) {
      for (final row in RegExp(
        r'<tr\b[^>]*>(.*?)</tr>',
        dotAll: true,
      ).allMatches(content)) {
        final chunk = row.group(1)!;
        if (!chunk.contains('showtopic=')) continue;
        if (chunk.contains('globalmesscontent') || chunk.contains('<th')) {
          continue;
        }
        final linkM = RegExp(
          r'<a[^>]+href="([^"]*showtopic=\d+[^"]*)"[^>]*>(.*?)</a>',
          dotAll: true,
        ).firstMatch(chunk);
        if (linkM == null) continue;
        final url = _abs4pdaUrl(_unescape(linkM.group(1)!));
        final text =
            _text(linkM.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (_isJunkSearchLink(text, url) || !seen.add(url)) {
          continue;
        }
        final timeM = RegExp(
          r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
        ).firstMatch(chunk);
        final descM = RegExp(
          r'class="[^"]*desc[^"]*"[^>]*>(.*?)</(?:span|div)>',
          dotAll: true,
        ).firstMatch(chunk);
        hits.add(
          WebSearchHit(
            title: text,
            url: url,
            snippet: descM == null ? '' : _text(descM.group(1)!),
            meta: timeM?.group(1) ?? '',
          ),
        );
      }
    }

    // 3. Fallback: ссылки на темы/посты внутри очищенного контента (без шапки и объявлений).
    if (hits.isEmpty) {
      for (final m in RegExp(
        r'<a[^>]+href="([^"]*(?:showtopic=\d+|act=findpost)[^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).allMatches(content)) {
        final url = _abs4pdaUrl(_unescape(m.group(1)!));
        final text = _text(m.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (_isJunkSearchLink(text, url) || !seen.add(url)) {
          continue;
        }
        hits.add(WebSearchHit(title: text, url: url, snippet: '', meta: ''));
      }
    }
    return WebSearchPageData(
      title: title,
      hits: hits,
      announcements: announcements,
      prevUrl: prevUrl,
      nextUrl: nextUrl,
    );
  }
}

bool _isJunkSearchLink(String text, String url) {
  if (text.length < 3 || RegExp(r'^[\d#\[\]\s]+$').hasMatch(text)) return true;
  if (url.contains('view=getlastpost') || url.contains('view=getnewpost')) {
    return true;
  }
  final low = text.toLowerCase();
  return low == 'ответить' ||
      low == 'цитировать' ||
      low == 'наверх' ||
      low == 'жалоба' ||
      low == 'профиль' ||
      low.startsWith('перейти к');
}

Future<WebSearchPageData> fetchWebSearch(WebSession? s, String url) async {
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    final cf = page.status == 403 || isCloudflareChallenge(page.html);
    throw WebSiteException(
      cf
          ? 'Поиск на сайте защищён проверкой Cloudflare (HTTP ${page.status})'
          : extractSiteErrorMessage(page.html) ??
              'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: cf,
    );
  }
  final err = extractSiteErrorMessage(page.html);
  if (err != null) {
    throw WebSiteException(
      err,
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  return WebSearchPageData.parse(page.html);
}

/// Произвольная страница сайта 4PDA (правила, объявления и т. п.),
/// преобразованная в дерево [BbNode] для показа внутри приложения.
class WebGenericPage {
  const WebGenericPage({
    required this.title,
    required this.finalUrl,
    required this.body,
    this.announcements = const [],
  });

  final String title, finalUrl;
  final List<BbNode> body;
  final List<SiteAnnouncement> announcements;

  static WebGenericPage parse(String html, String finalUrl) {
    final title =
        _text(
          RegExp(
                r'<title>(.*?)</title>',
                dotAll: true,
              ).firstMatch(html)?.group(1) ??
              '4PDA',
        ).replaceAll(RegExp(r'\s*-\s*4PDA\s*$'), '').trim();

    final announcements = extractGlobalAnnouncements(html);
    final content = stripPageChrome(html);
    final cleaned = content
        .replaceAll(RegExp(r'<header\b.*?</header>', dotAll: true), '')
        .replaceAll(RegExp(r'<nav\b.*?</nav>', dotAll: true), '')
        .replaceAll(RegExp(r'<footer\b.*?</footer>', dotAll: true), '');
    final nodes = htmlToBb(parseHtmlFragment(cleaned));
    return WebGenericPage(
      title: title.isEmpty ? '4PDA' : title,
      finalUrl: finalUrl,
      body:
          nodes.isEmpty
              ? [BbText(htmlPlainText(parseHtmlFragment(cleaned)))]
              : nodes,
      announcements: announcements,
    );
  }
}

Future<WebGenericPage> fetchGenericSitePage(WebSession? s, String url) async {
  final page = await fetchWebPage(s, url);
  if (page.status != 200) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(
      err ?? 'Сайт ответил HTTP ${page.status}',
      statusCode: page.status,
      isCloudflare: isCloudflareChallenge(page.html),
    );
  }
  return WebGenericPage.parse(page.html, page.finalUrl);
}

// ------------------------------------------------------------------ утилиты

String _abs4pdaUrl(String u) {
  final t = u.trim();
  if (t.isEmpty) return '';
  if (t.startsWith('//')) return 'https:$t';
  if (t.startsWith('/')) return 'https://4pda.to$t';
  if (t.startsWith('index.php')) return 'https://4pda.to/forum/$t';
  return t;
}

String _awardUrl(String anchor) {
  final h = RegExp(r'href="([^"]*)"').firstMatch(anchor)?.group(1);
  if (h == null || h.isEmpty) return '';
  return _abs4pdaUrl(_unescape(h));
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
