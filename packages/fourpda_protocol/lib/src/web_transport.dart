import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'content.dart';
import 'frames.dart';
import 'topic_web.dart'
    show
        HtmlEl,
        HtmlNode,
        HtmlText,
        encodeFormCp1251,
        htmlPlainText,
        htmlUnescape,
        parseHtmlFragment;
import 'transport.dart';
import 'u_codec.dart';
import 'web.dart';

/// Запасной HTTPS-транспорт поверх `https://4pda.to` (Cloudflare).
///
/// Используется автоматически, когда сотовый оператор (4G/LTE) блокирует
/// прямой TCP-сервер `app.4pda.to:993` / `31.131.253.250`, но сам сайт
/// `https://4pda.to` доступен. Поддерживает и мобильный, и десктопный (IPB)
/// скины форума.
class WebFallbackTransport implements Transport {
  WebFallbackTransport({WebSession? initialWeb}) : _web = initialWeb;

  /// Проверяет доступность `https://4pda.to/` и создаёт HTTPS-транспорт.
  static Future<WebFallbackTransport> connect({
    Duration timeout = const Duration(seconds: 12),
    WebSession? initialWeb,
  }) async {
    final probe = await fetchWebPage(
      initialWeb,
      'https://4pda.to/',
      timeout: timeout,
    );
    if (probe.status < 200 || probe.status >= 500) {
      throw TransportException(
        'https://4pda.to недоступен (HTTP ${probe.status})',
      );
    }
    if (isCloudflareChallenge(probe.html)) {
      throw TransportException('https://4pda.to требует проверку Cloudflare');
    }
    final t = WebFallbackTransport(initialWeb: initialWeb);
    t._cachedHomeHtml = probe.html;
    t._cachedHomeAt = DateTime.now();
    return t;
  }

  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  final InboundParser _parser = InboundParser(persistentInflate: false);
  WebSession? _web;
  bool _closed = false;

  String? _cachedHomeHtml;
  DateTime? _cachedHomeAt;
  final Map<String, ({List<NewsItem> items, DateTime at})> _newsPageCache = {};

  String? _captchaTime;
  String? _captchaSig;

  @override
  Stream<Uint8List> get input => _in.stream;

  @override
  void send(List<int> data) {
    if (_closed) return;
    try {
      final bytes = data is Uint8List ? data : Uint8List.fromList(data);
      for (final f in _parser.feed(bytes)) {
        _onFrame(f);
      }
    } catch (_) {}
  }

  void _emit(List<Object> payload) {
    if (_closed || _in.isClosed) return;
    final frame = buildFrame(encodeU(payload), compress: false, mask: false);
    _in.add(frame);
  }

  void _onFrame(Frame f) {
    if (_closed) return;
    if (f.opcode == opPing) {
      if (!_in.isClosed) {
        _in.add(
          buildFrame(f.payload, opcode: opPong, compress: false, mask: false),
        );
      }
      return;
    }
    if (f.opcode == opClose) {
      close();
      return;
    }
    if (f.opcode != opText && f.opcode != opBinary) return;
    final msg = decodeU(f.payload);
    if (msg.length < 2 || msg[0] is! int || msg[1] is! String) return;
    final id = (msg[0] as int) & 0x0FFFFFFF;
    final cmd = msg[1] as String;
    final args = msg.length > 2 ? msg.sublist(2) : const <Object>[];
    unawaited(_dispatch(id, cmd, args));
  }

  Future<void> _dispatch(int id, String cmd, List<Object> args) async {
    try {
      switch (cmd) {
        case 'ah':
          _emit([id, 0, 'https-web']);
        case 'ma':
          await _handleMa(id, args);
        case 'ml':
          await _handleMl(id, args);
        case 'sl':
          await _handleSl(id, args);
        case 'sa':
          await _handleSa(id, args);
        case 'fi':
          await _handleFi(id);
        case 'fs':
          await _handleFs(id, args);
        case 'fn':
          await _handleFn(id, args);
        case 'ms':
          await _handleMs(id);
        case 'mf':
          await _handleMf(id);
        case 'mb':
          _emit([id, 0, 0, 0, <Object>[]]);
        case 'mn':
          await _handleMn(id);
        case 'ea':
          _emit([id, 0]);
        case 'ql':
          await _handleQl(id, args);
        case 'qt':
          await _handleQt(id, args);
        default:
          _emit([id, 2]);
      }
    } catch (_) {
      _emit([id, 2]);
    }
  }

  Future<void> _handleMa(int id, List<Object> args) async {
    final mid = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    final hash = args.length > 1 && args[1] is String ? args[1] as String : '';
    if (mid <= 0 || hash.trim().isEmpty) {
      _emit([id, 1]);
      return;
    }
    _web = WebSession(mid, hash.trim());
    _emit([id, 0]);
  }

  Future<void> _handleMl(int id, List<Object> args) async {
    final login = args.isNotEmpty && args[0] is String ? args[0] as String : '';
    final password =
        args.length > 1 && args[1] is String ? args[1] as String : '';
    final hidden =
        args.length > 2 && args[2] is int ? (args[2] as int) != 0 : false;
    final captcha = args.length > 3 && args[3] is int ? args[3] as int : 0;

    if (captcha == 0 || _captchaTime == null || _captchaSig == null) {
      final page = await fetchWebPage(
        null,
        'https://4pda.to/forum/index.php?act=auth',
        timeout: const Duration(seconds: 15),
      );
      final form = parseWebAuthForm(page.html);
      if (form != null && form.captchaUrl.isNotEmpty) {
        _captchaTime = form.captchaTime;
        _captchaSig = form.captchaSig;
        _emit([id, 4, form.captchaUrl]);
        return;
      }
    }

    final result = await _submitWebLogin(
      login: login,
      password: password,
      hidden: hidden,
      captcha: captcha == 0 ? '' : captcha.toString(),
      captchaTime: _captchaTime ?? '',
      captchaSig: _captchaSig ?? '',
    );
    if (result.memberId != null && result.passHash != null) {
      _web = WebSession(result.memberId!, result.passHash!);
      _captchaTime = null;
      _captchaSig = null;
      _emit([id, 0, result.memberId!, result.passHash!]);
      return;
    }
    if (result.nextCaptchaUrl != null && result.nextCaptchaUrl!.isNotEmpty) {
      _captchaTime = result.nextCaptchaTime;
      _captchaSig = result.nextCaptchaSig;
      _emit([id, 4, result.nextCaptchaUrl!]);
      return;
    }
    _emit([id, 1]);
  }

