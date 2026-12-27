// Диагностика 403 при чтении сайта 4pda.to.
//
//   FOURPDA_MEMBER_ID=123 FOURPDA_HASH=<32 символа> \
//     dart run bin/web_probe.dart [адрес]
//
// По умолчанию проверяет главную, форум и профиль (showuser=ID). Каждый адрес
// запрашивается несколькими наборами заголовков, чтобы увидеть, что именно
// блокируется: сам домен, отсутствие браузерных заголовков или ключ входа.
// Хэш и токены выхода в вывод не попадают. Результат печатается в консоль и
// пишется в web_probe_out.txt: этот файл можно приложить целиком.
import 'dart:io';
import 'dart:typed_data';

import 'package:fourpda_protocol/fourpda_protocol.dart';

const _chrome =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/130.0.0.0 Safari/537.36';

class Variant {
  const Variant(this.name, this.headers, {this.cookies = false});
  final String name;
  final Map<String, String> headers;
  final bool cookies;
}

const _full = <String, String>{
  'User-Agent': _chrome,
  'Accept':
      'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,'
      'image/webp,*/*;q=0.8',
  'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
  'Accept-Encoding': 'gzip',
  'Upgrade-Insecure-Requests': '1',
  'Sec-Fetch-Dest': 'document',
  'Sec-Fetch-Mode': 'navigate',
  'Sec-Fetch-Site': 'none',
  'Sec-Fetch-User': '?1',
  'Cache-Control': 'max-age=0',
};

final _variants = <Variant>[
  const Variant('A: без куки, UA по умолчанию', {}),
  const Variant('B: без куки, UA браузера', {'User-Agent': _chrome}),
  const Variant('C: без куки, полный набор заголовков', _full),
  const Variant('D: куки + полный набор', _full, cookies: true),
  const Variant('F: куки + UA по умолчанию', {}, cookies: true),
  const Variant('G: куки + UA по умолчанию + Accept-Language', {
    'Accept-Language': 'ru,en;q=0.5',
  }, cookies: true),
  Variant('E: куки + полный набор + Referer', {
    ..._full,
    'Referer': 'https://4pda.to/forum/',
    'Sec-Fetch-Site': 'same-origin',
  }, cookies: true),
];

final _out = StringBuffer();
void say(String s) {
  stdout.writeln(s);
  _out.writeln(s);
}

String _redact(String s, String hash) {
  var r = s.replaceAll(RegExp(r'k=[0-9a-f]{32}'), 'k=XXX');
  if (hash.isNotEmpty) r = r.replaceAll(hash, 'XXX');
  return r;
}

Future<void> probe(Uri uri, Variant v, int memberId, String hash) async {
  final allowAny = Platform.environment['PROBE_ALLOW_ANY'] == '1';
  final host = uri.host;
  final own = host == '4pda.to' || host == '4pda.ru' || host == 'www.4pda.to';
  final client =
      HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..autoUncompress = true;
  try {
    final req = await client.getUrl(uri);
    req.followRedirects = false;
    v.headers.forEach((k, val) => req.headers.set(k, val));
    if (v.cookies) {
      if (!own && !allowAny) {
        say('   (куки не отправляются на чужой хост)');
      } else {
        req.headers.set(
          HttpHeaders.cookieHeader,
          'member_id=$memberId; pass_hash=$hash',
        );
      }
    }
    final res = await req.close().timeout(const Duration(seconds: 20));
    final b = BytesBuilder(copy: false);
    await for (final d in res) {
      b.add(d);
    }
    final html = decodeWebBody(
      b.takeBytes(),
      res.headers.value('content-type'),
    );
    final title = RegExp(
      r'<title>(.*?)</title>',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    final snippet =
        html
            .replaceAll(
              RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true),
              ' ',
            )
            .replaceAll(RegExp(r'<[^>]*>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    final h = res.headers;
    String hv(String n) => h.value(n) ?? '-';
    say('${v.name}');
    say('   HTTP ${res.statusCode} ${res.reasonPhrase}, ${html.length} симв.');
    say('   server=${hv('server')} content-type=${hv('content-type')}');
    final loc = h.value('location');
    if (loc != null) say('   location=${_redact(loc, hash)}');
    final special = <String>[
      for (final n in [
        'cf-ray',
        'cf-mitigated',
        'x-ddos-guard',
        'x-served-by',
        'via',
      ])
        if (h.value(n) != null) '$n=${h.value(n)}',
    ];
    if (special.isNotEmpty) say('   ${special.join(' ')}');
    final cookies = [for (final c in res.cookies) c.name];
    if (cookies.isNotEmpty) say('   set-cookie: ${cookies.join(', ')}');
    say('   title=${_redact(title ?? '-', hash).trim()}');
    say(
      '   вошёл=${pageLooksLoggedIn(html)}  '
      'текст: ${_redact(snippet.length > 160 ? snippet.substring(0, 160) : snippet, hash)}',
    );
  } on Object catch (e) {
    say('${v.name}\n   ошибка: $e');
  } finally {
    client.close(force: true);
  }
}

Future<void> main(List<String> args) async {
  final id = int.tryParse(Platform.environment['FOURPDA_MEMBER_ID'] ?? '') ?? 0;
  final hash = Platform.environment['FOURPDA_HASH'] ?? '';
  if (hash.isNotEmpty && hash.length != 32) {
    say('Внимание: хэш должен быть из 32 символов, а передано ${hash.length}.');
  }
  final urls =
      args.isNotEmpty
          ? args
          : [
            'https://4pda.to/',
            'https://4pda.to/forum/',
            if (id > 0) 'https://4pda.to/forum/index.php?showuser=$id',
          ];
  say(
    'web_probe: ${DateTime.now().toIso8601String()}, '
    'member_id ${id > 0 ? 'задан' : 'не задан'}, '
    'хэш ${hash.isEmpty ? 'не задан' : 'задан'}',
  );
  for (final u in urls) {
    say('\n=== $u');
    for (final v in _variants) {
      if (v.cookies && (id == 0 || hash.isEmpty)) continue;
      await probe(Uri.parse(u), v, id, hash);
    }
  }
  File('web_probe_out.txt').writeAsStringSync(_out.toString());
  say('\nГотово. Результат сохранён в web_probe_out.txt');
}
