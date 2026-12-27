// Сохранить страницу сайта 4pda.to в UTF-8 файл.
//
//   dart run bin/web_fetch.dart "<адрес>" [файл.html]
//
// Без входа (как гость) по умолчанию. Для страниц, где нужен вход
// (избранное, упоминания, форма регистрации и т. п.), передай cookie из
// браузера через переменные окружения:
//
//   FOURPDA_MEMBER_ID=<id> FOURPDA_HASH=<pass_hash> dart run bin/web_fetch.dart ...
//
// В сохранённом файле вырезаются хэш, токены выхода и скрытые токены форм,
// поэтому файл можно прикладывать. Cookie уходят только на хосты 4PDA, а
// заголовок User-Agent не подменяется (иначе Cloudflare отвечает 403).
import 'dart:io';

import 'package:fourpda_protocol/fourpda_protocol.dart';

String redact(String html, String hash) {
  var r = html
      .replaceAll(RegExp(r'k=[0-9a-f]{32}'), 'k=XXX')
      .replaceAll(RegExp(r'dlsess=[0-9a-f]+'), 'dlsess=XXX')
      .replaceAll(
        RegExp(r'(auth_key|secure_hash|md5check|session_id)=[0-9a-zA-Z]{16,}'),
        r'$1=XXX',
      )
      .replaceAll(RegExp(r'value="[0-9a-f]{32}"'), 'value="XXX"');
  if (hash.isNotEmpty) r = r.replaceAll(hash, 'XXX');
  return r;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'использование: dart run bin/web_fetch.dart <url> [файл.html]',
    );
    exit(2);
  }
  final id = int.tryParse(Platform.environment['FOURPDA_MEMBER_ID'] ?? '') ?? 0;
  final hash = Platform.environment['FOURPDA_HASH'] ?? '';
  final session = (id > 0 && hash.isNotEmpty) ? WebSession(id, hash) : null;
  final page = await fetchWebPage(session, args[0]);
  final out = args.length > 1 ? args[1] : 'page.html';
  // файл сохраняется в UTF-8, поэтому метка windows-1251 внутри неверна
  final html = redact(
    page.html.replaceAll(
      RegExp("charset=[\"']?windows-1251[\"']?", caseSensitive: false),
      'charset=utf-8',
    ),
    hash,
  );
  File(out).writeAsStringSync(html);
  stdout.writeln(
    'HTTP ${page.status}, ${page.html.length} симв. -> $out'
    '${session == null ? ' (гость)' : ', вход: ${page.loggedIn ? 'да' : 'НЕТ'}'}',
  );
  if (page.status != 200) {
    stdout.writeln('страница не получена, код ${page.status}');
  }
}