  Future<List<NewsItem>> _loadNewsWebPage(String catPath, int pageNum) async {
    final key = '$catPath#$pageNum';
    final cached = _newsPageCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(seconds: 40)) {
      return cached.items;
    }
    String html;
    if (pageNum == 1 &&
        catPath.isEmpty &&
        _cachedHomeHtml != null &&
        _cachedHomeAt != null &&
        DateTime.now().difference(_cachedHomeAt!) <
            const Duration(seconds: 40)) {
      html = _cachedHomeHtml!;
    } else {
      final url =
          pageNum <= 1
              ? 'https://4pda.to/$catPath'
              : 'https://4pda.to/${catPath}page/$pageNum/';
      final p = await fetchWebPage(_web, url);
      html = p.html;
      if (pageNum == 1 && catPath.isEmpty) {
        _cachedHomeHtml = html;
        _cachedHomeAt = DateTime.now();
      }
    }
    final items = parseWebNewsList(html).items;
    _newsPageCache[key] = (items: items, at: DateTime.now());
    return items;
  }

  Future<void> _handleSl(int id, List<Object> args) async {
    final offset = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    final limit = (args.length > 1 && args[1] is int ? args[1] as int : 30)
        .clamp(1, 60);
    final category = args.length > 2 && args[2] is int ? args[2] as int : -1;

    final catPath = switch (category) {
      1 => 'news/',
      2 => 'articles/',
      3 => 'reviews/',
      4 => 'software/',
      5 => 'games/',
      _ => '',
    };

    // На главной странице 4pda.to ~30 постов на веб-страницу (иногда больше);
    // собираем окно точно под [offset .. offset + limit], не перепрыгивая.
    final page1 = await _loadNewsWebPage(catPath, 1);
    final perWebPage = page1.isEmpty ? 30 : page1.length;
    final startPage = (offset ~/ perWebPage) + 1;
    final startInPage = offset % perWebPage;

    final collected = <NewsItem>[];
    final seen = <int>{};
    var curPage = startPage;
    var curSkip = startInPage;
    for (var guard = 0; guard < 3 && collected.length < limit; guard++) {
      final list =
          curPage == 1 ? page1 : await _loadNewsWebPage(catPath, curPage);
      if (list.isEmpty) break;
      for (var i = curSkip; i < list.length && collected.length < limit; i++) {
        if (seen.add(list[i].id)) collected.add(list[i]);
      }
      curPage++;
      curSkip = 0;
    }

    final total =
        collected.length < limit ? offset + collected.length : offset + 600;
    final rows = <Object>[
      for (final n in collected)
        <Object>[
          n.id,
          n.time,
          0,
          <Object>[],
          n.flags,
          n.authorId,
          n.author,
          n.commentsCount,
          n.imageUrl,
          n.title,
          n.lead,
          <Object>[],
          <Object>[
            for (final t in n.tags) <Object>[t.id, t.name],
          ],
        ],
    ];
    _emit([id, 0, total, rows]);
  }

  Future<void> _handleSa(int id, List<Object> args) async {
    final artId = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    if (artId <= 0) {
      _emit([id, 2]);
      return;
    }
    final p = await fetchWebPage(_web, 'https://4pda.to/index.php?p=$artId');
    final art = parseWebNewsArticle(p.html, fallbackId: artId);
    _emit([
      id,
      0,
      art.id,
      art.time,
      0,
      <Object>[],
      0,
      art.authorId,
      art.author,
      art.commentsCount,
      art.imageUrl,
      art.title,
      art.text,
      <Object>[
        for (var i = 0; i < art.images.length; i++)
          <Object>[
            i + 1,
            art.images[i].url,
            art.images[i].width,
            art.images[i].height,
            '',
            '',
          ],
      ],
      <Object>[
        for (final t in art.tags) <Object>[t.id, t.name],
      ],
      <Object>[
        for (final c in art.comments)
          <Object>[
            c.id,
            c.time,
            c.flags,
            c.authorId,
            c.author,
            c.parentId,
            c.text,
            c.karma,
            c.avatarUrl,
          ],
      ],
    ]);
  }

  Future<void> _handleFi(int id) async {
    const url = 'https://4pda.to/forum/index.php?act=idx';
    final p = await fetchWebPage(_web, url);
    var entries = parseWebForumIndex(p.html);
    // Если у вошедшего пользователя нестандартный скин и индекс не разобрался —
    // повторяем в гостевом скине (как в `fetchTopicPage`).
    if (entries.isEmpty && _web != null) {
      final guest = await fetchWebPage(null, url);
      entries = parseWebForumIndex(guest.html);
    }
    _emit([
      id,
      0,
      <Object>[
        for (final e in entries) <Object>[e.id, e.name, e.flags, e.link],
      ],
    ]);
  }

  Future<void> _handleFs(int id, List<Object> args) async {
    final fid = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    final offset = args.length > 1 && args[1] is int ? args[1] as int : 0;
    if (fid <= 0) {
      _emit([id, 2]);
      return;
    }
    final url =
        offset > 0
            ? 'https://4pda.to/forum/index.php?showforum=$fid&st=$offset'
            : 'https://4pda.to/forum/index.php?showforum=$fid';
    final p = await fetchWebPage(_web, url);
    var data = parseWebForumPage(p.html, forumId: fid, offset: offset);
    if (data.topics.isEmpty && data.subforums.isEmpty && _web != null) {
      try {
        final guest = await fetchWebPage(null, url);
        final gData = parseWebForumPage(
          guest.html,
          forumId: fid,
          offset: offset,
        );
        if (gData.topics.isNotEmpty || gData.subforums.isNotEmpty) {
          data = gData;
        }
      } catch (_) {}
    }
    _emit([
      id,
      0,
      <Object>[
        for (final c in data.crumbs) <Object>[0, c.id, c.name],
      ],
      data.id,
      data.title,
      data.flags,
      data.description,
      <Object>[
        for (final a in data.announcements) <Object>[a.id, a.title],
      ],
      <Object>[
        for (final s in data.subforums) <Object>[s.id, s.name, s.flags],
      ],
      data.totalTopics,
      <Object>[
        for (final t in data.topics)
          <Object>[
            t.id,
            t.title,
            t.description,
            t.flags,
            t.replies,
            t.lastTime,
            t.lastAuthorId,
            t.lastAuthor,
          ],
      ],
    ]);
  }

  Future<void> _handleFn(int id, List<Object> args) async {
    final annId = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    if (annId <= 0) {
      _emit([id, 2]);
      return;
    }
    var p = await fetchWebPage(
      _web,
      'https://4pda.to/forum/index.php?act=announce&f=0&st=$annId',
    );
    var ann = parseWebAnnouncement(p.html);
    if (ann.text.trim().isEmpty) {
      p = await fetchWebPage(
        _web,
        'https://4pda.to/forum/index.php?act=announce&f=0&id=$annId',
      );
      ann = parseWebAnnouncement(p.html);
    }
    _emit([id, 0, ann.title, ann.text]);
  }

  Future<void> _handleMs(int id) async {
    final w = _web;
    if (w == null) {
      _emit([id, 3]);
      return;
    }
    final p = await fetchWebPage(
      w,
      'https://4pda.to/forum/index.php?showuser=${w.memberId}',
    );
    final prof = WebProfile.parse(p.html);
    final postsCount = prof?.forumPosts ?? 0;
    _emit([
      id,
      0,
      w.memberId,
      (prof != null && prof.nick.isNotEmpty) ? prof.nick : 'ID ${w.memberId}',
      0,
      postsCount,
      prof?.avatarUrl ?? '',
    ]);
  }

  Future<void> _handleMf(int id) async {
    final w = _web;
    if (w == null) {
      _emit([id, 3]);
      return;
    }
    final favs = await fetchWebFavorites(w);
    final rows = <Object>[
      for (final f in favs.items)
        if (!f.isForum && f.topicId > 0)
          <Object>[
            f.topicId,
            f.title,
            f.subtitle,
            (f.unread ? 1 : 0) | (f.pinned ? 2 : 0),
            0,
            0,
            0,
            f.lastAuthor,
          ],
    ];
    _emit([id, 0, rows.length, rows]);
  }

  Future<void> _handleMn(int id) async {
    final w = _web;
    if (w == null) {
      _emit([id, 0, 0, 0, 0, <Object>[]]);
      return;
    }
    try {
      final mentions = await fetchWebMentions(w);
      final rows = <Object>[
        for (final m in mentions.items)
          <Object>[m.topicId, m.postId, m.title, m.authorNick],
      ];
      _emit([id, 0, 0, 0, 0, rows]);
    } catch (_) {
      _emit([id, 0, 0, 0, 0, <Object>[]]);
    }
  }

  Future<void> _handleQl(int id, List<Object> args) async {
    final w = _web;
    if (w == null) {
      _emit([id, 3]);
      return;
    }
    final contactId = args.isNotEmpty && args[0] is int ? args[0] as int : null;
    if (contactId == null) {
      final p = await fetchWebPage(
        w,
        'https://4pda.to/forum/index.php?act=qms',
      );
      final contacts = parseWebQmsContacts(p.html);
      _emit([
        id,
        0,
        <Object>[
          for (final c in contacts)
            <Object>[
              c.memberId,
              c.nick,
              0,
              c.avatarUrl,
              0,
              c.lastMessageTime,
              c.unread,
              <Object>[],
            ],
        ],
      ]);
      return;
    }
    final p = await fetchWebPage(
      w,
      'https://4pda.to/forum/index.php?act=qms&mid=$contactId',
    );
    final dialogs = parseWebQmsDialogs(p.html);
    _emit([
      id,
      0,
      <Object>[
        <Object>[
          contactId,
          '',
          0,
          '',
          0,
          0,
          0,
          <Object>[
            for (final d in dialogs)
              <Object>[
                d.id,
                d.created,
                d.lastMessageTime,
                d.title,
                d.messageCount,
                d.unread,
                d.lastMessageId,
              ],
          ],
        ],
      ],
    ]);
  }

  Future<void> _handleQt(int id, List<Object> args) async {
    final w = _web;
    if (w == null) {
      _emit([id, 3]);
      return;
    }
    final dialogId = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    if (dialogId <= 0) {
      _emit([id, 2]);
      return;
    }
    final p = await fetchWebPage(
      w,
      'https://4pda.to/forum/index.php?act=qms&t=$dialogId',
    );
    final th = parseWebQmsThread(p.html, dialogId: dialogId);
    _emit([
      id,
      0,
      th.dialogId,
      th.created,
      th.lastMessageTime,
      th.title,
      th.contactId,
      th.contactNick,
      0,
      0,
      0,
      th.totalMessages,
      0,
      th.lastMessageId,
      0,
      <Object>[
        for (final m in th.messages)
          <Object>[m.id, m.authorId, m.time, m.text, <Object>[]],
      ],
    ]);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_in.isClosed) await _in.close();
  }
}

