import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'content.dart';
import 'frames.dart';
import 'topic_web.dart'
    show encodeFormCp1251, htmlPlainText, htmlUnescape, parseHtmlFragment;
import 'transport.dart';
import 'u_codec.dart';
import 'web.dart';

/// Запасной HTTPS-транспорт поверх `https://4pda.to` (Cloudflare).
///
/// Используется автоматически, когда мобильный оператор (4G/LTE) блокирует
/// прямой TCP-сервер приложения `app.4pda.to:993` / `31.131.253.250`, но сам
/// сайт `https://4pda.to` доступен. Транспорт говорит тем же бинарным
/// U-протоколом в памяти, поэтому `FourpdaClient` и все экраны работают без
/// изменений.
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

  // Данные капчи формы входа (`https://4pda.to/forum/index.php?act=auth`)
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
    } catch (_) {
      // Некорректный исходящий кадр игнорируем, не роняя процесс.
    }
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
      // Отправляем контролируемый статус ошибки вместо зависания запроса.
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
    final candidate = WebSession(mid, hash.trim());
    // Проверяем куки на главной форума; даже если сайт временно отдал кеш
    // без флага выхода, не отбрасываем сохранённую сессию, если куки не
    // были явно сброшены.
    try {
      final p = await fetchWebPage(
        candidate,
        'https://4pda.to/forum/index.php?showuser=$mid',
        timeout: const Duration(seconds: 12),
      );
      if (p.status == 200) {
        _web = candidate;
        _emit([id, 0]);
        return;
      }
    } catch (_) {
      // Даже при временном сбое проверки принимаем сохранённую сессию:
      // последующие запросы будут использовать эти куки.
      _web = candidate;
      _emit([id, 0]);
      return;
    }
    _web = candidate;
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

  Future<void> _handleSl(int id, List<Object> args) async {
    final offset = args.isNotEmpty && args[0] is int ? args[0] as int : 0;
    final limit = args.length > 1 && args[1] is int ? args[1] as int : 30;
    final category = args.length > 2 && args[2] is int ? args[2] as int : -1;

    final pageNum = (offset ~/ 30) + 1;
    final catPath = switch (category) {
      1 => 'news/',
      2 => 'articles/',
      3 => 'reviews/',
      4 => 'software/',
      5 => 'games/',
      _ => '',
    };
    final url =
        pageNum <= 1
            ? 'https://4pda.to/$catPath'
            : 'https://4pda.to/${catPath}page/$pageNum/';

    String html;
    if (pageNum == 1 &&
        catPath.isEmpty &&
        _cachedHomeHtml != null &&
        _cachedHomeAt != null &&
        DateTime.now().difference(_cachedHomeAt!) <
            const Duration(seconds: 25)) {
      html = _cachedHomeHtml!;
    } else {
      final p = await fetchWebPage(_web, url);
      html = p.html;
      if (pageNum == 1 && catPath.isEmpty) {
        _cachedHomeHtml = html;
        _cachedHomeAt = DateTime.now();
      }
    }

    final parsed = parseWebNewsList(html);
    final slice =
        parsed.items.length > limit
            ? parsed.items.sublist(0, limit)
            : parsed.items;
    final rows = <Object>[
      for (final n in slice)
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
    _emit([id, 0, parsed.total, rows]);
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
    final p = await fetchWebPage(
      _web,
      'https://4pda.to/forum/index.php?act=idx',
    );
    final entries = parseWebForumIndex(p.html);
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
    final data = parseWebForumPage(p.html, forumId: fid, offset: offset);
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
    final p = await fetchWebPage(
      _web,
      'https://4pda.to/forum/index.php?act=announce&f=0&id=$annId',
    );
    final ann = parseWebAnnouncement(p.html);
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
    if (nextForm != null && html.contains('капч')) {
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
// Чистые HTML-парсеры для HTTPS-режима (покрыты юнит-тестами)
// =========================================================================

String _plain(String html) =>
    htmlPlainText(parseHtmlFragment(html)).replaceAll('\u00A0', ' ');

String _htmlToBbText(String html) {
  var s = html;
  s = s.replaceAll(
    RegExp(
      r'<(script|style|noscript)\b[^>]*>.*?</\1>',
      dotAll: true,
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n');
  s = s.replaceAll(RegExp(r'</div\s*>', caseSensitive: false), '\n');
  s = s.replaceAllMapped(
    RegExp(r'<h[1-4][^>]*>(.*?)</h[1-4]>', dotAll: true, caseSensitive: false),
    (m) => '\n[b]${_plain(m.group(1)!).trim()}[/b]\n',
  );
  s = s.replaceAllMapped(
    RegExp(
      r'<(?:b|strong)[^>]*>(.*?)</(?:b|strong)>',
      dotAll: true,
      caseSensitive: false,
    ),
    (m) => '[b]${_plain(m.group(1)!)}[/b]',
  );
  s = s.replaceAllMapped(
    RegExp(
      r'<(?:i|em)[^>]*>(.*?)</(?:i|em)>',
      dotAll: true,
      caseSensitive: false,
    ),
    (m) => '[i]${_plain(m.group(1)!)}[/i]',
  );
  s = s.replaceAllMapped(
    RegExp(
      r'<blockquote[^>]*>(.*?)</blockquote>',
      dotAll: true,
      caseSensitive: false,
    ),
    (m) => '\n[quote]${_plain(m.group(1)!).trim()}[/quote]\n',
  );
  s = s.replaceAllMapped(
    RegExp(r'<img[^>]+src="([^"]+)"[^>]*>', caseSensitive: false),
    (m) => '\n[img]${_absUrl(m.group(1)!)}[/img]\n',
  );
  s = s.replaceAllMapped(
    RegExp(
      r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    ),
    (m) {
      final href = _absUrl(m.group(1)!);
      final label = _plain(m.group(2)!).trim();
      if (label.isEmpty) return '';
      if (href.isEmpty) return label;
      return '[url=$href]$label[/url]';
    },
  );
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = htmlUnescape(s).replaceAll('\u00A0', ' ');
  s = s.replaceAll(RegExp(r'[ \t]+\n'), '\n');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

String _absUrl(String raw) {
  final u = htmlUnescape(raw).trim();
  if (u.isEmpty) return '';
  if (u.startsWith('http://')) return 'https://${u.substring(7)}';
  if (u.startsWith('https://')) return u;
  if (u.startsWith('//')) return 'https:$u';
  if (u.startsWith('/')) return 'https://4pda.to$u';
  return 'https://4pda.to/$u';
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
NewsListPage parseWebNewsList(String html) {
  final items = <NewsItem>[];
  final seen = <int>{};
  final artRe = RegExp(r'<article\b([^>]*)>(.*?)</article>', dotAll: true);
  for (final m in artRe.allMatches(html)) {
    final attrs = m.group(1)!;
    final body = m.group(2)!;
    if (!body.contains('list-post-title')) continue;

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
      r'<span[^>]+class="label[^"]*"[^>]*>(.*?)</span>',
      dotAll: true,
    ).allMatches(body)) {
      final name = _plain(tm.group(1)!).trim();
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
  final total = items.length >= 20 ? items.length * 40 : items.length;
  return NewsListPage(total, items);
}

/// Разбор полной статьи новости с `https://4pda.to/YYYY/MM/DD/<id>/`.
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
    r'class="[^"]*author[^"]*"[^>]*>.*?showuser=(\d+)["\x27][^>]*>(.*?)</a>',
    dotAll: true,
  ).firstMatch(html);
  final authorId = int.tryParse(authorM?.group(1) ?? '') ?? 0;
  final author = _plain(authorM?.group(2) ?? '').trim();

  final ogImg = RegExp(
    r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
    caseSensitive: false,
  ).firstMatch(html);
  var heroImage = ogImg != null ? _absUrl(ogImg.group(1)!) : '';

  // Вырезаем тело статьи: от `<div class="article">` (или `<div class="content-box">`)
  // до секции комментариев или подвала статьи.
  var bodyHtml = '';
  final startIdx = html.indexOf('<div class="article">');
  if (startIdx >= 0) {
    final endCandidates =
        <int>[
          html.indexOf('<div class="materials-box', startIdx),
          html.indexOf('<section id="comments', startIdx),
          html.indexOf('<div id="comments', startIdx),
          html.indexOf('<ul class="comment-list', startIdx),
          html.indexOf('</article>', startIdx),
        ].where((i) => i > startIdx).toList();
    final endIdx =
        endCandidates.isEmpty
            ? (startIdx + 60000).clamp(0, html.length)
            : (endCandidates..sort()).first;
    bodyHtml = html.substring(startIdx, endIdx);
    // Убираем заголовок h1 и article-meta, чтобы они не дублировались в тексте.
    bodyHtml = bodyHtml.replaceFirst(
      RegExp(
        r'<div class="article-header">.*?<div class="article-anons">',
        dotAll: true,
      ),
      '<div>',
    );
    bodyHtml = bodyHtml.replaceAll(
      RegExp(r'<div class="article-meta">.*?</div>\s*</div>', dotAll: true),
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
    if (u.isEmpty || u.endsWith('.gif') && u.contains('spacer')) continue;
    if (heroImage.isEmpty) heroImage = u;
    if (seenImgs.add(u)) {
      images.add(NewsImage(u, 0, 0));
    }
  }

  // Преобразуем HTML статьи в чистый BBCode для рендера через `BbCodeView`.
  var bbText = _htmlToBbText(bodyHtml);
  if (bbText.isEmpty) {
    final ogDesc = RegExp(
      r'<meta[^>]+property="og:description"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    bbText = htmlUnescape(ogDesc?.group(1) ?? '').trim();
  }

  // Комментарии к новости (`<ul class="comment-list ...">`).
  final comments = <NewsComment>[];
  final commListStart = html.indexOf('comment-list');
  if (commListStart >= 0) {
    final commSection = html.substring(commListStart);
    final itemRe = RegExp(
      r'<li\b[^>]*data-author-id="(\d+)"[^>]*>.*?<div id="comment-(\d+)">(.*?)</div>\s*(?=<ul|<li|</li)',
      dotAll: true,
    );
    for (final cm in itemRe.allMatches(commSection)) {
      final cAuthorId = int.tryParse(cm.group(1)!) ?? 0;
      final cId = int.tryParse(cm.group(2)!) ?? 0;
      final chunk = cm.group(3)!;
      final nickM = RegExp(
        r'<span class="nickname"[^>]*>(.*?)</span>',
        dotAll: true,
      ).firstMatch(chunk);
      final avaM = RegExp(
        r'class="comment-avatar"[^>]*>.*?<img[^>]+src="([^"]+)"',
        dotAll: true,
      ).firstMatch(chunk);
      final dateCM = RegExp(
        r'<a class="date"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(chunk);
      final textM = RegExp(
        r'<div class="content"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(chunk);
      final text = _plain(textM?.group(1) ?? '').trim();
      if (cId > 0 && text.isNotEmpty) {
        comments.add(
          NewsComment(
            id: cId,
            time: _parseIsoOrDotDate(dateCM?.group(1) ?? ''),
            flags: 0,
            authorId: cAuthorId,
            author: _plain(nickM?.group(1) ?? '').trim(),
            parentId: 0,
            text: text,
            karma: 0,
            avatarUrl: avaM != null ? _absUrl(avaM.group(1)!) : '',
          ),
        );
      }
    }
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
List<ForumIndexEntry> parseWebForumIndex(String html) {
  final out = <ForumIndexEntry>[];
  final seen = <int>{};
  // На мобильной вёрстке 4PDA каждый блок категории имеет `<div id="fo_<id>" ...>`
  // с `<div class="cat_name">...<a href="...showforum=<id>">...</a></div>`
  // и строками `<div class="board_forum_name">...<a href="...showforum=<fid>">...</a>`.
  final catBlocks = html.split(RegExp(r'<div id="fo_\d+"[^>]*>'));
  for (var i = 1; i < catBlocks.length; i++) {
    final block = catBlocks[i];
    final catM = RegExp(
      r'<div class="cat_name"[^>]*>.*?<a[^>]+href="[^"]*showforum=(\d+)"[^>]*>(.*?)</a>',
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
  // Запасной разбор для полной/другой разметки форума.
  if (out.isEmpty) {
    for (final m in RegExp(
      r'<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
    ).allMatches(html)) {
      final fid = int.tryParse(m.group(1)!) ?? 0;
      final name = _plain(m.group(2)!).trim();
      if (fid > 0 && name.length > 1 && seen.add(fid)) {
        out.add(ForumIndexEntry(fid, name, 0, ''));
      }
    }
  }
  return out;
}

/// Разбор страницы раздела с `https://4pda.to/forum/index.php?showforum=<id>&st=<offset>`.
ForumPageData parseWebForumPage(
  String html, {
  required int forumId,
  int offset = 0,
}) {
  // Хлебные крошки (`<div id="navstrip">`)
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

  // Подразделы (`<div class="board_forum_name">`)
  final subforums = <SubforumRef>[];
  final seenSub = <int>{};
  for (final sm in RegExp(
    r'<div class="board_forum_name"[^>]*>.*?<a[^>]+href="[^"]*showforum=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final sid = int.tryParse(sm.group(1)!) ?? 0;
    final sname = _plain(sm.group(2)!).trim();
    if (sid > 0 && sid != forumId && sname.isNotEmpty && seenSub.add(sid)) {
      subforums.add(SubforumRef(sid, sname, 0));
    }
  }

  // Объявления раздела (`act=announce&...&id=<aid>`)
  final announcements = <AnnouncementRef>[];
  final seenAnn = <int>{};
  for (final am in RegExp(
    r'<a[^>]+href="[^"]*act=announce[^"]*id=(\d+)[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final aid = int.tryParse(am.group(1)!) ?? 0;
    final atitle = _plain(am.group(2)!).trim();
    if (aid > 0 && atitle.isNotEmpty && seenAnn.add(aid)) {
      announcements.add(AnnouncementRef(aid, atitle));
    }
  }

  // Темы (`<div data-topic="<tid>">...`)
  final topics = <TopicRow>[];
  final seenTopics = <int>{};
  final topicChunks = html.split(RegExp(r'<div data-topic="'));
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
        '';
    final linkM = RegExp(
      r'<a[^>]+href="[^"]*showtopic=\d+"[^>]*>(.*?)</a>',
      dotAll: true,
    ).firstMatch(titleBlock);
    final tTitle = _plain(linkM?.group(1) ?? '').trim();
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

  // Число страниц (`var pages = parseInt(N);`)
  final pagesM = RegExp(
    r'var\s+pages\s*=\s*parseInt\((\d+)\)',
  ).firstMatch(html);
  final pages = int.tryParse(pagesM?.group(1) ?? '') ?? 1;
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
  final bodyM =
      RegExp(
        r'<div class="postcolor"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(html) ??
      RegExp(
        r'<div class="post_body"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(html);
  final text = bodyM != null ? _htmlToBbText(bodyM.group(1)!) : _plain(html);
  return Announcement(title.isEmpty ? 'Объявление' : title, text);
}

/// Упрощённый разбор списка контактов QMS с `https://4pda.to/forum/index.php?act=qms`.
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
    r'<div[^>]+class="[^"]*msg-content[^"]*"[^>]*>(.*?)</div>',
    dotAll: true,
  ).allMatches(html)) {
    final bb = _htmlToBbText(m.group(1)!);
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