// =========================================================================
// Веб-авторизация по HTTPS (`https://4pda.to/forum/index.php?act=auth`)
// =========================================================================

class WebAuthFormData {
  const WebAuthFormData({
    required this.captchaTime,
    required this.captchaSig,
    required this.captchaUrl,
  });

  final String captchaTime;
  final String captchaSig;
  final String captchaUrl;
}

WebAuthFormData? parseWebAuthForm(String html) {
  final formMatch = RegExp(
    r'<form[^>]+id="auth"[^>]*>(.*?)</form>',
    dotAll: true,
    caseSensitive: false,
  ).firstMatch(html);
  final block = formMatch?.group(1) ?? html;
  final timeM = RegExp(
    r'name="captcha-time"[^>]*value="([^"]+)"',
    caseSensitive: false,
  ).firstMatch(block);
  final sigM = RegExp(
    r'name="captcha-sig"[^>]*value="([^"]+)"',
    caseSensitive: false,
  ).firstMatch(block);
  final imgM =
      RegExp(
        r'<img[^>]+src="([^"]+)"[^>]+data-captcha="renew-login"',
        caseSensitive: false,
      ).firstMatch(block) ??
      RegExp(
        r'<div[^>]+class="captcha"[^>]*>.*?<img[^>]+src="([^"]+)"',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(block);
  if (timeM == null || sigM == null || imgM == null) return null;
  var url = htmlUnescape(imgM.group(1)!).trim();
  if (url.startsWith('//')) url = 'https:$url';
  if (url.startsWith('/')) url = 'https://4pda.to$url';
  return WebAuthFormData(
    captchaTime: timeM.group(1)!,
    captchaSig: sigM.group(1)!,
    captchaUrl: url,
  );
}

class _WebLoginResult {
  const _WebLoginResult({
    this.memberId,
    this.passHash,
    this.nextCaptchaUrl,
    this.nextCaptchaTime,
    this.nextCaptchaSig,
  });

  final int? memberId;
  final String? passHash;
  final String? nextCaptchaUrl;
  final String? nextCaptchaTime;
  final String? nextCaptchaSig;
}

Future<_WebLoginResult> _submitWebLogin({
  required String login,
  required String password,
  required bool hidden,
  required String captcha,
  required String captchaTime,
  required String captchaSig,
}) async {
  final client =
      HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..autoUncompress = true;
  try {
    final uri = Uri.parse('https://4pda.to/forum/index.php?act=auth');
    final req = await client.postUrl(uri).timeout(const Duration(seconds: 18));
    req.followRedirects = false;
    req.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/x-www-form-urlencoded',
    );
    req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
    req.headers.set(
      HttpHeaders.refererHeader,
      'https://4pda.to/forum/index.php?act=auth',
    );
    final fields = <String, String>{
      'return': 'https://4pda.to/',
      'login': login,
      'password': password,
      'remember': '1',
      if (hidden) 'hidden': '1',
      if (captchaTime.isNotEmpty) 'captcha-time': captchaTime,
      if (captchaSig.isNotEmpty) 'captcha-sig': captchaSig,
      if (captcha.isNotEmpty) 'captcha': captcha,
    };
    final body = fields.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${encodeFormCp1251(e.value)}',
        )
        .join('&');
    req.add(ascii.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 18));
    final b = BytesBuilder(copy: false);
    await for (final chunk in res) {
      b.add(chunk);
    }
    int? memberId;
    String? passHash;
    final setCookies = res.headers[HttpHeaders.setCookieHeader] ?? const [];
    for (final c in setCookies) {
      final pair = c.split(';').first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final k = pair.substring(0, eq).trim();
      final v = pair.substring(eq + 1).trim();
      if (k == 'member_id' && v != 'deleted') {
        memberId = int.tryParse(v);
      } else if (k == 'pass_hash' && v != 'deleted' && v.isNotEmpty) {
        passHash = v;
      }
    }
    if (memberId != null && memberId > 0 && passHash != null) {
      return _WebLoginResult(memberId: memberId, passHash: passHash);
    }
    final html = decodeWebBody(
      b.takeBytes(),
      res.headers.value(HttpHeaders.contentTypeHeader) ?? '',
    );
    final nextForm = parseWebAuthForm(html);
    if (nextForm != null && html.toLowerCase().contains('капч')) {
      return _WebLoginResult(
        nextCaptchaUrl: nextForm.captchaUrl,
        nextCaptchaTime: nextForm.captchaTime,
        nextCaptchaSig: nextForm.captchaSig,
      );
    }
    return const _WebLoginResult();
  } finally {
    client.close(force: true);
  }
}

// =========================================================================
// DOM-утилиты и чистые HTML-парсеры (поддержка мобильного и десктопного IPB)
// =========================================================================

String _plain(String html) =>
    htmlPlainText(parseHtmlFragment(html)).replaceAll('\u00A0', ' ');

/// Находит индекс закрывающего тега `</tag>` с учётом вложенности.
int _findBalancedTagEnd(String html, String tag, int contentStart) {
  final re = RegExp('<(/?)$tag\\b[^>]*>', caseSensitive: false);
  var depth = 1;
  for (final m in re.allMatches(html, contentStart)) {
    final full = m.group(0)!;
    if (full.endsWith('/>')) continue;
    depth += m.group(1) == '/' ? -1 : 1;
    if (depth == 0) return m.start;
  }
  return html.length;
}

/// Чистый DOM-сериализатор HTML -> BBCode (без хрупких регэкспов).
String _domToBb(String html) {
  final nodes = parseHtmlFragment(html);
  final sb = StringBuffer();

  void walk(List<HtmlNode> list) {
    for (final n in list) {
      if (n is HtmlText) {
        sb.write(n.text.replaceAll('\u00A0', ' '));
        continue;
      }
      if (n is! HtmlEl) continue;
      final tag = n.name;
      final cls = n.cls;
      if (tag == 'script' ||
          tag == 'style' ||
          tag == 'noscript' ||
          tag == 'meta' ||
          tag == 'link' ||
          tag == 'svg' ||
          tag == 'button') {
        continue;
      }
      if (cls.contains('article-meta') ||
          cls.contains('materials-box') ||
          cls.contains('share')) {
        continue;
      }
      switch (tag) {
        case 'br':
          sb.write('\n');
        case 'p':
          final inner = _renderChildren(n.children);
          if (inner.trim().isNotEmpty) {
            sb.write('\n\n${inner.trim()}\n\n');
          }
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
          final inner = _renderChildren(n.children).trim();
          if (inner.isNotEmpty) sb.write('\n\n[b]$inner[/b]\n\n');
        case 'b':
        case 'strong':
          final inner = _renderChildren(n.children);
          if (inner.trim().isNotEmpty) sb.write('[b]$inner[/b]');
        case 'i':
        case 'em':
          final inner = _renderChildren(n.children);
          if (inner.trim().isNotEmpty) sb.write('[i]$inner[/i]');
        case 'u':
          final inner = _renderChildren(n.children);
          if (inner.trim().isNotEmpty) sb.write('[u]$inner[/u]');
        case 's':
        case 'del':
        case 'strike':
          final inner = _renderChildren(n.children);
          if (inner.trim().isNotEmpty) sb.write('[s]$inner[/s]');
        case 'blockquote':
          final inner = _renderChildren(n.children).trim();
          if (inner.isNotEmpty) sb.write('\n[quote]$inner[/quote]\n');
        case 'pre':
          final inner = htmlPlainText(n.children).trim();
          if (inner.isNotEmpty) sb.write('\n[code]$inner[/code]\n');
        case 'ul':
        case 'ol':
          sb.write('\n');
          walk(n.children);
          sb.write('\n');
        case 'li':
          final inner = _renderChildren(n.children).trim();
          if (inner.isNotEmpty) sb.write('• $inner\n');
        case 'img':
          final src = _absUrl(n.attrs['data-src'] ?? n.attrs['src'] ?? '');
          if (src.isNotEmpty &&
              !src.endsWith('.svg') &&
              !src.contains('spacer')) {
            sb.write('\n[img]$src[/img]\n');
          }
        case 'a':
          final href = _absUrl(n.attrs['href'] ?? '');
          final inner = _renderChildren(n.children).trim();
          if (inner.isEmpty) {
            // Если внутри ссылки была только картинка — не теряем её.
            final img = n.children.whereType<HtmlEl>().where(
              (c) => c.name == 'img',
            );
            for (final im in img) {
              final src = _absUrl(
                im.attrs['data-src'] ?? im.attrs['src'] ?? '',
              );
              if (src.isNotEmpty) sb.write('\n[img]$src[/img]\n');
            }
          } else if (href.isEmpty ||
              href.startsWith('javascript:') ||
              inner.contains('[img]')) {
            sb.write(inner);
          } else {
            sb.write('[url=$href]$inner[/url]');
          }
        case 'figure':
          final inner = _renderChildren(n.children).trim();
          if (inner.isNotEmpty) sb.write('\n$inner\n');
        case 'figcaption':
          final inner = _renderChildren(n.children).trim();
          if (inner.isNotEmpty) sb.write('[i]$inner[/i]\n');
        default:
          walk(n.children);
      }
    }
  }

  walk(nodes);
  return sb
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String _renderChildren(List<HtmlNode> children) {
  final sb = StringBuffer();
  for (final c in children) {
    if (c is HtmlText) {
      sb.write(c.text.replaceAll('\u00A0', ' '));
    } else if (c is HtmlEl) {
      final tag = c.name;
      if (tag == 'script' || tag == 'style' || tag == 'meta') continue;
      if (tag == 'br') {
        sb.write('\n');
      } else if (tag == 'b' || tag == 'strong') {
        final t = _renderChildren(c.children);
        if (t.trim().isNotEmpty) sb.write('[b]$t[/b]');
      } else if (tag == 'i' || tag == 'em') {
        final t = _renderChildren(c.children);
        if (t.trim().isNotEmpty) sb.write('[i]$t[/i]');
      } else if (tag == 'img') {
        final src = _absUrl(c.attrs['data-src'] ?? c.attrs['src'] ?? '');
        if (src.isNotEmpty && !src.endsWith('.svg')) {
          sb.write('\n[img]$src[/img]\n');
        }
      } else if (tag == 'a') {
        final href = _absUrl(c.attrs['href'] ?? '');
        final t = _renderChildren(c.children).trim();
        if (t.isEmpty) continue;
        if (href.isEmpty || t.contains('[img]')) {
          sb.write(t);
        } else {
          sb.write('[url=$href]$t[/url]');
        }
      } else {
        sb.write(_renderChildren(c.children));
      }
    }
  }
  return sb.toString();
}

String _absUrl(String raw) {
  final u = htmlUnescape(raw).trim();
  if (u.isEmpty) return '';
  if (u.startsWith('http://')) return 'https://${u.substring(7)}';
  if (u.startsWith('https://')) return u;
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('/')) return 'https://4pda.to$u';
  return u.startsWith('index.php')
      ? 'https://4pda.to/forum/$u'
      : 'https://4pda.to/$u';
}

int _parseIsoOrDotDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return 0;
  final iso = DateTime.tryParse(s);
  if (iso != null) return iso.millisecondsSinceEpoch ~/ 1000;
  final dot = RegExp(r'(\d{2})\.(\d{2})\.(\d{2,4})').firstMatch(s);
  if (dot != null) {
    final d = int.parse(dot.group(1)!);
    final m = int.parse(dot.group(2)!);
    var y = int.parse(dot.group(3)!);
    if (y < 100) y += 2000;
    return DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ 1000;
  }
  return 0;
}

/// Разбор ленты новостей с `https://4pda.to/` (или `/page/N/`).
/// Исключает рекламные и рекомендованные виджеты (`utm_source=ngagr`, `data-ztm="0:`).
NewsListPage parseWebNewsList(String html) {
  final items = <NewsItem>[];
  final seen = <int>{};
  final artRe = RegExp(r'<article\b([^>]*)>(.*?)</article>', dotAll: true);
  for (final m in artRe.allMatches(html)) {
    final attrs = m.group(1)!;
    final body = m.group(2)!;
    if (!body.contains('list-post-title')) continue;
    // Отсеиваем блоки «похожие/рекомендованные материалы» из сайдбара/подвала.
    if (attrs.contains('data-ztm="0:') || body.contains('utm_source=ngagr')) {
      continue;
    }

    final idM =
        RegExp(r'itemid="(\d+)"').firstMatch(attrs) ??
        RegExp(r'/\d{4}/\d{2}/\d{2}/(\d+)/').firstMatch(body);
    final id = int.tryParse(idM?.group(1) ?? '') ?? 0;
    if (id <= 0 || !seen.add(id)) continue;

    final titleM = RegExp(
      r'<h2[^>]+class="[^"]*list-post-title[^"]*"[^>]*>(.*?)</h2>',
      dotAll: true,
    ).firstMatch(body);
    final title =
        _plain(titleM?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) continue;

    final imgM =
        RegExp(
          r'<img[^>]+itemprop="image"[^>]+src="([^"]+)"',
        ).firstMatch(body) ??
        RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(body);
    final imageUrl = imgM != null ? _absUrl(imgM.group(1)!) : '';

    final leadM = RegExp(
      r'<div[^>]+itemprop="description"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(body);
    final lead =
        _plain(leadM?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

    final authorM = RegExp(
      r'showuser=(\d+)["\x27][^>]*>(.*?)</a>',
      dotAll: true,
    ).firstMatch(body);
    final authorId = int.tryParse(authorM?.group(1) ?? '') ?? 0;
    final author = _plain(authorM?.group(2) ?? '').trim();

    final commM = RegExp(r'class="v-count"[^>]*>(\d+)<').firstMatch(body);
    final commentsCount = int.tryParse(commM?.group(1) ?? '') ?? 0;

    final timeM =
        RegExp(
          r'itemprop="datePublished"[^>]+content="([^"]+)"',
        ).firstMatch(body) ??
        RegExp(
          r'<em[^>]+class="date"[^>]*>(.*?)</em>',
          dotAll: true,
        ).firstMatch(body);
    final ts = _parseIsoOrDotDate(timeM?.group(1) ?? '');

    final tags = <NewsTag>[];
    for (final tm in RegExp(
      r'<a[^>]+rel="tag"[^>]*>(.*?)</a>|<span[^>]+class="label[^"]*"[^>]*>(.*?)</span>',
      dotAll: true,
    ).allMatches(body)) {
      final name = _plain(tm.group(1) ?? tm.group(2) ?? '').trim();
      if (name.isNotEmpty) tags.add(NewsTag(0, name));
    }

    items.add(
      NewsItem(
        id: id,
        time: ts,
        flags: 0,
        authorId: authorId,
        author: author,
        commentsCount: commentsCount,
        imageUrl: imageUrl,
        title: title,
        lead: lead,
        tags: tags,
      ),
    );
  }
  final total = items.length >= 15 ? items.length * 40 : items.length;
  return NewsListPage(total, items);
}

/// Разбор полной статьи новости и вложенного дерева комментариев.
NewsArticle parseWebNewsArticle(String html, {required int fallbackId}) {
  final titleM =
      RegExp(r'<h1[^>]*>(.*?)</h1>', dotAll: true).firstMatch(html) ??
      RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(html);
  final title =
      _plain(titleM?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  final dateM =
      RegExp(
        r'itemprop="datePublished"[^>]+content="([^"]+)"',
      ).firstMatch(html) ??
      RegExp(r'datatime="([^"]+)"').firstMatch(html) ??
      RegExp(r'<time[^>]*>(.*?)</time>', dotAll: true).firstMatch(html);
  final ts = _parseIsoOrDotDate(dateM?.group(1) ?? '');

  final authorM = RegExp(
    r'class="[^"]*(?:author|autor)[^"]*"[^>]*>.*?showuser=(\d+)["\x27][^>]*>(.*?)</a>',
    dotAll: true,
  ).firstMatch(html);
  final authorId = int.tryParse(authorM?.group(1) ?? '') ?? 0;
  final author = _plain(authorM?.group(2) ?? '').trim();

  final ogImg = RegExp(
    r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
    caseSensitive: false,
  ).firstMatch(html);
  var heroImage = ogImg != null ? _absUrl(ogImg.group(1)!) : '';

  // Вырезаем сбалансированный блок `<div class="article">` (или `content-box`).
  var bodyHtml = '';
  final artOpen =
      RegExp(r'<div[^>]+class="article"[^>]*>').firstMatch(html) ??
      RegExp(r'<div[^>]+class="[^"]*content-box[^"]*"[^>]*>').firstMatch(html);
  if (artOpen != null) {
    final endIdx = _findBalancedTagEnd(html, 'div', artOpen.end);
    bodyHtml = html.substring(artOpen.end, endIdx);
    // Убираем заголовок h1 (он уже показан в шапке экрана).
    bodyHtml = bodyHtml.replaceFirst(
      RegExp(r'<h1[^>]*>.*?</h1>', dotAll: true),
      '',
    );
  }

  final images = <NewsImage>[];
  final seenImgs = <String>{};
  for (final im in RegExp(
    r'<img[^>]+src="([^"]+)"[^>]*>',
    caseSensitive: false,
  ).allMatches(bodyHtml)) {
    final u = _absUrl(im.group(1)!);
    if (u.isEmpty || (u.endsWith('.gif') && u.contains('spacer'))) continue;
    if (heroImage.isEmpty) heroImage = u;
    if (seenImgs.add(u)) {
      images.add(NewsImage(u, 0, 0));
    }
  }

  var bbText = _domToBb(bodyHtml);
  if (bbText.isEmpty) {
    final ogDesc = RegExp(
      r'<meta[^>]+property="og:description"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    bbText = htmlUnescape(ogDesc?.group(1) ?? '').trim();
  }

  // Дерево комментариев (`<ul class="comment-list level-0">...`) через DOM.
  final comments = <NewsComment>[];
  final clMatch = RegExp(
    r'<ul[^>]+class="[^"]*comment-list[^"]*"[^>]*>',
    caseSensitive: false,
  ).firstMatch(html);
  if (clMatch != null) {
    final clEnd = _findBalancedTagEnd(html, 'ul', clMatch.end);
    final clHtml = html.substring(clMatch.start, clEnd + 5);
    final nodes = parseHtmlFragment(clHtml);

    void collectComments(List<HtmlNode> list, int parentId) {
      for (final node in list) {
        if (node is! HtmlEl) continue;
        if (node.name == 'li' && node.attrs.containsKey('data-author-id')) {
          final cAuthorId =
              int.tryParse(node.attrs['data-author-id'] ?? '') ?? 0;
          int cId = 0;
          String nick = '';
          String avatar = '';
          String dateStr = '';
          String contentText = '';
          final childLists = <HtmlEl>[];

          void inspect(HtmlEl el) {
            final idAttr = el.attrs['id'] ?? '';
            if (cId == 0 && idAttr.startsWith('comment-')) {
              cId = int.tryParse(idAttr.substring(8)) ?? 0;
            }
            if (el.hasClass('nickname')) {
              nick = htmlPlainText(el.children).trim();
            } else if (el.hasClass('comment-avatar')) {
              for (final c in el.children.whereType<HtmlEl>()) {
                if (c.name == 'img' && (c.attrs['src'] ?? '').isNotEmpty) {
                  avatar = _absUrl(c.attrs['src']!);
                }
              }
            } else if (el.hasClass('date') && dateStr.isEmpty) {
              dateStr = htmlPlainText(el.children).trim();
            } else if (el.hasClass('content') && contentText.isEmpty) {
              contentText = htmlPlainText(el.children).trim();
            } else if (el.name == 'ul' && el.hasClass('comment-list')) {
              childLists.add(el);
              return;
            }
            for (final ch in el.children.whereType<HtmlEl>()) {
              inspect(ch);
            }
          }

          inspect(node);
          if (cId > 0 && contentText.isNotEmpty) {
            comments.add(
              NewsComment(
                id: cId,
                time: _parseIsoOrDotDate(dateStr),
                flags: 0,
                authorId: cAuthorId,
                author: nick.isEmpty ? 'Гость' : nick,
                parentId: parentId,
                text: contentText,
                karma: 0,
                avatarUrl: avatar,
              ),
            );
          }
          for (final ul in childLists) {
            collectComments(ul.children, cId > 0 ? cId : parentId);
          }
        } else {
          collectComments(node.children, parentId);
        }
      }
    }

    collectComments(nodes, 0);
  }

  return NewsArticle(
    id: fallbackId,
    time: ts,
    authorId: authorId,
    author: author,
    commentsCount: comments.length,
    imageUrl: heroImage,
    title: title.isEmpty ? 'Новость #$fallbackId' : title,
    text: bbText,
    images: images,
    tags: const [],
    comments: comments,
  );
}

/// Разбор списка разделов с `https://4pda.to/forum/index.php?act=idx`.
/// Поддерживает мобильный скин (`fo_<id>` / `board_forum_name`) и десктопный
/// IPB-скин (`borderwrap` / `maintitle` / `ipbtable`).
List<ForumIndexEntry> parseWebForumIndex(String html) {
  final out = <ForumIndexEntry>[];
  final seen = <int>{};

  // Вариант 1: мобильный скин (`<div id="fo_<catId>">`)
  final catBlocks = html.split(RegExp(r'<div id="fo_\d+"[^>]*>'));
  for (var i = 1; i < catBlocks.length; i++) {
    final block = catBlocks[i];
    final catM = RegExp(
      r'<div class="cat_name"[^>]*>.*?<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
    ).firstMatch(block);
    if (catM != null) {
      final cid = int.tryParse(catM.group(1)!) ?? 0;
      final cname = _plain(catM.group(2)!).trim();
      if (cid > 0 && cname.isNotEmpty && seen.add(cid)) {
        out.add(ForumIndexEntry(cid, cname, 16, ''));
      }
    }
    for (final fm in RegExp(
      r'<div class="board_forum_name"[^>]*>.*?<a[^>]+href="([^"]*showforum=(\d+)[^"]*)"[^>]*>(.*?)</a>',
      dotAll: true,
    ).allMatches(block)) {
      final fid = int.tryParse(fm.group(2)!) ?? 0;
      final fname = _plain(fm.group(3)!).trim();
      if (fid > 0 && fname.isNotEmpty && seen.add(fid)) {
        out.add(ForumIndexEntry(fid, fname, 0, ''));
      }
    }
  }
  if (out.isNotEmpty) return out;

  // Вариант 2: десктопный скин IPB (`<div class="borderwrap"` + `maintitle`)
  final stripped = stripPageChrome(html);
  final wraps = stripped.split(
    RegExp(r'<div[^>]+class="[^"]*borderwrap[^"]*"[^>]*>'),
  );
  for (var i = 1; i < wraps.length; i++) {
    final block = wraps[i];
    final mt = RegExp(
      r'<div[^>]+class="[^"]*maintitle[^"]*"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(block);
    if (mt != null) {
      final cm = RegExp(
        r'<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(mt.group(1)!);
      if (cm != null) {
        final cid = int.tryParse(cm.group(1)!) ?? 0;
        final cname = _plain(cm.group(2)!).trim();
        if (cid > 0 && cname.isNotEmpty && seen.add(cid)) {
          out.add(ForumIndexEntry(cid, cname, 16, ''));
        }
      }
    }
    for (final fm in RegExp(
      r'<b[^>]*>\s*<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>\s*</b>',
      dotAll: true,
    ).allMatches(block)) {
      final fid = int.tryParse(fm.group(1)!) ?? 0;
      final fname = _plain(fm.group(2)!).trim();
      if (fid > 0 && fname.isNotEmpty && seen.add(fid)) {
        out.add(ForumIndexEntry(fid, fname, 0, ''));
      }
    }
  }
  if (out.isNotEmpty) return out;

  // Вариант 3: чистый резерв по очищенному телу страницы.
  for (final m in RegExp(
    r'<a[^>]+href="([^"]*showforum=(\d+)[^"]*)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(stripped)) {
    final href = m.group(1)!;
    if (href.contains('markforum') || href.contains('act=auth')) continue;
    final fid = int.tryParse(m.group(2)!) ?? 0;
    final name = _plain(m.group(3)!).trim();
    if (fid > 0 && name.length > 1 && seen.add(fid)) {
      out.add(ForumIndexEntry(fid, name, 0, ''));
    }
  }
  return out;
}

/// Разбор страницы раздела (`showforum=<id>&st=<offset>`).
/// Поддерживает и мобильный (`data-topic`), и десктопный IPB-скин (`ipbtable` / `<tr>`).
ForumPageData parseWebForumPage(
  String html, {
  required int forumId,
  int offset = 0,
}) {
  // 1. Хлебные крошки (`<div id="navstrip">`)
  final crumbs = <Crumb>[];
  final navM = RegExp(
    r'<div id="navstrip"[^>]*>(.*?)</div>',
    dotAll: true,
  ).firstMatch(html);
  if (navM != null) {
    for (final cm in RegExp(
      r'<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
    ).allMatches(navM.group(1)!)) {
      final cid = int.tryParse(cm.group(1)!) ?? 0;
      final cname = _plain(cm.group(2)!).trim();
      if (cid > 0 && cname.isNotEmpty) crumbs.add(Crumb(cid, cname));
    }
  }

  final title =
      crumbs.isNotEmpty
          ? crumbs.last.name
          : _plain(
            RegExp(
                  r'<title>(.*?)</title>',
                  dotAll: true,
                ).firstMatch(html)?.group(1) ??
                '',
          ).replaceAll(RegExp(r'\s*-\s*4PDA.*$'), '').trim();

  // Вырезаем основной контент после `navstrip`, убирая глобальный баннер
  // `globalmesscontent`, чтобы ссылки из него не попадали в темы раздела.
  var body = navM != null ? html.substring(navM.end) : stripPageChrome(html);
  body = body.replaceAll(
    RegExp(
      r'<div[^>]+class="[^"]*globalmesscontent[^"]*"[^>]*>.*?</div>',
      dotAll: true,
    ),
    '',
  );
  final footIdx = body.indexOf('<div id="gfooter"');
  if (footIdx > 0) body = body.substring(0, footIdx);

  // 2. Объявления раздела (`act=announce` с параметром `st=ID` или `id=ID`)
  final announcements = <AnnouncementRef>[];
  final seenAnn = <int>{};
  for (final am in RegExp(
    r'<a[^>]+href="[^"]*act=announce[^"]*(?:st|id)=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(body)) {
    final aid = int.tryParse(am.group(1)!) ?? 0;
    final atitle = _plain(am.group(2)!).trim();
    if (aid > 0 && atitle.isNotEmpty && seenAnn.add(aid)) {
      announcements.add(AnnouncementRef(aid, atitle));
    }
  }

  // 3. Подразделы (мобильный `board_forum_name` + десктопный `<b><a href="...showforum=">`)
  final subforums = <SubforumRef>[];
  final seenSub = <int>{};
  for (final sm in RegExp(
    r'<div class="board_forum_name"[^>]*>.*?<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(body)) {
    final sid = int.tryParse(sm.group(1)!) ?? 0;
    final sname = _plain(sm.group(2)!).trim();
    if (sid > 0 && sid != forumId && sname.isNotEmpty && seenSub.add(sid)) {
      subforums.add(SubforumRef(sid, sname, 0));
    }
  }
  if (subforums.isEmpty) {
    // Десктопный IPB-скин: подразделы в блоке `fo_<forumId>` или `<b><a href="...showforum=">`
    for (final sm in RegExp(
      r'<b[^>]*>\s*<a[^>]+href="([^"]*showforum=(\d+)[^"]*)"[^>]*>(.*?)</a>\s*</b>',
      dotAll: true,
    ).allMatches(body)) {
      final href = sm.group(1)!;
      if (href.contains('markforum') || href.contains('act=auth')) continue;
      final sid = int.tryParse(sm.group(2)!) ?? 0;
      final sname = _plain(sm.group(3)!).trim();
      if (sid > 0 && sid != forumId && sname.isNotEmpty && seenSub.add(sid)) {
        subforums.add(SubforumRef(sid, sname, 0));
      }
    }
  }

  // 4. Темы раздела — Путь A: мобильный скин (`<div data-topic="<tid>">`)
  final topics = <TopicRow>[];
  final seenTopics = <int>{};
  final topicChunks = body.split(RegExp(r'<div[^>]+data-topic="'));
  for (var i = 1; i < topicChunks.length; i++) {
    final chunk = topicChunks[i];
    final tidM = RegExp(r'^(\d+)"').firstMatch(chunk);
    final tid = int.tryParse(tidM?.group(1) ?? '') ?? 0;
    if (tid <= 0 || !seenTopics.add(tid)) continue;

    final titleBlock =
        RegExp(
          r'<div class="topic_title"[^>]*>(.*?)</div>',
          dotAll: true,
        ).firstMatch(chunk)?.group(1) ??
        chunk;
    final tTitle = _extractTopicTitle(titleBlock, tid);
    if (tTitle.isEmpty) continue;

    final isPinned = titleBlock.contains('(!)');
    final isClosed =
        titleBlock.contains('>X<') || titleBlock.contains('Закрыта');
    final flags = (isPinned ? 2 : 0) | (isClosed ? 4 : 0);

    final bodyBlock =
        RegExp(
          r'<div class="topic_body"[^>]*>(.*?)</div>',
          dotAll: true,
        ).firstMatch(chunk)?.group(1) ??
        chunk;
    final descM = RegExp(
      r'<span class="topic_desc"[^>]*>(.*?)</span>',
      dotAll: true,
    ).firstMatch(bodyBlock);
    var desc = _plain(descM?.group(1) ?? '').trim();
    if (desc.startsWith('автор:')) desc = '';

    final lastM = RegExp(
      r'view=getlastpost[^>]*>.*?</a>\s*<a[^>]+href="[^"]*showuser=(\d+)[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
    ).firstMatch(bodyBlock);
    final lastAuthorId = int.tryParse(lastM?.group(1) ?? '') ?? 0;
    final lastAuthor = _plain(lastM?.group(2) ?? '').trim();

    final repliesM = RegExp(r'tpg\(\d+,(\d+)\)').firstMatch(titleBlock);
    final replies = int.tryParse(repliesM?.group(1) ?? '') ?? 0;

    topics.add(
      TopicRow(
        id: tid,
        title: tTitle,
        description: desc,
        flags: flags,
        replies: replies,
        lastTime: 0,
        lastAuthorId: lastAuthorId,
        lastAuthor: lastAuthor,
      ),
    );
  }

  // Путь B: десктопный скин IPB (`<tr ...>` с `showtopic=<tid>` / `tid-link-<tid>`)
  if (topics.isEmpty) {
    for (final rowM in RegExp(
      r'<tr\b[^>]*>(.*?)</tr>',
      dotAll: true,
    ).allMatches(body)) {
      final row = rowM.group(1)!;
      if (!row.contains('showtopic=')) continue;
      // Пропускаем строки подразделов, у которых `showtopic=` стоит только в «Последнем посте».
      if (row.contains('board_forum_name') ||
          RegExp(r'<b[^>]*>\s*<a[^>]+href="[^"]*showforum=').hasMatch(row)) {
        continue;
      }

      int tid = 0;
      String tTitle = '';
      final tidLink = RegExp(
        r'<a[^>]+id="tid-link-(\d+)"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(row);
      if (tidLink != null) {
        tid = int.tryParse(tidLink.group(1)!) ?? 0;
        tTitle =
            _plain(tidLink.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
      } else {
        for (final am in RegExp(
          r'<a[^>]+href="([^"]*showtopic=(\d+)[^"]*)"[^>]*>(.*?)</a>',
          dotAll: true,
        ).allMatches(row)) {
          final href = htmlUnescape(am.group(1)!);
          if (href.contains('view=getlastpost') ||
              href.contains('view=getnewpost') ||
              href.contains('&st=')) {
            continue;
          }
          final candidate =
              _plain(am.group(3)!).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (candidate.isEmpty || RegExp(r'^\d+$').hasMatch(candidate)) {
            continue;
          }
          tid = int.tryParse(am.group(2)!) ?? 0;
          tTitle = candidate;
          break;
        }
      }
      if (tid <= 0 || tTitle.isEmpty || !seenTopics.add(tid)) continue;

      final descM =
          RegExp(
            r'id="tid-desc-\d+"[^>]*>(.*?)</(?:div|span)>',
            dotAll: true,
          ).firstMatch(row) ??
          RegExp(
            r'class="[^"]*desc[^"]*"[^>]*>(.*?)</(?:div|span)>',
            dotAll: true,
          ).firstMatch(row);
      final desc =
          _plain(descM?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

      final users =
          RegExp(
            r'showuser=(\d+)["\x27][^>]*>(.*?)</a>',
            dotAll: true,
          ).allMatches(row).toList();
      final lastAuthorId =
          users.isNotEmpty ? (int.tryParse(users.last.group(1)!) ?? 0) : 0;
      final lastAuthor =
          users.isNotEmpty ? _plain(users.last.group(2)!).trim() : '';

      final repM = RegExp(
        r'who_posted\(\d+\)[^>]*>([\d\s,]+)</a>',
      ).firstMatch(row);
      final replies =
          int.tryParse((repM?.group(1) ?? '').replaceAll(RegExp(r'\D'), '')) ??
          0;

      final isPinned =
          row.contains('Важно:') ||
          row.contains('Закреп') ||
          row.contains('pinned');
      final isClosed = row.contains('t_closed') || row.contains('Закрыта');

      topics.add(
        TopicRow(
          id: tid,
          title: tTitle,
          description: desc,
          flags: (isPinned ? 2 : 0) | (isClosed ? 4 : 0),
          replies: replies,
          lastTime: 0,
          lastAuthorId: lastAuthorId,
          lastAuthor: lastAuthor,
        ),
      );
    }
  }

  // 5. Число страниц (мобильный `var pages = parseInt(N)` + десктопный `st=`)
  var pages = 1;
  final pagesM = RegExp(
    r'var\s+pages\s*=\s*parseInt\((\d+)\)',
  ).firstMatch(html);
  if (pagesM != null) {
    pages = int.tryParse(pagesM.group(1)!) ?? 1;
  } else {
    var maxSt = offset;
    for (final sm in RegExp(
      'showforum=$forumId[^"\']*st=(\\d+)',
    ).allMatches(html)) {
      final st = int.tryParse(sm.group(1)!) ?? 0;
      if (st > maxSt) maxSt = st;
    }
    pages = (maxSt ~/ 30) + 1;
  }
  final totalTopics = pages > 1 ? pages * 30 : offset + topics.length;

  return ForumPageData(
    crumbs: crumbs,
    id: forumId,
    title: title.isEmpty ? 'Раздел #$forumId' : title,
    flags: 0,
    description: '',
    announcements: announcements,
    subforums: subforums,
    totalTopics: totalTopics,
    topics: topics,
    offset: offset,
  );
}

String _extractTopicTitle(String block, int tid) {
  for (final am in RegExp(
    '<a[^>]+href="([^"]*showtopic=$tid[^"]*)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(block)) {
    final href = htmlUnescape(am.group(1)!);
    if (href.contains('view=getnewpost') ||
        href.contains('view=getlastpost') ||
        href.contains('&st=')) {
      continue;
    }
    final txt = _plain(am.group(2)!).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (txt.isNotEmpty && !RegExp(r'^\d+$').hasMatch(txt)) return txt;
  }
  return '';
}

/// Разбор объявления раздела (`act=announce`).
Announcement parseWebAnnouncement(String html) {
  final titleM =
      RegExp(
        r'<div class="maintitle"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(html) ??
      RegExp(r'<h[12][^>]*>(.*?)</h[12]>', dotAll: true).firstMatch(html) ??
      RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(html);
  final title = _plain(titleM?.group(1) ?? '').trim();
  final bodyOpen =
      RegExp(r'<div[^>]+class="postcolor[^"]*"[^>]*>').firstMatch(html) ??
      RegExp(r'<div[^>]+class="post_body[^"]*"[^>]*>').firstMatch(html);
  final text =
      bodyOpen != null
          ? _domToBb(
            html.substring(
              bodyOpen.end,
              _findBalancedTagEnd(html, 'div', bodyOpen.end),
            ),
          )
          : _plain(stripPageChrome(html)).trim();
  return Announcement(title.isEmpty ? 'Объявление' : title, text);
}

/// Разбор списка контактов QMS с `https://4pda.to/forum/index.php?act=qms`.
List<
  ({
    int memberId,
    String nick,
    String avatarUrl,
    int unread,
    int lastMessageTime,
  })
>
parseWebQmsContacts(String html) {
  final out =
      <
        ({
          int memberId,
          String nick,
          String avatarUrl,
          int unread,
          int lastMessageTime,
        })
      >[];
  final seen = <int>{};
  for (final m in RegExp(
    r'<a[^>]+href="[^"]*act=qms[^"]*mid=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final mid = int.tryParse(m.group(1)!) ?? 0;
    if (!seen.add(mid)) continue;
    final body = m.group(2)!;
    final imgM = RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(body);
    final unreadM = RegExp(
      r'class="[^"]*count[^"]*"[^>]*>(\d+)<',
    ).firstMatch(body);
    final nick =
        _plain(
          body.replaceAll(
            RegExp(
              r'<span[^>]+class="[^"]*count[^"]*"[^>]*>.*?</span>',
              dotAll: true,
            ),
            '',
          ),
        ).trim();
    out.add((
      memberId: mid,
      nick: nick.isEmpty ? (mid == 0 ? 'Сообщения 4PDA' : 'ID $mid') : nick,
      avatarUrl: imgM != null ? _absUrl(imgM.group(1)!) : '',
      unread: int.tryParse(unreadM?.group(1) ?? '') ?? 0,
      lastMessageTime: 0,
    ));
  }
  return out;
}

/// Разбор диалогов контакта QMS с `https://4pda.to/forum/index.php?act=qms&mid=<id>`.
List<
  ({
    int id,
    int created,
    int lastMessageTime,
    String title,
    int messageCount,
    int unread,
    int lastMessageId,
  })
>
parseWebQmsDialogs(String html) {
  final out =
      <
        ({
          int id,
          int created,
          int lastMessageTime,
          String title,
          int messageCount,
          int unread,
          int lastMessageId,
        })
      >[];
  final seen = <int>{};
  for (final m in RegExp(
    r'<a[^>]+href="[^"]*act=qms[^"]*[&;]t=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final tid = int.tryParse(m.group(1)!) ?? 0;
    if (tid <= 0 || !seen.add(tid)) continue;
    final title = _plain(m.group(2)!).trim();
    out.add((
      id: tid,
      created: 0,
      lastMessageTime: 0,
      title: title.isEmpty ? 'Диалог #$tid' : title,
      messageCount: 0,
      unread: 0,
      lastMessageId: 0,
    ));
  }
  return out;
}

/// Разбор сообщений диалога QMS с `https://4pda.to/forum/index.php?act=qms&t=<id>`.
({
  int dialogId,
  int created,
  int lastMessageTime,
  String title,
  int contactId,
  String contactNick,
  int totalMessages,
  int lastMessageId,
  List<({int id, int authorId, int time, String text})> messages,
})
parseWebQmsThread(String html, {required int dialogId}) {
  final titleM = RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(html);
  final title = _plain(titleM?.group(1) ?? '').trim();
  final messages = <({int id, int authorId, int time, String text})>[];
  var seq = 1;
  for (final m in RegExp(
    r'<div[^>]+class="[^"]*msg-content[^"]*"[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final end = _findBalancedTagEnd(html, 'div', m.end);
    final bb = _domToBb(html.substring(m.end, end));
    if (bb.isNotEmpty) {
      messages.add((id: seq++, authorId: 0, time: 0, text: bb));
    }
  }
  return (
    dialogId: dialogId,
    created: 0,
    lastMessageTime: 0,
    title: title.isEmpty ? 'Диалог #$dialogId' : title,
    contactId: 0,
    contactNick: '',
    totalMessages: messages.length,
    lastMessageId: messages.isEmpty ? 0 : messages.last.id,
    messages: messages,
  );
}
