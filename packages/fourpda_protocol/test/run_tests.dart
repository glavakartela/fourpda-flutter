// Dependency-free protocol test suite: dart run test/run_tests.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fourpda_protocol/fourpda_protocol.dart';

final _tests = <(String, Future<void> Function())>[];
void test(String name, Future<void> Function() body) =>
    _tests.add((name, body));

void expect(bool cond, [String msg = 'проверка не прошла']) {
  if (!cond) throw StateError(msg);
}

bool deepEq(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEq(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

void expectEq(Object? a, Object? b, [String? what]) {
  if (!deepEq(a, b)) {
    final m = '${what ?? 'не равно'}:\n  $a\n  !=\n  $b';
    throw StateError(m.length > 600 ? m.substring(0, 600) : m);
  }
}

Uint8List hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

String fx(String name) => 'test/fixtures/$name';

/// Minimal mock server mimicking captured 4PDA protocol behavior.
class MockServer {
  MockServer({this.ws = false, this.hang = false});
  final bool ws, hang;
  late ServerSocket _srv;
  final List<String> cmds = [];
  final List<int> rawIds = [];
  final Map<String, List<Object>> lastArgs = {};
  int pongs = 0;
  String? handshakeHead;
  bool _pinged = false;
  final List<(int, int)> _held = [];

  Future<int> start() async {
    _srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _srv.listen(_onConn);
    return _srv.port;
  }

  Future<void> stop() => _srv.close();

  void _onConn(Socket s) {
    final parser = InboundParser(persistentInflate: false);
    var upgraded = !ws;
    final hs = BytesBuilder();
    s.listen(
      (Uint8List data) {
        if (hang) return;
        if (!upgraded) {
          hs.add(data);
          final b = hs.toBytes();
          var i = -1;
          for (var k = 0; k + 3 < b.length; k++) {
            if (b[k] == 13 &&
                b[k + 1] == 10 &&
                b[k + 2] == 13 &&
                b[k + 3] == 10) {
              i = k;
              break;
            }
          }
          if (i < 0) return;
          handshakeHead = ascii.decode(b.sublist(0, i));
          // Send 101 response and first frame in one segment to test trailing data.
          s.add([
            ...ascii.encode(
              'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n'
              'Connection: Upgrade\r\nSec-WebSocket-Protocol: app\r\n\r\n',
            ),
            ...buildFrame(encodeU([777, 0, 'привет']), compress: false),
          ]);
          upgraded = true;
          data = Uint8List.fromList(b.sublist(i + 4));
          if (data.isEmpty) return;
        }
        for (final f in parser.feed(data)) {
          _handle(s, f);
        }
      },
      onError: (_) {},
      onDone: s.destroy,
    );
  }

  void _send(Socket s, List<Object> m) =>
      s.add(buildFrame(encodeU(m), compress: false));

  void _handle(Socket s, Frame f) {
    if (f.opcode == opPong) {
      pongs++;
      return;
    }
    if (f.opcode != opText) return;
    final m = decodeU(f.payload);
    final rid = (m[0] as int) & 0x0FFFFFFF;
    final cmd = m[1] as String;
    final args = m.sublist(2);
    cmds.add(cmd);
    lastArgs[cmd] = args;
    rawIds.add(m[0] as int);
    switch (cmd) {
      case 'ah':
        if (!_pinged) {
          _pinged = true;
          s.add(buildFrame(const [], opcode: opPing, compress: false));
        }
        _send(s, [rid, 0, '0.2.2']);
      case 'ma':
        _send(s, [rid, args[1] == 'good' ? 0 : 1]);
      case 'zz': // Hold three requests and reply in reverse order.
        _held.add((rid, args[0] as int));
        if (_held.length == 3) {
          for (final h in _held.reversed) {
            _send(s, [h.$1, 0, h.$2]);
          }
          _held.clear();
        }
      case 'ml':
        // [login, password, hidden, code]: 'cap' -> captcha (status 4),
        // 'bad' -> rejected, 'odd' -> malformed OK body, else success.
        final login = args[0] as String, code = args[3] as int;
        if (login == 'bad') {
          _send(s, [rid, 1]);
        } else if (login == 'odd') {
          _send(s, [rid, 0]);
        } else if (login == 'cap' && code != 4242) {
          _send(s, [rid, 4, 'http://x/captcha.png']);
        } else {
          _send(s, [rid, 0, 7, 'k' * 32, 'extra']);
        }
      case 'ql':
        if (args.isEmpty) {
          _send(s, [
            rid,
            0,
            [
              [11, 'anna', 3, 'http://a/1.png', 1000, 900, 0, []],
              [12, 'boris', 7, '', 0, 800, 2, []],
              [
                0,
                'Сообщения 4PDA',
                0,
                '',
                0,
                950,
                0,
                [
                  [7001, 50, 950, 'Оповещения', 38, 0, 126812331],
                ],
              ],
            ],
          ]);
        } else {
          _send(s, [
            rid,
            0,
            [
              [
                args[0] as int,
                'anna',
                3,
                'http://a/1.png',
                1000,
                900,
                0,
                [
                  [501, 100, 900, 'Тема диалога', 3, 0, 9003],
                ],
              ],
            ],
          ]);
        }
      case 'qt':
        _send(s, [
          rid,
          0,
          args[0] as int,
          100,
          900,
          'Тема диалога',
          11,
          'anna',
          3,
          'http://a/1.png',
          1000,
          3,
          0,
          9003,
          0,
          [
            [9001, 11, 800, 'привет [b]мир[/b]', []],
            [
              9002,
              7,
              850,
              'ответ',
              [
                [36193219, 1, 'f.png', 618362, 'x', 225, 500],
              ],
            ],
            [9003, 11, 900, 'ок', []],
          ],
        ]);
      case 'fs':
        // Synthetic forum: id 10 has 120 topics and subforum 11 (3 topics).
        final fid = args[0] as int, off = args[1] as int, lim = args[2] as int;
        final totalT = fid == 10 ? 120 : 3;
        final rows = <Object>[
          for (var k = off; k < totalT && k < off + lim; k++)
            [
              1000 + fid * 1000 + k,
              k % 40 == 7 ? 'Redmi Note 5 Pro: прошивка #$k' : 'Тема $k',
              '',
              96,
              k,
              1700000000 + k,
              5,
              'user$k',
            ],
        ];
        _send(s, [
          rid,
          0,
          [
            [1, fid, 'Раздел $fid'],
          ],
          fid,
          'Раздел $fid',
          64,
          '',
          <Object>[],
          fid == 10
              ? <Object>[
                [11, 'Подраздел', 96],
              ]
              : <Object>[],
          totalT,
          rows,
        ]);
      case 'sl':
        final noff = args[0] as int, nlim = args[1] as int;
        _send(s, [
          rid,
          0,
          95,
          [
            for (var k = noff; k < 95 && k < noff + nlim; k++)
              [
                5000 - k,
                1700000000 - k,
                0,
                <Object>[],
                64,
                1,
                'Автор',
                0,
                'http://img/$k.jpg',
                k % 30 == 3 ? 'HyperOS 4 вышла' : 'Новость $k',
                'лид $k',
                <Object>[],
                [
                  [1, 'Xiaomi'],
                  [2, '!!red'],
                ],
              ],
          ],
        ]);
      case 'sa':
        _send(s, [
          rid,
          0,
          args[0] as int,
          1700000000,
          0,
          <Object>[],
          80,
          1,
          'Автор',
          0,
          'http://img/a.jpg',
          'Заголовок',
          '[b]Полный[/b] текст [attachment]',
          [
            [1, 'http://img/1.jpg', 800, 600, '', ''],
          ],
          [
            [1, 'Xiaomi'],
          ],
          <Object>[],
          <Object>[],
        ]);
      case 'fj':
        // Match real server: wrong argument layout returns status 3.
        _send(
          s,
          args.length == 2
              ? [
                rid,
                0,
                [
                  [1, 1700000000, 'u', 'привет'],
                ],
              ]
              : [rid, 3],
        );
      case 'fn':
        _send(s, [rid, 0, 'Правила', '[b]Не флудить[/b]']);
      case 'ms':
        _send(s, [
          rid,
          0,
          7,
          'tester',
          8,
          233,
          'http://a/me.png',
          20,
          30,
          0,
          0,
          <Object>[],
          0,
          0,
        ]);
      case 'hang':
        break;
      default:
        _send(s, [rid, 4]);
    }
  }
}

Future<int> deadPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

Endpoint ep(int port, [TransportKind k = TransportKind.rawTcp]) =>
    Endpoint('127.0.0.1', port, k);

Future<void> main() async {
  // ---------- u codec
  test('u: roundtrip и точное совпадение байтов с Python-кодеком', () async {
    final j = jsonDecode(File(fx('u_cases.json')).readAsStringSync()) as Map;
    for (final c in j['roundtrip'] as List) {
      final v = (c as Map)['value'] as List<Object?>;
      final bytes = hex(c['hex'] as String);
      expectEq(encodeU(v), bytes, 'encode ${c['hex']}');
      expectEq(decodeU(bytes), v, 'decode ${c['hex']}');
    }
  });
  test('u: терпимость парсера, cp1251, \\t, \\u, 0x98', () async {
    final j = jsonDecode(File(fx('u_cases.json')).readAsStringSync()) as Map;
    for (final c in j['decode_only'] as List) {
      expectEq(
        decodeU(hex((c as Map)['hex'] as String)),
        c['value'],
        c['hex'] as String,
      );
    }
  });
  test('u: некорректный ввод даёт UFormatException', () async {
    final j = jsonDecode(File(fx('u_cases.json')).readAsStringSync()) as Map;
    for (final h in j['bad'] as List) {
      var threw = false;
      try {
        decodeU(hex(h as String));
      } on UFormatException {
        threw = true;
      }
      expect(threw, 'должно упасть: $h');
    }
    var threw = false;
    try {
      encodeU([4294967296]);
    } on RangeError {
      threw = true;
    }
    expect(threw, 'int32 переполнение');
  });

  // ---------- frames
  test(
    'кадры: настоящий поток сервера (общий inflate, ping, несжатый), любые куски',
    () async {
      final stream = File(fx('server_stream.bin')).readAsBytesSync();
      final expected =
          jsonDecode(File(fx('server_messages.json')).readAsStringSync())
              as List;
      for (final chunk in [1, 7, 64, 1000, stream.length]) {
        final p = InboundParser();
        final msgs = <Object>[];
        var pings = 0;
        for (var i = 0; i < stream.length; i += chunk) {
          final end = i + chunk > stream.length ? stream.length : i + chunk;
          for (final f in p.feed(stream.sublist(i, end))) {
            if (f.opcode == opPing) {
              pings++;
            } else {
              msgs.add(decodeU(f.payload));
            }
          }
        }
        expectEq(msgs, expected, 'куски по $chunk');
        expect(pings == 1, 'ping не найден при кусках $chunk');
      }
    },
  );
  test(
    'кадры: клиентские кадры (сжатие, длины 5/200/70000, маска, пачка)',
    () async {
      for (final n in [5, 200, 70000]) {
        final payload = Uint8List.fromList(
          List<int>.generate(n, (i) => (i * 31) & 0xFF),
        );
        for (final mask in [false, true]) {
          final frame = buildFrame(payload, mask: mask);
          final f = InboundParser(persistentInflate: false).feed(frame);
          expect(f.length == 1 && f[0].opcode == opText, 'один кадр n=$n');
          expectEq(f[0].payload, payload, 'n=$n mask=$mask');
        }
      }
      final a = buildFrame(encodeU([1, 'a'])),
          b = buildFrame(encodeU([2, 'б']));
      final both = InboundParser(persistentInflate: false).feed([...a, ...b]);
      expect(both.length == 2, 'пачка из двух кадров');
      expectEq(decodeU(both[1].payload), [2, 'б']);
    },
  );

  // ---------- network
  test(
    'клиент: вход, ping->pong, конвейер вперемешку, неизвестная команда',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(port)],
      );
      expect(s.protocolVersion == '0.2.2', 'версия протокола');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(srv.pongs == 1, 'сервер должен получить pong');
      final r = await Future.wait([
        for (var i = 1; i <= 3; i++) s.client.call('zz', [i * 10]),
      ]);
      expectEq(
        [for (final x in r) x.body[0]],
        [10, 20, 30],
        'ответы по своим id',
      );
      final u = await s.client.call('qq');
      expect(!u.ok && u.status == 4, 'status 4');
      await s.client.close();
      await srv.stop();
    },
  );
  test(
    'клиент: флаги в старших битах id уходят на сервер, ответ без флагов сопоставляется',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(port)],
      );
      final r = await s.client.call('qq', const [], 1);
      expect(r.status == 4, 'ответ сопоставлен');
      expect(
        srv.rawIds.last >> 28 == 1,
        'флаг 1 в битах 28+, id=${srv.rawIds.last}',
      );
      expect((srv.rawIds.last & 0x0FFFFFFF) == r.id, 'базовый id совпал');
      await s.client.close();
      await srv.stop();
    },
  );
  test('клиент: неверный хэш -> AuthException', () async {
    final srv = MockServer();
    final port = await srv.start();
    var got = -1;
    try {
      await connectSession(
        memberId: 7,
        sessionHash: 'bad',
        candidates: [ep(port)],
      );
    } on AuthException catch (e) {
      got = e.status;
    }
    expect(got == 1, 'ожидался AuthException(1)');
    await srv.stop();
  });
  test('клиент: нет ответа -> RequestTimeout, остальное живо', () async {
    final srv = MockServer();
    final port = await srv.start();
    final s = await connectSession(
      memberId: 7,
      sessionHash: 'good',
      candidates: [ep(port)],
    );
    var timedOut = false;
    try {
      await s.client.call(
        'hang',
        const [],
        0,
        const Duration(milliseconds: 200),
      );
    } on RequestTimeout {
      timedOut = true;
    }
    expect(timedOut, 'таймаут');
    expect(
      (await s.client.call('qq')).status == 4,
      'клиент жив после таймаута',
    );
    await s.client.close();
    await srv.stop();
  });
  test(
    'upgrade: заголовки как у приложения, кадр в одном сегменте с 101 не теряется',
    () async {
      final srv = MockServer(ws: true);
      final port = await srv.start();
      final t = await openEndpoint(
        ep(port, TransportKind.tcpWebSocket),
        const Duration(seconds: 2),
      );
      final c = FourpdaClient(t);
      final first = await c.unsolicited.first.timeout(
        const Duration(seconds: 2),
      );
      expectEq(first, [777, 0, 'привет'], 'кадр после 101');
      final h = srv.handshakeHead!;
      expect(h.startsWith('GET /ws/ HTTP/1.1'), 'GET /ws/');
      expect(h.contains('Sec-WebSocket-Protocol: app'), 'subprotocol');
      expect(
        h.contains('Upgrade: websocket') &&
            h.contains('Sec-WebSocket-Version: 13'),
        'upgrade',
      );
      expect(
        !h.toLowerCase().contains('origin') &&
            !h.toLowerCase().contains('user-agent'),
        'без Origin и User-Agent, как у приложения',
      );
      await c.close();
      await srv.stop();
    },
  );

  // ---------- auth & QMS
  test('подключение без хэша: только ah, не авторизовано', () async {
    final srv = MockServer();
    final port = await srv.start();
    final s = await connectSession(candidates: [ep(port)]);
    expect(!s.authenticated, 'не авторизовано');
    await s.client.call('qq');
    expect(
      srv.cmds.first == 'ah' && !srv.cmds.contains('ma'),
      'ma не отправлялся',
    );
    await s.client.close();
    await srv.stop();
  });
  test(
    'вход: пароль не уходит по каналу без TLS без явного согласия',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final s = await connectSession(candidates: [ep(port)]);
      var refused = false;
      try {
        await loginWithPassword(s, login: 'u', password: 'p');
      } on InsecureTransportException {
        refused = true;
      }
      expect(refused, 'должен отказать');
      expect(!srv.cmds.contains('ml'), 'пакет ml на сервер не уходил');
      await s.client.close();
      await srv.stop();
    },
  );
  test('вход: успех, отказ, капча в два шага, кривой ответ', () async {
    final srv = MockServer();
    final port = await srv.start();
    final s = await connectSession(candidates: [ep(port)]);
    Future<LoginOutcome> go(String login, [int code = 0]) => loginWithPassword(
      s,
      login: login,
      password: 'pw',
      hidden: true,
      captcha: code,
      allowPlaintext: true,
    );

    final bad = await go('bad');
    expect(bad is LoginRejected && bad.status == 1, 'отказ со статусом 1');
    expect(!s.authenticated, 'после отказа не авторизован');

    final cap = await go('cap');
    expect(
      cap is LoginCaptchaRequired && cap.challenge == 'http://x/captcha.png',
      'капча',
    );
    expectEq(srv.lastArgs['ml'], [
      'cap',
      'pw',
      1,
      0,
    ], 'аргументы первой попытки');
    final ok = await go('cap', 4242);
    expectEq(srv.lastArgs['ml'], [
      'cap',
      'pw',
      1,
      4242,
    ], 'код капчи ушёл 4-м аргументом');
    expect(
      ok is LoginSuccess && ok.memberId == 7 && ok.loginKey == 'k' * 32,
      'успех с ключом',
    );
    expect(s.authenticated, 'после успеха авторизован');

    var odd = false;
    try {
      await go('odd');
    } on ProtocolException {
      odd = true;
    }
    expect(odd, 'пустое тело успеха -> ProtocolException');
    await s.client.close();
    await srv.stop();
  });
  test('QMS: контакты, диалоги контакта, последние сообщения (-N)', () async {
    final srv = MockServer();
    final port = await srv.start();
    final s = await connectSession(
      memberId: 7,
      sessionHash: 'good',
      candidates: [ep(port)],
    );
    final cs = await s.client.qmsContacts();
    expect(
      cs.length == 3 && cs[0].nick == 'anna' && cs[1].unread == 2,
      'контакты',
    );
    expect(!cs[0].isSystem && cs[2].isSystem, 'системный контакт id 0');
    expect(
      cs[2].dialogs.single.title == 'Оповещения' &&
          cs[2].dialogs.single.messageCount == 38,
      'диалог оповещений приходит внутри ql',
    );
    expect(
      cs[0].dialogs.isEmpty && cs[0].lastMessageTime == 900,
      'в ql [] диалогов нет',
    );
    final ds = await s.client.qmsDialogs(11);
    expectEq(srv.lastArgs['ql'], [11], 'ql [id]');
    expect(
      ds.length == 1 &&
          ds[0].id == 501 &&
          ds[0].messageCount == 3 &&
          ds[0].lastMessageId == 9003,
      'диалог',
    );
    final t = await s.client.qmsThread(501, last: 30);
    expectEq(srv.lastArgs['qt'], [501, 0, -30], 'qt [id, 0, -N]');
    expect(
      t.title == 'Тема диалога' &&
          t.contactNick == 'anna' &&
          t.totalMessages == 3,
      'заголовок',
    );
    expect(
      t.messages.length == 3 &&
          t.messages[1].attachments.single.name == 'f.png',
      'сообщения и вложение',
    );
    expect(
      t.messages[0].text == 'привет [b]мир[/b]' && t.messages[1].authorId == 7,
      'текст BBCode как есть',
    );
    await s.client.close();
    await srv.stop();
  });
  test('QMS: парсеры терпимы к обрезанным и странным данным', () async {
    final c = QmsContact.fromList(<Object>[5, 'x']);
    expect(
      c.memberId == 5 &&
          c.nick == 'x' &&
          c.avatarUrl == '' &&
          c.dialogs.isEmpty,
      'короткий контакт',
    );
    final t = QmsThread.fromBody(<Object>[]);
    expect(t.messages.isEmpty && t.title == '', 'пустое тело');
    final m = QmsMessage.fromList(<Object>[
      1,
      2,
      3,
      'т',
      <Object>[7, 'мусор'],
    ]);
    expect(m.attachments.isEmpty, 'вложение не списком игнорируется');
  });

  // ---------- endpoint selection
  test(
    'endpoint: упавший первый -> следующий, preferred идёт первым',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final dead = await deadPort();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(dead), ep(port)],
        perAttempt: const Duration(seconds: 2),
      );
      expect(s.endpoint == ep(port), 'выбран рабочий');
      await s.client.close();
      // Attempt order with preferred endpoint.
      final order = <int>[];
      final res = await connectBest<int>([ep(1), ep(2), ep(3)], (e, t) async {
        order.add(e.port);
        return e.port;
      }, preferred: ep(3));
      expect(
        res.endpoint == ep(3) && order.first == 3,
        'preferred первым: $order',
      );
      await srv.stop();
    },
  );
  test(
    'endpoint: зависший upgrade не блокирует, побеждает следующий (ступенька)',
    () async {
      final hung = MockServer(ws: true, hang: true), good = MockServer();
      final hp = await hung.start(), gp = await good.start();
      final sw = Stopwatch()..start();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(hp, TransportKind.tcpWebSocket), ep(gp)],
        perAttempt: const Duration(seconds: 5),
        stagger: const Duration(milliseconds: 150),
      );
      sw.stop();
      expect(s.endpoint == ep(gp), 'выбран живой путь');
      expect(
        sw.elapsedMilliseconds < 2000,
        'быстрее таймаута, ${sw.elapsedMilliseconds} мс',
      );
      await s.client.close();
      await hung.stop();
      await good.stop();
    },
  );
  test(
    'endpoint: все пути недоступны -> ConnectException со списком причин',
    () async {
      final a = await deadPort(), b = await deadPort();
      var msg = '';
      try {
        await connectSession(
          memberId: 7,
          sessionHash: 'x',
          candidates: [ep(a), ep(b)],
          perAttempt: const Duration(seconds: 1),
        );
      } on ConnectException catch (e) {
        msg = e.toString();
        expect(e.errors.length == 2, 'две причины');
      }
      expect(
        msg.contains(':$a') && msg.contains(':$b'),
        'в сообщении оба адреса',
      );
    },
  );
  test('endpoint: сохранение и чтение предпочтительного пути', () async {
    final e = Endpoint('app.4pda.to', 993, TransportKind.rawTcp);
    expect(
      Endpoint.tryFromJson(jsonDecode(jsonEncode(e.toJson()))) == e,
      'roundtrip',
    );
    expect(
      Endpoint.tryFromJson({'host': 'x', 'port': '1', 'kind': 'rawTcp'}) ==
          null,
      'мусор',
    );
    expect(
      Endpoint.tryFromJson({'host': 'x', 'port': 1, 'kind': 'nope'}) == null,
      'мусор 2',
    );
  });

  // ---------- layout customization
  test('layout: JSON туда-обратно и мягкий разбор мусора', () async {
    var l = const AppLayout().copyWith(
      dock: DockPosition.end,
      scale: 1.25,
      theme: ThemeChoice.dark,
    );
    l = l
        .moveItem(0, 3)
        .updateItem(
          'qms',
          (i) => i.copyWith(colorArgb: 0xFFFF8800, label: 'Лс'),
        );
    final back = AppLayout.fromJson(jsonDecode(jsonEncode(l.toJson())));
    expectEq(back.toJson().toString(), l.toJson().toString(), 'roundtrip');
    expect(back.items[3].id == 'home', 'порядок сохранён');
    final junk = AppLayout.fromJson({
      'dock': 'diagonal',
      'scale': 99,
      'seed': -1,
      'theme': 5,
      'items': [
        {'id': 'nope'},
        {'id': 'forum', 'visible': false},
        {'id': 'forum'},
        7,
        null,
      ],
    });
    expect(
      junk.dock == DockPosition.bottom && junk.scale == 1.6,
      'дефолты и clamp',
    );
    expect(
      junk.items.length == knownDockItems.length,
      'недостающие дозаполнены',
    );
    expect(
      junk.items.first.id == 'forum' && !junk.items.first.visible,
      'порядок и флаг из JSON',
    );
    expect(AppLayout.fromJson('мусор').items.length == 5, 'не-карта -> дефолт');
  });
  test('layout: контраст и валидация', () async {
    expect(
      (contrastRatio(0xFF000000, 0xFFFFFFFF) - 21).abs() < 0.01,
      'чёрный/белый = 21',
    );
    const white = 0xFFFFFFFF;
    final l = const AppLayout().updateItem(
      'home',
      (i) => i.copyWith(colorArgb: 0xFFEEEEEE),
    );
    expect(
      l.validate(surfaceArgb: white).any((x) => x.code == 'low-contrast:home'),
      'светлый на белом',
    );
    expect(
      l.validate(surfaceArgb: 0xFF101010).isEmpty,
      'тот же цвет на тёмном ок',
    );
    final none = AppLayout(
      items: [
        for (final i in AppLayout.defaultItems) i.copyWith(visible: false),
      ],
    );
    expect(
      none.validate(surfaceArgb: white).first.code == 'no-visible-items',
      'нет видимых кнопок',
    );
  });
  test(
    'layout: куда ставить док на разных экранах (телефон, ландшафт, Pi, узкий)',
    () async {
      const bottom = AppLayout(), end = AppLayout(dock: DockPosition.end);
      expect(
        resolveDockPlacement(bottom, width: 390, height: 844).edge ==
            DockPosition.bottom,
        'телефон',
      );
      final land = resolveDockPlacement(bottom, width: 844, height: 390);
      expect(
        land.edge == DockPosition.start && land.reason == 'low-height',
        'ландшафт -> боковая',
      );
      expect(
        resolveDockPlacement(bottom, width: 800, height: 480).edge ==
            DockPosition.bottom,
        'Pi 800x480 высота ok',
      );
      expect(
        resolveDockPlacement(
              const AppLayout(dock: DockPosition.top),
              width: 1024,
              height: 360,
            ).edge ==
            DockPosition.start,
        'низкое окно',
      );
      expect(
        resolveDockPlacement(end, width: 300, height: 600).edge ==
            DockPosition.bottom,
        'узкое окно',
      );
      expect(
        resolveDockPlacement(end, width: 1280, height: 800).edge ==
            DockPosition.end,
        'планшет, выбор соблюдён',
      );
      expect(
        !resolveDockPlacement(bottom, width: 390, height: 844).showLabels,
        'без подписей на узком',
      );
      expect(
        resolveDockPlacement(bottom, width: 900, height: 600).showLabels,
        'подписи на широком',
      );
    },
  );

  // ---------- BBCode
  test('bbcode: вложенность, аргументы, регистр', () async {
    final t = parseBbcode('a [B]b [i]c[/i][/B] [COLOR=red]d[/color]');
    expectEq(t.length, 4, 'узлов верхнего уровня');
    final b = t[1] as BbTag;
    expectEq(b.name, 'b');
    expectEq((b.children[1] as BbTag).name, 'i');
    final c = t[3] as BbTag;
    expectEq([c.name, c.arg], ['color', 'red']);
    expect(parseBbColor('#f00') == 0xFFFF0000, '#rgb');
    expect(parseBbColor('deeppink') == 0xFFFF1493, 'имя цвета');
    expect(parseBbColor('nonsense') == null, 'мусор');
  });
  test('bbcode: url с кавычками, без аргумента, незакрытые теги', () async {
    final a = parseBbcode('[url="https://x.y/z"]ссылка[/url]');
    expectEq((a[0] as BbTag).arg, 'https://x.y/z');
    final b = parseBbcode('[url]https://x.y[/url]');
    expectEq((b[0] as BbTag).plainText, 'https://x.y');
    final c = parseBbcode('[b]жирный [i]курсив');
    final bb = c[0] as BbTag;
    expectEq(bb.name, 'b');
    expectEq((bb.children[1] as BbTag).name, 'i', 'незакрытые закрылись');
    final d = parseBbcode('лишний [/b] закрывающий');
    expectEq(d.length, 1);
    expectEq((d[0] as BbText).text, 'лишний [/b] закрывающий');
  });
  test('bbcode: неизвестные теги и скобки остаются текстом', () async {
    final t = parseBbcode('a[1] [foo]x[/foo] [ b ] [');
    expect(t.every((n) => n is BbText), 'всё текст');
    expectEq((t[0] as BbText).text, 'a[1] [foo]x[/foo] [ b ] [');
  });
  test('bbcode: code не разбирается, список с [*], hr', () async {
    final c = parseBbcode('[code][b]не тег[/b][/code]');
    final ct = c[0] as BbTag;
    expectEq(ct.name, 'code');
    expectEq(ct.plainText, '[b]не тег[/b]');
    final l = parseBbcode('[list=1][*]раз[*][b]два[/b][*]три[/list]');
    final lt = l[0] as BbTag;
    expectEq(lt.arg, '1');
    final items = lt.children.whereType<BbTag>().toList();
    expectEq(items.length, 3, 'три пункта');
    expectEq(items[1].plainText, 'два');
    final h = parseBbcode('a[hr]b');
    expectEq(h.length, 3);
    expectEq((h[1] as BbTag).name, 'hr');
  });
  test('bbcode: цитата с заголовком 4PDA', () async {
    final t =
        parseBbcode(
              '[quote name="Вася" date="01.02.26, 10:00" post=123]текст[/quote]',
            )[0]
            as BbTag;
    final m = parseQuoteMeta(t);
    expectEq([m.author, m.date, m.postId], ['Вася', '01.02.26, 10:00', 123]);
    final t2 = parseBbcode('[quote=Петя]x[/quote]')[0] as BbTag;
    expectEq(parseQuoteMeta(t2).author, 'Петя');
  });
  test('bbcode: размеры', () async {
    expect(bbSizeScale('3') == 1.0, 'размер 3 = база');
    expect(bbSizeScale('7') > bbSizeScale('4'), 'монотонно');
    expect(bbSizeScale('99') == bbSizeScale('7'), 'зажим');
    expect(bbSizeScale('x') == 1.0, 'мусор');
  });
  test(
    'bbcode: реальные тексты из фикстур не ломают парсер и сохраняют текст',
    () async {
      final j =
          jsonDecode(File(fx('server_messages.json')).readAsStringSync())
              as List;
      var n = 0;
      void walk(Object? x) {
        if (x is List) {
          x.forEach(walk);
        } else if (x is String && x.contains('[') && x.contains(']')) {
          final tree = parseBbcode(x);
          final sb = StringBuffer();
          void flat(List<BbNode> l) {
            for (final z in l) {
              switch (z) {
                case BbText(:final text):
                  sb.write(text);
                case BbTag(:final children):
                  flat(children);
              }
            }
          }

          flat(tree);
          // Plain text cannot be longer than raw BBCode source.
          expect(sb.length <= x.length, 'текст не раздулся');
          n++;
        }
      }

      walk(j);
      expect(n > 0, 'в фикстурах есть BBCode');
    },
  );

  // ---------- models against captured fixtures
  Map<int, List<Object>> bodies() {
    final j =
        jsonDecode(File(fx('server_messages.json')).readAsStringSync()) as List;
    return {
      for (final m in j) (m as List)[0] as int: m.sublist(2).cast<Object>(),
    };
  }

  test('модели: sl (новости) из реального ответа', () async {
    final b = bodies()[2]!;
    final total = b[0] as int;
    final items = [
      for (final r in b[1] as List)
        NewsItem.fromList((r as List).cast<Object>()),
    ];
    expectEq(total, 162389);
    expect(items.isNotEmpty, 'есть новости');
    final n = items.first;
    expectEq(n.id, 462934);
    expect(n.title.startsWith('Xiaomi выпустила'), 'заголовок');
    expect(n.imageUrl.startsWith('https://'), 'картинка');
    expect(n.tags.length > n.visibleTags.length, 'служебные теги скрыты');
    expect(n.visibleTags.every((t) => !t.name.startsWith('!!')), 'без !!');
  });
  test('модели: fs (раздел) и fi (индекс), fn (объявление)', () async {
    final all = bodies();
    final p = ForumPageData.fromBody(all[5]!, offset: 0);
    expectEq(p.id, 373, 'forum_id; 5 и 200 это предки в крошках');
    expectEq(p.title, 'Багтрекер');
    expectEq(p.totalTopics, 870);
    expectEq(p.topics.length, 30);
    expect(p.hasMore, 'есть следующая страница');
    expectEq(p.announcements.length, 1);
    expectEq(p.crumbs.map((c) => c.id).toList(), [5, 200]);
    final first = p.topics.first;
    expectEq(first.id, 1106654);
    expect(first.lastTime > 0, 'время последнего поста');

    final p0 = ForumPageData.fromBody(all[1]!);
    expectEq(p0.subforums.length, 3);
    expectEq(p0.topics[2].description, 'Обсуждение и мнения по функционалу');
    expect(p0.description.startsWith('[b]'), 'описание = BBCode');
    expect(!p0.hasMore, 'всё влезло (5 из 5)');

    final idx =
        (all[3]![0] as List)
            .map((r) => (r as List).cast<Object>())
            .map(
              (r) => ForumIndexEntry(
                r[0] as int,
                r[1] as String,
                r[2] as int,
                r.length > 3 && r[3] is String ? r[3] as String : '',
              ),
            )
            .toList();
    expect(idx.any((e) => e.isHeader), 'есть заголовки групп (флаг 16)');
    expectEq(
      searchForumIndex(idx, 'android игры').first.name,
      'Android - Игры',
    );
    expect(searchForumIndex(idx, 'zzzнет').isEmpty, 'нет совпадений');
    expect(
      searchForumIndex(idx, 'android').every((e) => !e.isHeader),
      'заголовки не в выдаче',
    );
  });

  test('поиск: нормализация и все слова запроса', () async {
    expectEq(normalizeText('  Ёлка   ПАЛКА '), 'елка палка');
    expect(
      matchesQuery('Redmi Note 5 Pro: прошивка', 'pro REDMI'),
      'порядок не важен',
    );
    expect(!matchesQuery('Redmi Note', 'redmi pro'), 'нужны все слова');
    expect(
      !matchesQuery('что угодно', '   '),
      'пустой запрос ничего не находит',
    );
    expect(matchesQuery('Ёжик', 'ежик'), 'ё = е');
  });

  test(
    'API: forumPage, newsList, newsArticle, announcement, profileSummary',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(port)],
      );
      final c = s.client;
      final f = await c.forumPage(10, offset: 50, limit: 30);
      expectEq(f.topics.length, 30);
      expectEq(f.offset, 50);
      expect(f.hasMore, '50+30 < 120');
      expectEq(f.subforums.single.id, 11);
      final last = await c.forumPage(10, offset: 110, limit: 30);
      expectEq(last.topics.length, 10);
      expect(!last.hasMore, 'последняя страница');

      final n = await c.newsList(offset: 90, limit: 30);
      expectEq(n.total, 95);
      expectEq(n.items.length, 5);
      final a = await c.newsArticle(4321);
      expectEq(a.id, 4321);
      expectEq(a.title, 'Заголовок');
      expect(a.text.contains('[attachment]'), 'BBCode с вложением');
      expectEq(a.images.single.width, 800);
      expectEq((await c.announcement(1)).title, 'Правила');
      final me = await c.profileSummary();
      expectEq([me.memberId, me.nick], [7, 'tester']);
      expectEq(me.forumPosts, 233);
      expect(!me.unknownNumbers.containsKey(3), '#3 опознано');
      expectEq(me.unknownNumbers[5], 20);
      final raw = await c.raw('nope');
      expect(raw.status == 4, 'неизвестная команда -> status 4 через raw');
      await c.close();
      await srv.stop();
    },
  );

  test(
    'поиск по сети: темы раздела постранично, подразделы, новости',
    () async {
      final srv = MockServer();
      final port = await srv.start();
      final s = await connectSession(
        memberId: 7,
        sessionHash: 'good',
        candidates: [ep(port)],
      );
      final c = s.client;
      // k % 40 == 7: hits 7, 47, 87 in forum 10 (120 topics, page size 50).
      final hits =
          await scanForumTopics(c, 10, 'redmi pro', pageSize: 50).toList();
      expectEq(hits.map((h) => h.topic.title.split('#').last).toList(), [
        '7',
        '47',
        '87',
      ]);
      final progress = <int>[];
      final deepHits =
          await scanForumTopics(
            c,
            10,
            'redmi',
            pageSize: 50,
            deep: true,
            onProgress: (p) => progress.add(p.scanned),
          ).toList();
      expectEq(deepHits.length, 3, 'в подразделе (3 темы) совпадений нет');
      expectEq(progress.last, 123, '120 + 3 просмотрено');
      final first = await scanForumTopics(c, 10, 'redmi').first;
      expectEq(first.forumId, 10);
      final news = await scanNews(c, 'hyperos', pageSize: 40).toList();
      expectEq(news.length, 4, 'k = 3, 33, 63, 93');
      await c.close();
      await srv.stop();
    },
  );

  // ---------- protocol exploration
  test(
    'explore: разбор аргументов, шаблон, отказ на недопустимых типах',
    () async {
      expectEq(parseConsoleArgs('[1, "а", [2, 3]]'), [
        1,
        'а',
        [2, 3],
      ]);
      expectEq(parseConsoleArgs('  '), <Object>[]);
      expectEq(
        expandArgsTemplate('[{id}, {offset}, {limit}]', id: 9, offset: 20),
        [9, 20, 20],
      );
      for (final bad in [
        '{"a":1}',
        '[1.5]',
        '[true]',
        '[null]',
        '[3000000000]',
        'abc',
      ]) {
        var threw = false;
        try {
          parseConsoleArgs(bad);
        } on FormatException {
          threw = true;
        }
        expect(threw, 'должно отвергнуть: $bad');
      }
    },
  );
  test(
    'explore: эвристика постов находит строки на реальных фикстурах',
    () async {
      // Topic rows from `fs` look like [id, ..., ts, ..., nick]; verify
      // the heuristic picks the longest list of post-like rows.
      final posts = guessPosts(bodies()[5]!);
      expectEq(posts.length, 30);
      expectEq(posts.first.id, 1106654);
      expect(posts.first.time > 0, 'метка времени найдена');
      expect(posts.first.text.isNotEmpty, 'самая длинная строка = текст');
      expect(guessPosts(const [1, 'x']).isEmpty, 'на мусоре пусто');
      expect(
        prettyU([
          1,
          'x' * 500,
          [1, 2],
        ]).contains('…'),
        'длинные строки режутся',
      );
    },
  );

  test('ссылки: тема, раздел, новость, профиль, чужие сайты', () async {
    InternalLink k(String u) => classifyLink(u);
    expectEq(
      [
        k('https://4pda.to/forum/index.php?showtopic=123').kind,
        k('https://4pda.to/forum/index.php?showtopic=123').id,
      ],
      [LinkKind.topic, 123],
    );
    expectEq(k('https://4pda.to/forum/index.php?s=&showtopic=55&st=40').id, 55);
    expectEq(
      k('https://4pda.ru/forum/index.php?showforum=281').kind,
      LinkKind.forum,
    );
    expectEq(
      k('https://4pda.to/forum/index.php?showuser=77').kind,
      LinkKind.user,
    );
    final n = k('https://4pda.to/2026/11/07/462934/xiaomi-lock/');
    expectEq([n.kind, n.id], [LinkKind.news, 462934]);
    expectEq(k('https://example.com/?showtopic=1').kind, LinkKind.external);
    expectEq(
      k('https://4pda.to.evil.com/forum/index.php?showtopic=1').kind,
      LinkKind.external,
      'поддомены-обманки',
    );
    expectEq(
      k('https://4pda.to/forum/index.php?showtopic=abc').kind,
      LinkKind.sitePage,
    );
    expectEq(k('не ссылка').kind, LinkKind.external);
    expectEq(userProfileUrl(9), 'https://4pda.to/forum/index.php?showuser=9');
  });
  test('explore: изменяющие команды распознаются', () async {
    for (final c in ['qp', 'mr', 'ta', 'fm', 'ml']) {
      expect(isMutatingCommand(c), '$c должна блокироваться');
    }
    for (final c in ['fi', 'fs', 'sl', 'sa', 'ms', 'ql', 'qt', 'fj', 'mb']) {
      expect(!isMutatingCommand(c), '$c читающая');
    }
  });

  test('подбор аргументов fj: останавливается на первом статусе 0', () async {
    final srv = MockServer();
    final port = await srv.start();
    final s = await connectSession(
      memberId: 7,
      sessionHash: 'good',
      candidates: [ep(port)],
    );
    final r = await probeTemplates(
      s.client,
      'fj',
      fjCandidateTemplates,
      id: 9,
      pause: Duration.zero,
    );
    expectEq(r.last.status, 0);
    expectEq(
      r.last.template,
      '[{id}, 0]',
      'первый шаблон с двумя аргументами и статусом 0',
    );
    expect(r.length < fjCandidateTemplates.length, 'дальше не лезли');
    expect(r.first.status == 3, 'сначала был статус 3');
    var threw = false;
    try {
      await probeTemplates(s.client, 'qp', ['[1]'], id: 1);
    } on ArgumentError {
      threw = true;
    }
    expect(threw, 'изменяющие команды не подбираются');
    await s.client.close();
    await srv.stop();
  });

  test('ссылки сайта: репутация, избранное, поиск по нику', () async {
    expectEq(
      reputationHistoryUrl(5),
      'https://4pda.to/forum/index.php?act=rep&view=history&mid=5',
    );
    expectEq(
      userTopicsSearchUrl(
        'glava_k-1',
      )!.endsWith('&result=topics&username=glava_k-1'),
      true,
    );
    expectEq(
      userPostsSearchUrl('abc'),
      'https://4pda.to/forum/index.php?act=search&source=pst&noform=1&username=abc',
    );
    expect(
      userPostsSearchUrl('Вася')!.endsWith('&username=%C2%E0%F1%FF'),
      'кириллица кодируется в windows-1251',
    );
    expect(
      userPostsSearchUrl('a&b=1') == null,
      'мусор в нике не подставляется',
    );
    expectEq(
      classifyLink('https://4pda.to/forum/index.php?act=qms&mid=42').kind,
      LinkKind.qmsContact,
    );
    expectEq(classifyLink(favoritesUrl).kind, LinkKind.favorites);
    expectEq(classifyLink(mentionsUrl).kind, LinkKind.mentions);
    expectEq(classifyLink(reputationHistoryUrl(5)).kind, LinkKind.reputation);
    expectEq(
      classifyLink('https://4pda.to/devdb/xiaomi_redmi_note_5_pro').kind,
      LinkKind.devdb,
    );
    expectEq(
      classifyLink('https://4pda.to/forum/dl/post/12345/photo.jpg').kind,
      LinkKind.attachment,
    );
  });

  test('web: windows-1251 и разбор страницы профиля', () async {
    // Windows-1251 encoded Cyrillic sample.
    final bytes = [
      0xCF,
      0xF0,
      0xE8,
      0xE2,
      0xE5,
      0xF2,
      0x2C,
      0x20,
      0xA8,
      0xE6,
      0x21,
      0x98,
    ];
    expectEq(decodeCp1251(bytes).substring(0, 11), 'Привет, Ёж!');
    final html = File(fx('profile_excerpt.html')).readAsStringSync();
    final p = WebProfile.parse(html)!;
    expectEq([p.nick, p.title, p.group], ['tester', 'Местный', 'Постоянный']);
    expectEq(
      [p.registered, p.lastVisit, p.warnings],
      ['25.12.24', 'Сегодня, 08:35', '0%'],
    );
    expectEq([p.gender, p.city], ['Мужчина', 'Киев']);
    expectEq([p.reputation, p.topics, p.forumPosts], [34, 1, 235]);
    expectEq([p.karma, p.sitePosts, p.siteComments], [0, 0, 0]);
    expectEq(p.devices.length, 3);
    expectEq(p.devices[0].name, 'Xiaomi 15 Ultra 16/512/1024');
    expectEq(p.devices[1].note, 'Новый, 4/64 на пломбах заводских');
    expectEq(p.devices[2].note, '');
    expectEq(p.contacts.map((c) => c.label).toList(), ['QMS', 'Telegram']);
    expect(
      p.about.contains('О себе') && p.about.contains('мой список'),
      'о себе',
    );
    expectEq(p.awards.single.title, 'Релизер - 1');
    expectEq([p.awards.single.count, p.awards.single.date], [5, '27.08.26']);
    expectEq(
      p.awards.single.url,
      'https://4pda.to/forum/index.php?showtopic=957117',
    );
    expect(
      WebProfile.parse('<html>не профиль</html>') == null,
      'чужая страница',
    );
    expect(
      pageLooksLoggedIn('<a href="x?act=auth&amp;action=logout&amp;k=1">'),
      'признак входа',
    );
    expect(!pageLooksLoggedIn('<a>Вход</a>'), 'без входа');
    var threw = false;
    try {
      await fetchWebPage(const WebSession(1, 'x'), 'https://evil.example/');
    } on ArgumentError {
      threw = true;
    }
    expect(threw, 'куки не уходят на чужие хосты');
  });

  test('web: кодировка по Content-Type', () async {
    final cp = [0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2];
    expectEq(decodeWebBody(cp, 'text/html; charset=windows-1251'), 'Привет');
    expectEq(decodeWebBody(cp, null), 'Привет');
    expectEq(
      decodeWebBody(utf8.encode('Привет'), 'text/html; charset=UTF-8'),
      'Привет',
    );
  });

  // ---------- web topics
  String dumpBb(List<BbNode> l) {
    final sb = StringBuffer();
    for (final n in l) {
      switch (n) {
        case BbText(:final text):
          sb.write(text);
        case BbTag(:final name, :final arg, :final children):
          sb.write('[$name${arg == null ? '' : '=$arg'}]');
          sb.write(dumpBb(children));
          sb.write('[/$name]');
      }
    }
    return sb.toString();
  }

  test('HTML: терпимый разбор, сущности, текст', () async {
    final n = parseHtmlFragment(
      '<b>a<i>b</b>c</i> &amp; &#1087;&laquo;<br/>x<script>bad()</script>',
    );
    expectEq(htmlPlainText(n), 'abc & п«\nx');
    expectEq(htmlUnescape('&#x41;&nbsp;&bogus;'), 'A &bogus;');
    expectEq(resolveSiteUrl('//4pda.to/a'), 'https://4pda.to/a');
    expectEq(resolveSiteUrl('/forum/x'), 'https://4pda.to/forum/x');
    expectEq(resolveSiteUrl('javascript:void(0)'), null);
    expectEq(resolveSiteUrl('#top'), null);
  });

  test('HTML -> BbNode: форматирование, цвета, размеры, списки, цитата, код', () async {
    String conv(String h) => dumpBb(htmlToBb(parseHtmlFragment(h)));
    expectEq(conv('<b>да</b> <u>нет</u>'), '[b]да[/b] [u]нет[/u]');
    expectEq(
      conv('<span style="color:RoyalBlue"><b>x</b></span>'),
      '[color=RoyalBlue][b]x[/b][/color]',
    );
    expectEq(
      conv('<span style="font-size:14pt;line-height:100%">t</span>'),
      '[size=4]t[/size]',
    );
    expectEq(
      conv('<span style="font-size:9px;color:gray;">t</span>'),
      '[color=gray][size=1]t[/size][/color]',
    );
    expectEq(
      conv('<ul><li>a</li><li>b</li></ul>'),
      '[list][*]a[/*][*]b[/*][/list]',
    );
    expectEq(conv('<ol><li>a</li></ol>'), '[list=1][*]a[/*][/list]');
    expectEq(conv('a<br />\n<br />b'), 'a\n\nb');
    expectEq(
      conv('<a title="Ссылка" href="//4pda.to/x">ссылка</a>'),
      '[url=https://4pda.to/x]ссылка[/url]',
    );
    expectEq(
      conv('<a href="/x"><img src="i.gif" alt="*" /></a>'),
      '',
      'пустая ссылка со значком выброшена',
    );
    expectEq(
      conv('<div align="center"><b>t</b></div>'),
      '[center][b]t[/b][/center]',
    );
    expectEq(
      conv(
        '<div class="post-block code box"><div class="block-title"></div><div class="block-body noemoticons">dd if=a<br />of=b</div></div>',
      ),
      '[code]dd if=a\nof=b[/code]',
    );
    expectEq(
      conv(
        '<div class="post-block quote"><div class="block-title">Вася &#064; 21.10.26, 20:57 <a href="/forum/index.php?act=findpost&amp;pid=145623804"><img src="x.gif" alt="*"/></a></div><div class="block-body">текст</div></div>',
      ),
      '[quote=name="Вася" date="21.10.26, 20:57" post=145623804]текст[/quote]',
    );
    expectEq(
      conv(
        '<div class="post-block spoil close"><div class="block-title" title="Открыть"></div><div class="block-body">внутри</div></div>',
      ),
      '[spoiler]внутри[/spoiler]',
    );
    expectEq(
      conv(
        '<div class="post-block spoil close"><div class="block-title">Скрины</div><div class="block-body">x</div></div>',
      ),
      '[spoiler=Скрины]x[/spoiler]',
    );
    expectEq(
      conv(
        '<a class="ipb-attach attach-file" href="https://4pda.to/forum/dl/post/1/a.img"><img src="g.gif" alt="Прикрепленный файл"/>a.img</a> ( 4 МБ )',
      ),
      '[url=https://4pda.to/forum/dl/post/1/a.img]a.img[/url] ( 4 МБ )',
    );
    expectEq(
      conv(
        '<table id="ipb-attach-table-1"><tr><td><a href="https://4pda.to/forum/dl/post/1/p.jpg"><img src="https://4pda.to/s/t.jpg" class="attach" width="250" alt="Прикрепленное изображение"/></a></td></tr></table>',
      ),
      '[img=https://4pda.to/forum/dl/post/1/p.jpg]https://4pda.to/s/t.jpg[/img]',
      'миниатюра вложения без табличной обёртки',
    );
    expectEq(
      conv(
        '<div class="post-block tbl mod"><div class="block-title">M</div><div class="block-body">стоп</div></div>',
      ),
      '[mod]стоп[/mod]',
    );
  });

  test('страница темы: шапка, 20 постов, пагинация, поля поста', () async {
    final p =
        WebTopicPage.parse(File(fx('topic_page1.html')).readAsStringSync())!;
    expectEq(p.topicId, 894598);
    expectEq(
      p.title,
      'Redmi Note 5 - Неофициальные прошивки | [Смартфон][Note-series]',
    );
    expectEq([p.offset, p.page, p.totalPages], [0, 1, 1826]);
    expect(p.hasNext, 'есть следующая страница');
    expect(p.pinned == null, 'на первой странице шапка обычный пост');
    final first = p.posts.first;
    expectEq([first.id, first.number, first.authorId], [71648296, 1, 2397201]);
    expectEq(
      [first.nick, first.group, first.reputation],
      ['bullik01', 'Постоянный', 2667],
    );
    expectEq(first.time, '23.03.18, 23:50');
    expect(
      dumpBb(first.body).startsWith('[size=4][b]Xiaomi Redmi Note 5'),
      'тело поста разобрано',
    );
    final all = p.posts.map((x) => dumpBb(x.body)).join('\n');
    for (final f in [
      '[spoiler',
      '[code]',
      '[mod]',
      '[list',
      '[img]https://4pda.to/s/',
      '[center]',
      '[color=',
    ]) {
      expect(all.contains(f), 'в постах есть $f');
    }
    expect(!all.contains('Прикрепленный файл'), 'значок вложения выброшен');
    expect(!all.contains('<'), 'в тексте не осталось тегов');
    expect(
      p.posts.every((x) => x.nick.isNotEmpty && x.id > 0 && x.number > 0),
      'у всех постов есть автор, id и номер',
    );
  });

  test(
    'страница темы: дальняя страница, шапка темы отдельно, цитаты, ссылки на посты',
    () async {
      final p =
          WebTopicPage.parse(
            File(fx('topic_page_mid.html')).readAsStringSync(),
          )!;
      expectEq([p.offset, p.page, p.totalPages], [36500, 1826, 1826]);
      expect(!p.hasNext, 'последняя страница');
      expectEq(p.pinned?.id, 71648296);
      expectEq(p.pinned?.number, 1);
      expectEq(p.posts.first.number, 36502);
      final all = p.posts.map((x) => dumpBb(x.body)).join('\n');
      expect(
        all.contains(
          '[quote=name="Dredd1976" date="21.10.26, 20:57" post=145623804]',
        ),
        'цитата с автором, датой и постом',
      );
      expect(
        !all.contains(
          '[url=https://4pda.to/forum/index.php?act=findpost&pid=145623804][/url]',
        ),
        'пустая ссылка выброшена',
      );
      expect(
        p.posts.any((x) => x.time.startsWith('Вчера') || x.time.contains('.')),
        'время поста',
      );
      expectEq(WebTopicPage.parse('<html>нет постов</html>') == null, true);
    },
  );

  test('адреса тем и ссылки на посты', () async {
    expectEq(
      topicUrl(topicId: 5),
      'https://4pda.to/forum/index.php?showtopic=5',
    );
    expectEq(
      topicUrl(topicId: 5, offset: 40),
      'https://4pda.to/forum/index.php?showtopic=5&st=40',
    );
    expectEq(
      topicUrl(topicId: 5, postId: 9),
      'https://4pda.to/forum/index.php?showtopic=5&view=findpost&p=9',
    );
    expectEq(
      topicUrl(postId: 9),
      'https://4pda.to/forum/index.php?act=findpost&pid=9',
    );
    final a = classifyLink(
      'https://4pda.to/forum/index.php?showtopic=894598&view=findpost&p=145769360',
    );
    expectEq([a.kind, a.id, a.topicId], [LinkKind.post, 145769360, 894598]);
    final b = classifyLink(
      'https://4pda.to/forum/index.php?act=findpost&pid=145623804',
    );
    expectEq([b.kind, b.id, b.topicId], [LinkKind.post, 145623804, 0]);
    expectEq(
      classifyLink('https://4pda.to/forum/index.php?showtopic=7&st=20').kind,
      LinkKind.topic,
    );
  });

  test('адрес картинки: короткое имя файла из протокола', () async {
    const n = '3fSV63z0qz1XRKQagHBw6IXn3sz2u99wkJH.jpg';
    expectEq(siteImageUrl(n), 'https://4pda.to/s/$n');
    expectEq(siteImageUrl('//4pda.to/s/$n'), 'https://4pda.to/s/$n');
    expectEq(siteImageUrl('https://x.org/a.png'), 'https://x.org/a.png');
    expectEq(
      siteImageUrl('screen.jpg'),
      'screen.jpg',
      'короткие имена без токена не трогаем',
    );
    expect(
      isShortImageName(n) && !isShortImageName('01/2397201-22612756.png'),
      'признак токена',
    );
    expect(!isShortImageName('System+Launcher.apk'), 'не картинка');
  });

  test('QMS: вложение-картинка находится среди полей', () async {
    const tok = '3fSV6MokHNHWlz1YfKxz2IN8OEE5fvLOx0Ht35rYII0QD.jpg';
    expectEq(
      QmsAttachment.fromList([1, 0, 'screen.jpg', 1234, tok, 0, 0]).imageName,
      tok,
    );
    expectEq(
      QmsAttachment.fromList([1, 0, 'screen.jpg', 1234]).imageName,
      null,
    );
    expectEq(QmsAttachment.fromList([1, 0, tok, 1234]).imageName, tok);
  });

  test('поиск: «redmi note 5» не находит чужие Redmi', () async {
    const q = 'redmi note 5';
    final yes = [
      'Redmi Note 5 Pro',
      'Redmi Note 5',
      'Xiaomi Redmi Note 5 / 5 Pro [Whyred] - Прошивки',
      'Обсуждение Redmi Note 5 (Global)',
    ];
    final no = [
      'Redmi 5 Plus',
      'Redmi Note 8 Pro 5G',
      'Redmi Note 5A Prime',
      'Redmi Note 7',
      'Redmi Note 15 Pro',
      'Poco X3 Pro, Note 5',
      'Redmi Note 50',
    ];
    for (final y in yes) {
      expect(matchesQuery(y, q), 'должно найти: $y');
    }
    for (final n in no) {
      expect(!matchesQuery(n, q), 'не должно находить: $n');
    }
    expect(
      matchScore('Redmi Note 5 Pro', q) >
          matchScore('Обсуждение Redmi Note 5 (Global)', q),
      'фраза с начала выше',
    );
    expect(
      matchScore('Redmi Note 5', q) > matchScore('Note: Redmi, версия 5', q),
      'фраза подряд выше, чем слова врозь',
    );
    expect(
      matchesQuery('Прошивки для Redmi', 'прошивка redmi'),
      'русские окончания',
    );
    expect(!matchesQuery('Redmi 5', '5a redmi'), 'числа с буквами целиком');
    final idx = [
      const ForumIndexEntry(1, 'Redmi Note 5 Pro', 96, ''),
      const ForumIndexEntry(2, 'Redmi 5 Plus', 96, ''),
      const ForumIndexEntry(3, 'Обсуждение Redmi Note 5', 96, ''),
    ];
    expectEq(searchForumIndex(idx, q).map((e) => e.id).toList(), [
      1,
      3,
    ], 'разделы: лучшие выше, чужие убраны');
  });

  test(
    'комментарии к новостям: разбор sa[#13], флаги, дерево и очистка удалённых',
    () async {
      final article = NewsArticle.fromBody([
        464887,
        1798228800,
        0,
        <Object>[],
        64,
        1929816,
        'Автор',
        3,
        'https://4pda.to/img.jpg',
        'Заголовок',
        'Текст новости',
        <Object>[],
        <Object>[],
        [
          [
            100,
            1798229000,
            0,
            10,
            'Alice',
            0,
            'Первый &#128514;',
            5,
            'https://4pda.to/a.jpg',
          ],
          [101, 1798229100, 32, 11, 'Bob', 100, 'Ответ\r\nс переносом', 2, ''],
          [
            102,
            1798229200,
            2,
            12,
            'DelLeaf',
            100,
            'удалено без ответов',
            0,
            '',
          ],
          [103, 1798229300, 2, 13, 'DelParent', 0, 'удалено с ответом', 0, ''],
          [
            104,
            1798229400,
            4,
            14,
            'Charlie',
            103,
            'Ответ на удалённый',
            -1,
            '',
          ],
          [
            105,
            1798229500,
            0,
            15,
            'Orphan',
            99999,
            'Сирота идёт в корень',
            0,
            '',
          ],
        ],
        <Object>[],
      ]);
      expectEq(article.commentsCount, 3, 'счётчик комментариев #7');
      expectEq(article.comments.length, 6, 'все сырые комментарии');
      expect(
        article.comments[0].decodedText == 'Первый 😂',
        'HTML-сущность эмодзи',
      );
      expect(
        article.comments[1].isEdited && !article.comments[1].isDeleted,
        'флаг 32 = ред.',
      );
      expect(
        article.comments[1].decodedText == 'Ответ\nс переносом',
        'CRLF -> LF',
      );
      expect(article.comments[2].isDeleted, 'флаг 2 = удалён');

      final tree = article.commentTree;
      expectEq(
        [for (final n in tree) n.comment.id],
        [100, 103, 105],
        'корни дерева',
      );
      expectEq(
        [for (final n in tree[0].replies) n.comment.id],
        [101],
        'удалённый лист 102 отброшен',
      );
      expectEq(
        [for (final n in tree[1].replies) n.comment.id],
        [104],
        'удалённый родитель 103 сохранён ради живого ответа 104',
      );
      expectEq(tree[0].visibleSubtreeCount, 2, 'видимых в ветке 100');
      expectEq(
        tree[1].visibleSubtreeCount,
        1,
        'видимых в ветке 103 (без удалённого)',
      );
      expectEq(newsArticleUrl(464887), 'https://4pda.to/?p=464887');
    },
  );

  test(
    'QMS вложения: превью URL, короткий токен, dl/post fallback и файлы',
    () async {
      final fullUrl = QmsAttachment.fromList([
        10,
        1,
        'photo.jpg',
        12345,
        'https://4pda.to/s/abc123.jpg',
        800,
        600,
      ]);
      expect(fullUrl.isImage, 'картинка с полным URL');
      expectEq(fullUrl.previewUrl, 'https://4pda.to/s/abc123.jpg');
      expectEq(
        fullUrl.downloadUrl,
        'https://4pda.to/forum/dl/post/10/photo.jpg',
      );

      final noThumb = QmsAttachment.fromList([
        20,
        1,
        'IMG_2026.PNG',
        45000,
        '',
        1080,
        1920,
      ]);
      expect(noThumb.isImage, 'картинка без превью по расширению и размерам');
      expectEq(
        noThumb.imageUrl,
        'https://4pda.to/forum/dl/post/20/IMG_2026.PNG',
      );

      final archive = QmsAttachment.fromList([
        30,
        0,
        'firmware.zip',
        999999,
        '',
        0,
        0,
      ]);
      expect(!archive.isImage, 'архив не картинка');
      expectEq(archive.imageUrl, null);
      expectEq(
        archive.downloadUrl,
        'https://4pda.to/forum/dl/post/30/firmware.zip',
      );
    },
  );

  test('веб-парсеры: репутация, DevDB, избранное, упоминания, dlsess', () async {
    expectEq(
      extractDirectAttachUrl(
        '<a href="https://4pda.to/forum/index.php?act=attach&amp;id=77&amp;dlsess=abcdef123">Скачать</a>',
      ),
      'https://4pda.to/forum/index.php?act=attach&id=77&dlsess=abcdef123',
    );

    final rep =
        WebReputationPage.parse('''
      <title>История репутации - 4PDA</title>
      <table class="ipbtable"><tr id="rep-row-101">
        <td><a href="https://4pda.to/forum/index.php?showuser=55">Alice</a></td>
        <td><a href="https://4pda.to/forum/index.php?showtopic=99&amp;view=findpost&amp;p=500">Тема</a></td>
        <td>Спасибо!</td>
        <td><img src="https://4pda.to/s/as6yyv94W6OwShX3vkKDjype1cLohJOm7mf.gif" /></td>
        <td>01.01.26, 12:00</td>
      </tr><tr id="rep-row-102">
        <td><a href="https://4pda.to/forum/index.php?showuser=56">Bob</a></td>
        <td>В профиле</td>
        <td>Офтоп</td>
        <td><img src="https://4pda.to/s/as6yYDz23HsWsWPr0Lbsa0RAXDSO10s0nTqwgqI.gif" /></td>
        <td>02.01.26, 13:00</td>
      </tr></table>
    ''')!;
    expectEq(rep.entries.length, 2);
    expect(rep.entries[0].isPositive == true && rep.entries[0].authorId == 55);
    expect(
      rep.entries[1].isPositive == false &&
          rep.entries[1].whereTitle == 'В профиле',
    );

    final dev =
        WebDevDbDevice.parse('''
      <h1 class="product-name"><a class="brand">Xiaomi</a> Redmi Note 5 Pro</h1>
      <div class="rating r4"><div class="num">8</div><div class="text">Хорошо</div></div>
      IMG:"https://4pda.to/s/test.jpg"
      <div class="specifications-list"><h3 class="specifications-title">Общее</h3>
        <dl class="specifications-row"><dt>ОС:</dt><dd>Android 9</dd></dl>
      </div>
      <a href="https://4pda.to/forum/index.php?showtopic=888930">Обсуждение</a>
    ''')!;
    expectEq(dev.name, 'Xiaomi Redmi Note 5 Pro');
    expectEq(dev.rating, '8');
    expectEq(dev.sections.single.rows.single.value, 'Android 9');
    expectEq(dev.topics.single.title, 'Обсуждение');

    final favs = WebFavoritesPage.parse('''
      <a href="index.php?act=auth&amp;action=logout">Выход</a>
      <table>
        <tr data-item-fid="1">
          <td><a href="https://4pda.to/forum/index.php?showtopic=500&amp;view=getnewpost">new</a>
          <b><a href="https://4pda.to/forum/index.php?showtopic=500">Прошивка Xiaomi</a></b></td>
          <td><a href="https://4pda.to/forum/index.php?showuser=7">User1</a> Сегодня, 10:15</td>
        </tr>
      </table>
    ''');
    expect(favs.loggedIn && favs.items.length == 1);
    expect(favs.items.first.topicId == 500 && favs.items.first.unread);

    final mentions = WebMentionsPage.parse('''
      <a href="index.php?act=auth&amp;action=logout">Выход</a>
      <div class="mention unread">
        <a href="https://4pda.to/forum/index.php?showtopic=500&amp;view=findpost&amp;p=9001">Прошивка Xiaomi</a>
        <a href="https://4pda.to/forum/index.php?showuser=8">Helper</a> 27.12.26, 11:00
      </div>
    ''');
    expect(mentions.loggedIn && mentions.items.length == 1);
    expectEq(
      [mentions.items.first.topicId, mentions.items.first.postId],
      [500, 9001],
    );

    // Site announcements in globalmesscontent must not leak into user topics.
    final searchWithAnn = WebSearchPageData.parse('''
      <title>Поиск - 4PDA</title>
      <div id="go_1"><h4>Объявления</h4>
        <div class="globalmesscontent">
          <a href="https://4pda.to/forum/index.php?showtopic=1130816">С наступающим Новым Годом!</a>
        </div>
      </div>
      <div id="navstrip"><a href="index.php?act=idx">4PDA</a></div>
      <table class="ipbtable">
        <tr><td><a href="https://4pda.to/forum/index.php?showtopic=777">Моя тема про Android</a></td></tr>
      </table>
    ''');
    expectEq(searchWithAnn.hits.length, 1, 'только тема пользователя');
    expectEq(searchWithAnn.hits.single.title, 'Моя тема про Android');
    expectEq(
      searchWithAnn.announcements.length,
      1,
      'объявление вынесено отдельно',
    );
    expectEq(
      searchWithAnn.announcements.single.title,
      'С наступающим Новым Годом!',
    );

    // Self-closing [attachment="1:dummy"], HTML entities, youtube, rgb, and size px.
    final bb = parseBbcode(
      'До [attachment="1:dummy"] После &nbsp; &#8594; [youtube]dQw4w9WgXcQ[/youtube] [h2]Заголовок[/h2]',
    );
    expect(
      bb.any(
        (n) => n is BbText && n.text.contains('После') && n.text.contains('→'),
      ),
      'текст после [attachment="1:dummy"] не съеден и сущности декодированы',
    );
    expect(
      bb.any((n) => n is BbTag && n.name == 'youtube'),
      'тег youtube распознан',
    );
    expect(bb.any((n) => n is BbTag && n.name == 'h2'), 'тег h2 распознан');
    expectEq(parseBbColor('rgb(255, 0, 128)'), 0xFFFF0080);
    expect(bbSizeScale('14px') == 1.0 && bbSizeScale('150%') == 1.5);
  });

  test('веб: WebSiteException, редиректы, вложенные объявления и парсеры', () async {
    const err = WebSiteException('Тема не найдена', statusCode: 404);
    expectEq(err.toString(), 'Тема не найдена', 'без префикса Bad state:');

    // Error message extraction without JS noise and zfp_proceed redirect.
    const zfpHtml = '''
      <div id="html-err-doc-content">
        <div class="content">
          Пост #42430541 не найден.
          <a id="zfp_proceed" href="https://4pda.to/forum/index.php?showtopic=681031&amp;view=findpost&amp;p=63768565">Перейти</a>
          <script>function zfp_tick(){}</script>
        </div>
      </div>
    ''';
    final msg = extractSiteErrorMessage(zfpHtml)!;
    expect(msg.contains('Пост #42430541 не найден'), 'извлекли текст ошибки');
    expect(!msg.contains('zfp_tick'), 'JS вырезан из текста ошибки');
    expectEq(
      extractRedirectUrl(zfpHtml),
      'https://4pda.to/forum/index.php?showtopic=681031&view=findpost&p=63768565',
      'извлекли редирект zfp_proceed',
    );
    expectEq(
      extractRedirectUrl(
        '<meta http-equiv="refresh" content="0; url=/forum/index.php?showtopic=10">',
      ),
      'https://4pda.to/forum/index.php?showtopic=10',
      'извлекли meta refresh',
    );
    expect(
      isCloudflareChallenge(
        '<title>4PDA .:. Всё в порядке, но...</title>Кто здесь?',
      ),
      'распознан Cloudflare',
    );

    // Nested <div> inside globalmesscontent must not leak into search results.
    const nestedAnnHtml = '''
      <div id="go_1">
        <h4>Объявления</h4>
        <div class="globalmesscontent">
          <div align="center"><b><a href="https://4pda.to/forum/index.php?showtopic=1130816">С наступающим!</a></b></div>
          <div><a href="https://4pda.to/forum/index.php?showtopic=999999">Второе объявление</a></div>
        </div>
      </div>
      <table><tr><td><a href="https://4pda.to/forum/index.php?showtopic=12345">Тема пользователя</a></td></tr></table>
    ''';
    final sr = WebSearchPageData.parse(nestedAnnHtml);
    expectEq(sr.announcements.length, 2, 'оба объявления извлечены');
    expectEq(sr.hits.length, 1, 'в темах только тема пользователя');
    expectEq(sr.hits.single.title, 'Тема пользователя');

    // Parsing /pages/comments/<id>/ and /pages/posts/<id>.
    const commentsHtml = '''
      <title>User - Комментарии - 4PDA</title>
      <ul class="comment-list level-0">
        <li><div id="comment-55">
          <div class="heading">
            <a class="nickname" href="https://4pda.to/2026/12/25/464932/#comment55"><span class="post-title">Новость о смартфоне</span></a>
            <span class="h-meta">25.12.26 | 15:43<span class="more-meta"></span></span>
          </div>
          <div class="content">Отличный обзор!</div>
        </div></li>
      </ul>
    ''';
    final sc = WebSearchPageData.parse(commentsHtml);
    expectEq(sc.hits.length, 1);
    expectEq(sc.hits.single.title, 'Новость о смартфоне');
    expectEq(sc.hits.single.snippet, 'Отличный обзор!');

    const postsHtml = '''
      <title>User - Посты - 4PDA</title>
      <article class="post" itemscope itemtype="http://schema.org/Article">
        <a href="https://4pda.to/2026/12/26/464949/test/" title="Новый смартфон">img</a>
      </article>
    ''';
    final sp = WebSearchPageData.parse(postsHtml);
    expectEq(sp.hits.length, 1);
    expectEq(sp.hits.single.title, 'Новый смартфон');

    // DevDB parser must reject error and catalog pages.
    expect(
      WebDevDbDevice.parse(
            '<h1>Кто здесь?</h1>Enable JavaScript and cookies to continue',
          ) ==
          null,
      'Cloudflare не парсится как DevDB',
    );
    expect(
      WebDevDbDevice.parse('<h1>Производители</h1>') == null,
      'каталог без спецификаций не парсится как карточка устройства',
    );

    // Links: DevDB catalog vs device page, /pages/posts and /pages/comments.
    expectEq(
      classifyLink('https://4pda.to/devdb/phones').kind,
      LinkKind.sitePage,
    );
    expectEq(
      classifyLink('https://4pda.to/devdb/xiaomi_14').kind,
      LinkKind.devdb,
    );
    expectEq(
      classifyLink('https://4pda.to/pages/posts/3597215').kind,
      LinkKind.search,
    );
    expectEq(
      classifyLink('https://4pda.to/pages/comments/3597215/').kind,
      LinkKind.search,
    );

    // Profile skips empty device placeholders.
    final prof =
        WebProfile.parse('''
      <div class="user-box"><h1>Tester</h1></div>
      <ul id="user-profile-0-device-list">
        <li><a href="https://4pda.to/devdb/"></a></li>
        <li><a href="https://4pda.to/devdb/xiaomi_14">Xiaomi 14</a></li>
      </ul>
    ''')!;
    expectEq(prof.devices.length, 1);
    expectEq(prof.devices.single.name, 'Xiaomi 14');

    // HTML entities in forum and announcement titles.
    final fp = ForumPageData.fromBody([
      <Object>[],
      212,
      'Android &amp; Программы',
      0,
      '',
      [
        [250, 'Правила раздела &quot;Android&quot;'],
      ],
      <Object>[],
      1,
      [
        [
          100,
          'Тема &quot;Тест&quot;',
          'Описание &amp; FAQ',
          0,
          5,
          1700000000,
          1,
          'User',
        ],
      ],
    ]);
    expectEq(fp.title, 'Android & Программы');
    expectEq(fp.announcements.single.title, 'Правила раздела "Android"');
    expectEq(fp.topics.single.title, 'Тема "Тест"');
    expectEq(fp.topics.single.description, 'Описание & FAQ');

    // Classic IPB topic skin (`<table data-post>` + `postcolor`) and `data-av`.
    final classicTopic =
        WebTopicPage.parse('''
      <title>Классическая тема - 4PDA</title>
      <table class="ipbtable" data-post="55501">
        <tr>
          <td><span class="normalname"><a href="https://4pda.to/forum/index.php?showuser=42" data-av="01/42-999.png">ClassicUser</a></span></td>
          <td><span class="postdetails">27.12.26, 12:00 <a href="index.php?showtopic=900&amp;view=findpost&amp;p=55501">#1</a></span></td>
        </tr>
        <tr><td><div class="postcolor" id="post-55501">Привет <b>мир</b>!</div></td></tr>
      </table>
    ''', sourceUrl: 'https://4pda.to/forum/index.php?showtopic=900')!;
    expectEq(classicTopic.topicId, 900);
    expectEq(classicTopic.posts.length, 1);
    expectEq(classicTopic.posts.single.nick, 'ClassicUser');
    expectEq(
      classicTopic.posts.single.avatarUrl,
      'https://4pda.to/static/forum/uploads/01/42-999.png',
    );

    // Image URL normalization (4pda.ru -> 4pda.to, http -> https, data-av).
    expectEq(
      siteImageUrl('http://4pda.ru/static/forum/uploads/01/1-2.jpg'),
      'https://4pda.to/static/forum/uploads/01/1-2.jpg',
    );
    expectEq(
      siteImageUrl('01/2397201-22612756.png'),
      'https://4pda.to/static/forum/uploads/01/2397201-22612756.png',
    );

    // User posts in search (nested <div> must not truncate post body).
    final userPosts = WebSearchPageData.parse('''
      <title>Поиск - 4PDA</title>
      <div class="borderwrap">
        <div class="maintitle"><a href="https://4pda.to/forum/index.php?showtopic=888">Прошивка смартфона</a></div>
        <a href="https://4pda.to/forum/index.php?showuser=7">Tester</a> 27.12.26, 14:20
        <a href="https://4pda.to/forum/index.php?act=findpost&amp;pid=77701">#77701</a>
        <div class="postcolor">
          <div class="post-block quote"><div class="block-title">Цитата</div><div class="block-body">Старый текст</div></div>
          Мой ответ после цитаты!
        </div>
      </div>
      <a rel="next" href="/forum/index.php?act=search&amp;st=20">Вперёд</a>
    ''');
    expectEq(userPosts.hits.length, 1);
    expectEq(userPosts.hits.single.title, 'Прошивка смартфона');
    expect(
      userPosts.hits.single.snippet.contains('Мой ответ после цитаты!'),
      'вложенный div цитаты не оборвал пост',
    );
    expect(userPosts.hits.single.body.isNotEmpty, 'есть BBCode-дерево поста');
    expectEq(
      userPosts.nextUrl,
      'https://4pda.to/forum/index.php?act=search&st=20',
    );

    // 4PDA attachment download links (cs* CDN, /dl/post/, /stat/go?u=).
    expectEq(
      classifyLink('https://cs5-3.4pda.to/36193219/app_v1.apk').kind,
      LinkKind.attachment,
    );
    expectEq(
      classifyLink('https://4pda.to/dl/post/36193219/archive.zip').kind,
      LinkKind.attachment,
    );
    expectEq(
      classifyLink(
        'https://4pda.to/stat/go?u=https%3A%2F%2F4pda.to%2Fforum%2Fdl%2Fpost%2F12345%2Fmod.zip',
      ).kind,
      LinkKind.attachment,
    );
    expectEq(
      extractDirectAttachUrl(
        '<a href="http://cs5-1.4pda.to/999/test.apk">Скачать</a>',
      ),
      'https://cs5-1.4pda.to/999/test.apk',
    );

    // Keep real topic title (not "logged in as"), parse `<b>1830</b>` page
    // number, and drop the default placeholder avatar.
    final loggedTopic =
        WebTopicPage.parse('''
      <title>PixelOS для Redmi Note 8 - 4PDA</title>
      <div class="maintitle"><b>Вошли как: glavakartela</b></div>
      <span class="pagelink">1830 страниц</span>
      <span class="pagecurrent"><b>1830</b></span>
      <input type="hidden" name="f" value="268" />
      <input type="hidden" name="auth_key" value="0123456789abcdef0123456789abcdef" />
      <table class="ipbtable" data-post="99901">
        <tr>
          <td>
            <img src="https://4pda.to/s/as6yrkVipllhByvIyz0bfQ8ZBBvbAD9WY.jpg" />
            <span class="normalname"><a href="https://4pda.to/forum/index.php?showuser=101">Xin2324</a></span>
          </td>
          <td><span class="postdetails">Сегодня, 10:44 <a href="index.php?showtopic=900&amp;view=findpost&amp;p=99901">#36593</a></span></td>
        </tr>
        <tr><td><div class="postcolor">Clean Flash</div></td></tr>
      </table>
    ''', sourceUrl: 'https://4pda.to/forum/index.php?showtopic=900&st=36580')!;
    expectEq(loggedTopic.title, 'PixelOS для Redmi Note 8');
    expectEq(loggedTopic.page, 1830);
    expectEq(loggedTopic.totalPages, 1830);
    expectEq(loggedTopic.forumId, 268);
    expect(loggedTopic.canReply, 'auth_key и forumId извлечены');
    expectEq(
      loggedTopic.posts.single.avatarUrl,
      '',
      'пешка-пустышка отброшена',
    );
    expectEq(encodeFormCp1251('Привет 4PDA!'), '%CF%F0%E8%E2%E5%F2+4PDA%21');

    // Official 4PDA smileys (`splitSmileys`): match :4PDA: and :-) without
    // false positives in URLs or timestamps like `12:30`.
    final sm = splitSmileys(
      'С Новым Годом :4PDA: и :-) в 12:30 https://a.b/c:d',
    );
    final smileyTags =
        sm.whereType<BbTag>().where((t) => t.name == 'smiley').toList();
    expectEq(smileyTags.length, 2, 'распознаны :4PDA: и :-)');
    expectEq(smileyTags[0].arg, ':4PDA:');
    expectEq(
      smileyTags[0].plainText,
      'https://4pda.to/s/as6yuPiz0p3HexBT/love_4PDA.gif',
    );
    expectEq(smileyTags[1].arg, ':-)');

    // BBCode: brackets inside quoted spoiler args, single-quoted quote attrs,
    // lazy `data-src` images, and snapback `alt="*"` links.
    final spBracket =
        parseBbcode('[spoiler="Android 14 [PixelOS]"]Текст[/spoiler]').single
            as BbTag;
    expectEq(spBracket.name, 'spoiler');
    expectEq(spBracket.arg, 'Android 14 [PixelOS]');
    expectEq(spBracket.plainText, 'Текст');

    final qSingle =
        parseBbcode(
              "[quote name='Xin2324' date='27.12.26, 08:18' post='36590']Привет[/quote]",
            ).single
            as BbTag;
    final qm = parseQuoteMeta(qSingle);
    expectEq(
      [qm.author, qm.date, qm.postId],
      ['Xin2324', '27.12.26, 08:18', 36590],
    );

    final htmlNodes = htmlToBb(
      parseHtmlFragment(
        '<a href="/forum/index.php?act=findpost&amp;pid=12345"><img alt="*" src="x.gif"/></a>'
        '<img data-src="https://4pda.to/s/lazy_spoiler.jpg" src="blank.gif"/>',
      ),
    );
    expect(
      htmlNodes.any(
        (n) => n is BbTag && n.name == 'snapback' && n.plainText == '12345',
      ),
      'snapback сохранён кликабельным',
    );
    expect(
      htmlNodes.any(
        (n) =>
            n is BbTag &&
            n.name == 'img' &&
            n.plainText.contains('lazy_spoiler.jpg'),
      ),
      'data-src картинка внутри спойлера подхвачена',
    );

    // Desktop IPB post: skip status icons (including unsized pawns) and pick
    // the real 100x100 avatar from `/s/`.
    final desktopAv =
        WebTopicPage.parse('''
      <title>Тест аватарок - 4PDA</title>
      <table class="ipbtable" data-post="77711">
        <tr>
          <td>
            <img src="https://4pda.to/s/as6yPawnWithoutDims.gif" alt="" />
            <img src="https://4pda.to/s/status_icon.gif" width="16" height="16" alt="Online" />
            <img src="https://4pda.to/s/as6ywWuxd4g53PyfjUtJ0Xz2nqoHQn1clLL4sIuRhaRoU6F.jpg" width="100" height="100" alt="" />
            <span class="normalname"><a href="https://4pda.to/forum/index.php?showuser=265624">freemsk1</a></span>
          </td>
          <td><span class="postdetails">Сегодня, 12:00 <a href="index.php?showtopic=1&amp;view=findpost&amp;p=77711">#1</a></span></td>
        </tr>
        <tr><td><div class="postcolor">Привет!</div></td></tr>
      </table>
    ''')!;
    expectEq(
      desktopAv.posts.single.avatarUrl,
      'https://4pda.to/s/as6ywWuxd4g53PyfjUtJ0Xz2nqoHQn1clLL4sIuRhaRoU6F.jpg',
      'настоящий аватар из /s/ извлечён, иконка-пешка без размеров пропущена',
    );

    final pawnOnlyAv =
        WebTopicPage.parse('''
      <title>Тест пешки - 4PDA</title>
      <table class="ipbtable" data-post="77712">
        <tr>
          <td>
            <img src="https://4pda.to/s/as6yUnknownStatusPawn.png" alt="" />
            <span class="normalname"><a href="https://4pda.to/forum/index.php?showuser=265625">user2</a></span>
          </td>
          <td><span class="postdetails">Сегодня, 12:05 <a href="index.php?showtopic=1&amp;view=findpost&amp;p=77712">#2</a></span></td>
        </tr>
        <tr><td><div class="postcolor">Текст</div></td></tr>
      </table>
    ''')!;
    expectEq(
      pawnOnlyAv.posts.single.avatarUrl,
      '',
      'неизвестная иконка без размеров не подставляется вместо аватара',
    );
  });

  test('профиль: кликабельный BBCode в О себе, UserCP и DevDB-вкладки', () async {
    final profHtml = File(fx('profile_excerpt.html')).readAsStringSync();
    final wp = WebProfile.parse(profHtml)!;
    final aboutUrls =
        wp.aboutNodes.whereType<BbTag>().where((t) => t.name == 'url').toList();
    expectEq(aboutUrls.length, 2, 'обе ссылки в «О себе» сохранены как BbTag');
    expectEq(
      aboutUrls.first.arg,
      'https://4pda.to/forum/index.php?showtopic=566122&view=findpost&p=1',
    );

    final cpForm =
        ProfileEditForm.parse('''
      <form action="https://4pda.to/forum/index.php" method="post">
        <input type="hidden" name="act" value="UserCP" />
        <input type="hidden" name="CODE" value="21" />
        <input type="hidden" name="auth_key" value="abcdef0123456789" />
        <table>
          <tr><td>
            <table>
              <tr><td>Город</td><td><input type="text" name="Location" value="Киев" /></td></tr>
              <tr><td>Пол</td><td><select name="gender"><option value="m" selected="selected">Мужчина</option><option value="f">Женщина</option></select></td></tr>
              <tr><td>День</td><td><select name="day"><option value="15" selected="selected">15</option></select></td></tr>
              <tr><td>О себе</td><td><textarea name="Interests">[url=https://4pda.to]4PDA[/url]</textarea></td></tr>
            </table>
          </td></tr>
        </table>
      </form>
    ''', code: '01')!;
    expectEq(cpForm.hiddenFields['auth_key'], 'abcdef0123456789');
    expectEq(cpForm.fields.length, 4);
    expectEq(cpForm.fields[0].value, 'Киев');
    expectEq(cpForm.fields[1].kind, ProfileFieldKind.select);
    expectEq(cpForm.fields[1].value, 'm');
    expectEq(cpForm.fields[2].name, 'day');
    expectEq(cpForm.fields[3].kind, ProfileFieldKind.multiline);

    final passForm =
        ProfileEditForm.parse('''
      <form action="https://4pda.to/forum/index.php" method="post">
        <input type="hidden" name="act" value="UserCP" />
        <input type="hidden" name="CODE" value="29" />
        <input type="hidden" name="auth_key" value="deadbeef" />
        <ul class="info-list">
          <li><span class="title">Текущий пароль</span><input type="password" name="current_pass" /></li>
          <li><span class="title">Новый пароль</span><input type="password" name="new_pass_1" /></li>
          <li><span class="title">Подтвердите пароль</span><input type="password" name="new_pass_2" /></li>
        </ul>
      </form>
    ''', code: '28')!;
    expectEq(passForm.fields.length, 3);
    expect(
      passForm.fields.every((f) => f.kind == ProfileFieldKind.password),
      'поля смены пароля распознаны как password',
    );

    // Real 4PDA `showuser=<id>&action=edit` form with empty action, bio, duplicate select values, and named submit.
    final liveEditUrl =
        'https://4pda.to/forum/index.php?showuser=2556269&action=edit';
    final realEditForm =
        ProfileEditForm.parse(
          '''
      <form action="" method="post" name="theForm">
        <input type="hidden" name="act" value="UserCP" />
        <input type="hidden" name="CODE" value="21" />
        <input type="text" name="field_1" value="Pixel 9" />
        <select name="gender">
          <option value="0">--</option>
          <option value="0">Не указан</option>
          <option value="m" selected="selected">Мужской</option>
        </select>
        <input type="text" name="WebSite" value="https://4pda.to" />
        <input type="text" name="Location" value="Kyiv" />
        <textarea name="bio">Hello</textarea>
        <input type="submit" name="save" value="Сохранить" />
      </form>
    ''',
          code: 'edit',
          sourceUrl: liveEditUrl,
        )!;
    expectEq(realEditForm.actionUrl, liveEditUrl);
    expectEq(realEditForm.sourceUrl, liveEditUrl);
    expectEq(realEditForm.hiddenFields['save'], 'Сохранить');
    final genderField = realEditForm.fields.firstWhere(
      (f) => f.name == 'gender',
    );
    expectEq(genderField.options.length, 2, 'дубликаты <option> удалены');

    // Standalone `act=auth&action=chpass` page skips #auth/#reg/#lostpass and parses #chpass.
    final chpassForms = ProfileEditForm.parseAll(
      '''
      <form id="auth" method="POST" action="https://4pda.to/forum/index.php?act=auth">
        <input type="text" name="login" /><input type="password" name="password" />
      </form>
      <form id="chpass" method="POST" action="https://4pda.to/forum/index.php?act=auth&amp;action=chpass">
        <input type="password" name="old_password" />
        <input type="password" name="new_password" />
        <input type="password" name="new_password2" />
      </form>
    ''',
      code: 'chpass',
      sourceUrl: 'https://4pda.to/forum/index.php?act=auth&action=chpass',
    );
    expectEq(chpassForms.length, 1);
    expectEq(chpassForms.first.fields.length, 3);

    // Personal notepad extracted from `showuser=<id>`.
    final noteForm =
        ProfileEditForm.parseNoteForm(
          '<textarea class="profile-textarea">My note</textarea>',
          memberId: 42,
        )!;
    expectEq(noteForm.fields.single.value, 'My note');
    expect(noteForm.actionUrl.contains('action=save-note'));

    final dev =
        WebDevDbDevice.parse('''
      <h1 class="product-name">Test Phone</h1>
      <div class="item-gallery"><a href="https://4pda.to/s/full.jpg"><img src="https://4pda.to/s/thumb.jpg"/></a></div>
      <div class="rating r5"><div class="num">9</div><div class="text">Отлично</div></div>
      <div class="specifications-list"><h3 class="specifications-title">Экран</h3><dl class="specifications-row"><dt>Диагональ:</dt><dd>6.7"</dd></dl></div>
      <div class="tab" id="comments">
        <ul class="reviews-list"><li><div class="row"><div class="name">Экран</div><div class="num">[5]</div></div><div class="line r5"><span>Отлично!</span></div></li></ul>
        <ul class="reviews">
          <li>
            <div class="rating r5"><span class="num">10</span></div>
            <div class="frame toggle-box" id="comment-1">
              <div class="heading"><div class="name"><a href="https://4pda.to/forum/index.php?showuser=42">Alex</a></div><div class="date">01.01.26</div></div>
              <div class="text-box">Отличный аппарат!</div>
              <div class="bottom"><a class="text-green">да 12</a> / <a href="/dislike/1">2 нет</a></div>
            </div>
          </li>
        </ul>
      </div>
      <div class="tab" id="discussions"><ul class="article-list"><li><div class="title"><a href="https://4pda.to/forum/index.php?showtopic=100">Обсуждение</a></div><div class="upd">Сегодня</div></li></ul></div>
      <div class="tab" id="firmware"><ul class="article-list"><li><div class="title"><a href="https://4pda.to/forum/index.php?showtopic=101">Прошивки</a></div><div class="upd">Вчера</div></li></ul></div>
    ''')!;
    expectEq(dev.gallery.length, 1);
    expectEq(dev.ratingCriteria.single.name, 'Экран');
    expectEq(dev.reviews.single.author, 'Alex');
    expectEq(dev.reviews.single.likes, 12);
    expectEq(dev.discussions.single.title, 'Обсуждение');
    expectEq(dev.firmware.single.title, 'Прошивки');

    final l = AppLayout.fromJson(
      const AppLayout(
        localeCode: 'en',
        autoTranslate: true,
        translateTarget: 'de',
      ).toJson(),
    );
    expectEq(l.localeCode, 'en');
    expect(l.autoTranslate, 'autoTranslate сохранён');
    expectEq(l.translateTarget, 'de');

    // Reputation totals `[+6157/-20]`, `emoid` smileys, and classic IPB quotes.
    final repTotals =
        WebReputationPage.parse('''
        <div class="borderwrap">
          <div class="maintitle">История репутации участника <a href="showuser=1">Test</a> [+6157/-20]</div>
          <table class="ipbtable">
            <tr id="rep-row-1">
              <td><a href="showuser=2">Bob</a></td>
              <td><a href="showtopic=5">Тема</a></td>
              <td>Спасибо <img src="https://4pda.to/s/x.gif" emoid=":good:" alt="good.gif" /></td>
              <td><img src="https://4pda.to/s/as6yyv94W6OwShX3vkKDjype1cLohJOm7mf.gif" /></td>
              <td>Сегодня, 10:00</td>
            </tr>
          </table>
        </div>
      ''')!;
    expectEq(repTotals.positiveCount, 6157);
    expectEq(repTotals.negativeCount, 20);
    expect(
      repTotals.entries.single.reasonNodes.any(
        (n) => n is BbTag && n.name == 'smiley' && n.arg == ':good:',
      ),
      'смайл с emoid распознан как inline smiley, а не блочный img',
    );
    final ipbQuote = htmlToBb(
      parseHtmlFragment(
        '<div class="quotetop">Цитата(User)</div><div class="quotemain">Привет!</div>',
      ),
    );
    expect(
      ipbQuote.any((n) => n is BbTag && n.name == 'quote'),
      'классическая IPB-цитата quotemain распознана',
    );
  });

  test('темы оформления: JSON, ZIP-распаковка и резолвер GitHub URL', () async {
    Uint8List buildZip(Map<String, Uint8List> files) {
      final out = BytesBuilder();
      final cd = BytesBuilder();
      var count = 0;
      for (final e in files.entries) {
        final nameBytes = utf8.encode(e.key);
        final raw = e.value;
        final comp = Uint8List.fromList(ZLibEncoder(raw: true).convert(raw));
        final offset = out.length;

        final lh = ByteData(30);
        lh.setUint32(0, 0x04034b50, Endian.little);
        lh.setUint16(4, 20, Endian.little);
        lh.setUint16(8, 8, Endian.little);
        lh.setUint32(18, comp.length, Endian.little);
        lh.setUint32(22, raw.length, Endian.little);
        lh.setUint16(26, nameBytes.length, Endian.little);
        out
          ..add(lh.buffer.asUint8List())
          ..add(nameBytes)
          ..add(comp);

        final ce = ByteData(46);
        ce.setUint32(0, 0x02014b50, Endian.little);
        ce.setUint16(4, 20, Endian.little);
        ce.setUint16(6, 20, Endian.little);
        ce.setUint16(10, 8, Endian.little);
        ce.setUint32(20, comp.length, Endian.little);
        ce.setUint32(24, raw.length, Endian.little);
        ce.setUint16(28, nameBytes.length, Endian.little);
        ce.setUint32(42, offset, Endian.little);
        cd
          ..add(ce.buffer.asUint8List())
          ..add(nameBytes);
        count++;
      }
      final cdOffset = out.length;
      final cdBytes = cd.toBytes();
      out.add(cdBytes);
      final eocd = ByteData(22);
      eocd.setUint32(0, 0x06054b50, Endian.little);
      eocd.setUint16(8, count, Endian.little);
      eocd.setUint16(10, count, Endian.little);
      eocd.setUint32(12, cdBytes.length, Endian.little);
      eocd.setUint32(16, cdOffset, Endian.little);
      out.add(eocd.buffer.asUint8List());
      return out.toBytes();
    }

    final themeJson = jsonEncode({
      'id': 'rust_liquid',
      'name': 'Rust Liquid Glass',
      'author': 'tester',
      'effect': 'liquidGlass',
      'blurSigma': 22,
      'surfaceOpacity': 0.25,
      'borderRadius': 24,
      'specularIntensity': 0.8,
      'ambientMotion': true,
      'floatingDock': true,
      'backgroundImage': 'bg.png',
      'dark': {
        'seedColor': '#6EA8FF',
        'gradientColors': ['#0A0F1F', '#1B2D52'],
      },
    });
    final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);
    final zip = buildZip({
      'rust-liquid-main/theme.json': Uint8List.fromList(utf8.encode(themeJson)),
      'rust-liquid-main/bg.png': fakePng,
    });

    final extracted = parseThemeZip(
      zip,
      sourceUrl: 'https://github.com/user/rust-liquid',
    );
    expectEq(extracted.pack.id, 'rust_liquid');
    expectEq(extracted.pack.effect, ThemeEffect.liquidGlass);
    expectEq(extracted.pack.blurSigma, 22.0);
    expectEq(extracted.pack.specularIntensity, 0.8);
    expectEq(extracted.pack.ambientMotion, true);
    expectEq(extracted.pack.dark.gradientColors.length, 2);
    expectEq(extracted.backgroundBytes?.length, fakePng.length);
    expectEq(extracted.backgroundExt, 'png');
    expectEq(builtInThemePacks.length, 1);
    expectEq(builtInThemePacks.single.id, 'default_indigo');

    // Flutter/Dart themes: FourpdaTheme roundtrip, ThemeData, and .zip with theme.dart.
    final dartRoundtrip = parseFlutterThemeSource(
      extracted.pack.toFlutterDart(),
    );
    expectEq(dartRoundtrip.id, extracted.pack.id);
    expectEq(dartRoundtrip.name, extracted.pack.name);
    expectEq(dartRoundtrip.effect, ThemeEffect.liquidGlass);
    expectEq(dartRoundtrip.blurSigma, 22.0);
    expectEq(dartRoundtrip.specularIntensity, 0.8);
    expectEq(dartRoundtrip.ambientMotion, true);
    expectEq(dartRoundtrip.dark.seedColor, 0xFF6EA8FF);
    expectEq(dartRoundtrip.dark.gradientColors.length, 2);

    final rawThemeData = parseFlutterThemeSource('''
      // Стандартный Flutter ThemeData
      final myTheme = ThemeData(
        name: 'Pure Flutter OLED',
        effect: ThemeEffect.amoled,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Color(0xFF00E676),
          secondary: Color.fromARGB(255, 0, 200, 120),
        ),
        cardTheme: CardThemeData(color: Color(0xFF0E1218)),
        appBarTheme: AppBarTheme(backgroundColor: Colors.black),
      );
    ''');
    expectEq(rawThemeData.name, 'Pure Flutter OLED');
    expectEq(rawThemeData.effect, ThemeEffect.amoled);
    expectEq(rawThemeData.dark.background, 0xFF000000);
    expectEq(rawThemeData.dark.seedColor, 0xFF00E676);
    expectEq(rawThemeData.dark.cardColor, 0xFF0E1218);

    final dartZip = buildZip({
      'flutter-theme-main/theme.dart': Uint8List.fromList(
        utf8.encode(extracted.pack.toFlutterDart()),
      ),
      'flutter-theme-main/bg.png': fakePng,
    });
    final dartZipExtracted = parseThemeZip(dartZip);
    expectEq(dartZipExtracted.pack.id, 'rust_liquid');
    expectEq(dartZipExtracted.pack.effect, ThemeEffect.liquidGlass);
    expectEq(dartZipExtracted.backgroundBytes?.length, fakePng.length);

    // Full v2 theme test: geometry, typography, chrome, BBCode colors, monoFontFile.
    final pixelThemeDart = '''
      final theme = FourpdaTheme(
        id: 'cyber_brutalist',
        name: 'Cyber Brutalist',
        effect: ThemeEffect.brutalist,
        borderWidth: 2.5,
        monoFontFile: 'mono.ttf',
        dark: ThemePalette(
          seedColor: Color(0xFF00E676),
          quoteBackground: Color(0xFF102018),
          quoteBorderColor: Color(0xFF00E676),
          codeBackground: Color(0xFF060A08),
          codeTextColor: Color(0xFF7CFFB2),
          linkColor: Color(0xFF38BDF8),
          patternColor: Color(0xFF00E676),
          patternOpacity: 0.12,
          gradientType: ThemeGradientType.radial,
          gradientColors: [Color(0xFF09120E), Color(0xFF050807)],
        ),
        geometry: ThemeGeometry(
          cardRadius: 4,
          buttonRadius: 2,
          avatarRadius: 0,
          quoteBorderWidth: 5,
          dockHeight: 68,
        ),
        typography: ThemeTypography(
          fontScale: 1.05,
          titleWeight: FontWeight.w800,
          lineHeight: 1.45,
          uppercaseLabels: true,
        ),
        chrome: ThemeChrome(
          pattern: ThemePatternType.grid,
          patternScale: 20,
          blurCards: false,
          shadowOffsetX: 5,
          shadowOffsetY: 5,
          shadowBlur: 0,
          dockIndicator: ThemeDockIndicator.line,
          pageTransition: ThemePageTransition.fade,
        ),
      );
    ''';
    final parsedPixel = parseFlutterThemeSource(pixelThemeDart);
    final pixelRoundtrip = parseFlutterThemeSource(parsedPixel.toFlutterDart());
    expectEq(pixelRoundtrip.effect, ThemeEffect.brutalist);
    expectEq(pixelRoundtrip.geometry.avatarRadius, 0.0);
    expectEq(pixelRoundtrip.geometry.quoteBorderWidth, 5.0);
    expectEq(pixelRoundtrip.geometry.dockHeight, 68.0);
    expectEq(pixelRoundtrip.typography.titleWeight, 800);
    expectEq(pixelRoundtrip.typography.uppercaseLabels, true);
    expectEq(pixelRoundtrip.chrome.pattern, ThemePatternType.grid);
    expectEq(pixelRoundtrip.chrome.dockIndicator, ThemeDockIndicator.line);
    expectEq(pixelRoundtrip.chrome.pageTransition, ThemePageTransition.fade);
    expectEq(pixelRoundtrip.dark.quoteBorderColor, 0xFF00E676);
    expectEq(pixelRoundtrip.dark.codeTextColor, 0xFF7CFFB2);
    expectEq(pixelRoundtrip.dark.gradientType, ThemeGradientType.radial);

    // ThemeLens: JSON/Dart roundtrip and strict clamping.
    const customLens = ThemeLens(
      width: 26.0,
      strength: 20.0,
      chromatic: 0.14,
      profile: [0.0, 0.1, 0.4, 0.8, 1.0],
      highlightAngle: 180.0,
      highlightWidth: 0.55,
    );
    final lensJsonRound = ThemeLens.fromJson(customLens.toJson());
    expectEq(lensJsonRound.width, 26.0);
    expectEq(lensJsonRound.strength, 20.0);
    expectEq(lensJsonRound.chromatic, 0.14);
    expectEq(lensJsonRound.profile, [0.0, 0.1, 0.4, 0.8, 1.0]);
    expectEq(lensJsonRound.highlightAngle, 180.0);
    expectEq(lensJsonRound.highlightWidth, 0.55);

    final lensPack = AppThemePack(
      id: 'lens_demo',
      name: 'Lens Demo',
      effect: ThemeEffect.liquidGlass,
      blurSigma: 20,
      specularIntensity: 0.8,
      lens: customLens,
    );
    final lensDartRound = parseFlutterThemeSource(lensPack.toFlutterDart());
    expectEq(lensDartRound.lens.width, 26.0);
    expectEq(lensDartRound.lens.strength, 20.0);
    expectEq(lensDartRound.lens.chromatic, 0.14);
    expectEq(lensDartRound.lens.profile, [0.0, 0.1, 0.4, 0.8, 1.0]);
    expectEq(lensDartRound.lens.highlightAngle, 180.0);
    expectEq(lensDartRound.lens.highlightWidth, 0.55);

    // Untrusted/invalid theme values are clamped to safe bounds.
    final hostileLens = ThemeLens.fromJson({
      'width': -999,
      'strength': 99999,
      'chromatic': 5.0,
      'profile': [-2.0, 0.5, 42.0], // fewer than 5 points and outside [0, 1]
      'highlightAngle': -45.0,
      'highlightWidth': 9.0,
    });
    expectEq(hostileLens.width, 0.0);
    expectEq(hostileLens.strength, 48.0);
    expectEq(hostileLens.chromatic, 0.5);
    expectEq(hostileLens.profile.length, 5);
    expectEq(hostileLens.profile, [0.0, 0.5, 1.0, 0.5625, 1.0]);
    expectEq(hostileLens.highlightAngle, 315.0);
    expectEq(hostileLens.highlightWidth, 1.0);

    final nanLens =
        const ThemeLens(
          width: double.nan,
          strength: double.infinity,
          chromatic: double.negativeInfinity,
          profile: [double.nan, 0.2, 0.4, 0.6, 0.8, 0.9, 1.0],
          highlightAngle: double.nan,
          highlightWidth: double.infinity,
        ).clamped();
    expectEq(nanLens.width, ThemeLens.defaultWidth);
    expectEq(nanLens.strength, ThemeLens.defaultStrength);
    expectEq(nanLens.chromatic, ThemeLens.defaultChromatic);
    expectEq(nanLens.profile.length, 5);
    expectEq(nanLens.profile, [0.0, 0.2, 0.4, 0.6, 0.8]);
    expectEq(nanLens.highlightAngle, ThemeLens.defaultHighlightAngle);
    expectEq(nanLens.highlightWidth, ThemeLens.defaultHighlightWidth);

    // ThemeInteraction: JSON/Dart roundtrip and clamping.
    const customInter = ThemeInteraction(
      buttonFeedback: ThemeButtonFeedback.bounce,
      neighborReaction: ThemeNeighborReaction.repel,
      neighborShiftPx: 7.5,
      dockMorph: ThemeDockMorph.stretch,
      listEntrance: ThemeListEntrance.slideUp,
      tabTransition: ThemeTabTransition.scaleFade,
      haptics: ThemeHapticStyle.medium,
      springStiffness: 460.0,
      springDamping: 18.0,
      staggerMs: 45,
    );
    final interJsonRound = ThemeInteraction.fromJson(customInter.toJson());
    expectEq(interJsonRound.buttonFeedback, ThemeButtonFeedback.bounce);
    expectEq(interJsonRound.neighborReaction, ThemeNeighborReaction.repel);
    expectEq(interJsonRound.neighborShiftPx, 7.5);
    expectEq(interJsonRound.dockMorph, ThemeDockMorph.stretch);
    expectEq(interJsonRound.tabTransition, ThemeTabTransition.scaleFade);
    expectEq(interJsonRound.haptics, ThemeHapticStyle.medium);
    expectEq(interJsonRound.springStiffness, 460.0);
    expectEq(interJsonRound.springDamping, 18.0);
    expectEq(interJsonRound.staggerMs, 45);

    final interPack = AppThemePack(
      id: 'inter_demo',
      name: 'Inter Demo',
      interaction: customInter,
    );
    final interDartRound = parseFlutterThemeSource(interPack.toFlutterDart());
    expectEq(
      interDartRound.interaction.buttonFeedback,
      ThemeButtonFeedback.bounce,
    );
    expectEq(
      interDartRound.interaction.neighborReaction,
      ThemeNeighborReaction.repel,
    );
    expectEq(interDartRound.interaction.neighborShiftPx, 7.5);
    expectEq(interDartRound.interaction.dockMorph, ThemeDockMorph.stretch);
    expectEq(interDartRound.interaction.springStiffness, 460.0);
    expectEq(interDartRound.interaction.staggerMs, 45);

    final hostileInter = ThemeInteraction.fromJson({
      'neighborShiftPx': 999,
      'springStiffness': 10,
      'springDamping': 999,
      'staggerMs': -50,
    });
    expectEq(hostileInter.neighborShiftPx, 14.0);
    expectEq(hostileInter.springStiffness, 100.0);
    expectEq(hostileInter.springDamping, 40.0);
    expectEq(hostileInter.staggerMs, 0);

    final ghUrls = resolveThemeDownloadCandidates(
      'https://github.com/user/liquid-glass-theme',
    );
    expect(
      ghUrls.first.endsWith('/archive/refs/heads/main.zip'),
      'GitHub repo резолвится в main.zip',
    );
    expect(
      ghUrls.any((u) => u.endsWith('/main/theme.dart')),
      'GitHub repo включает fallback на theme.dart',
    );
    final blobUrls = resolveThemeDownloadCandidates(
      'https://github.com/user/repo/blob/main/theme.dart',
    );
    expectEq(
      blobUrls.single,
      'https://raw.githubusercontent.com/user/repo/main/theme.dart',
    );
  });

  test(
    'HTTPS-режим (WebFallbackTransport): парсеры новостей, форума, auth и протокол',
    () async {
      expectEq(httpsWebEndpoint.kind, TransportKind.httpsWeb);
      expectEq(
        Endpoint.tryFromJson(httpsWebEndpoint.toJson()),
        httpsWebEndpoint,
      );

      // 1. Internal `WebFallbackTransport` handles `ah`, `ea`, `mb`.
      final wt = WebFallbackTransport();
      final client = FourpdaClient(wt);
      final ah = await client.call('ah', ['1.9.43', '', 'test', 0, 0]);
      expect(ah.ok, 'ah ok');
      expectEq(ah.body.first, 'https-web');
      final ea = await client.call('ea', ['u1']);
      expect(ea.ok, 'ea ok');
      client.ping();
      await client.close();

      // 2. News list parser `parseWebNewsList`.
      final newsHtml = '''
      <article class="post ad" itemid="999999"></article>
      <article class="post" itemid="464975">
        <a href="https://4pda.to/2026/12/28/464975/galax/">
          <img itemprop="image" src="https://4pda.to/s/pic.jpg"/>
        </a>
        <a class="v-count">7</a>
        <span class="autor"><a href="https://4pda.to/forum/index.php?showuser=42">Автор</a></span>
        <meta itemprop="datePublished" content="2026-12-28T18:00:00+00:00"/>
        <h2 class="list-post-title"><a href="https://4pda.to/2026/12/28/464975/galax/">Galax ENT A1</a></h2>
        <div itemprop="description"><p>Компактный мини-ПК</p></div>
      </article>
    ''';
      final news = parseWebNewsList(newsHtml);
      expectEq(news.items.length, 1);
      expectEq(news.items.first.id, 464975);
      expectEq(news.items.first.title, 'Galax ENT A1');
      expectEq(news.items.first.author, 'Автор');
      expectEq(news.items.first.commentsCount, 7);

      // 3. News article and comments parser `parseWebNewsArticle`.
      final artHtml = '''
      <meta property="og:image" content="https://4pda.to/s/hero.webp"/>
      <div class="article">
        <div class="article-header"><h1>Заголовок статьи</h1>
        <div class="article-anons"><div class="article-meta"><time datatime="2026-12-28 18:00:00">28.12.26</time></div>
        <p>Вводный абзац.</p></div></div>
        <p>Основной <b>жирный</b> текст.</p>
      </div>
      <ul class="comment-list level-0">
        <li data-author-id="77"><div id="comment-500">
          <div class="heading"><span class="nickname">Alice</span><a class="date">28.12.26</a></div>
          <div class="content">Отлично!</div>
        </div></li>
      </ul>
    ''';
      final art = parseWebNewsArticle(artHtml, fallbackId: 464975);
      expectEq(art.title, 'Заголовок статьи');
      expect(art.text.contains('[b]жирный[/b]'), 'BBCode сохранён');
      expectEq(art.comments.length, 1);
      expectEq(art.comments.first.author, 'Alice');
      expectEq(art.comments.first.text, 'Отлично!');

      // 4. Forum parsers (`parseWebForumIndex`, `parseWebForumPage`).
      final idxHtml = '''
      <div id="fo_281"><div class="cat_name"><a href="https://4pda.to/forum/index.php?showforum=281">Android</a></div>
      <div class="board_forum_row"><div class="board_forum_name"><a href="https://4pda.to/forum/index.php?showforum=212">Программы</a></div></div></div>
    ''';
      final idx = parseWebForumIndex(idxHtml);
      expectEq(idx.length, 2);
      expect(idx[0].isHeader, 'категория');
      expectEq(idx[0].name, 'Android');
      expectEq(idx[1].id, 212);

      final forumHtml = '''
      <div id="navstrip"><a href="https://4pda.to/forum/index.php?showforum=281">Android</a> &gt; <a href="https://4pda.to/forum/index.php?showforum=212">Программы</a></div>
      <script>var pages = parseInt(5);</script>
      <div class="board_forum_name"><a href="/forum/index.php?showforum=1143">Важные</a></div>
      <div data-topic="205839"><div class="topic_title">(!)<a href="https://4pda.to/forum/index.php?showtopic=205839">Новости ПО</a><a onclick="return tpg(205839,5015);" href="#">*</a></div>
      <div class="topic_body"><span class="topic_desc">Описание темы</span><a href="...view=getlastpost">Послед.:</a> <a href="https://4pda.to/forum/index.php?showuser=99">Tester</a></div></div>
    ''';
      final fp = parseWebForumPage(forumHtml, forumId: 212);
      expectEq(fp.title, 'Программы');
      expectEq(fp.subforums.length, 1);
      expectEq(fp.topics.length, 1);
      expectEq(fp.topics.first.id, 205839);
      expectEq(fp.topics.first.replies, 5015);
      expectEq(fp.topics.first.lastAuthor, 'Tester');
      expectEq(fp.totalTopics, 150);

      // 5. Desktop IPB skin, `st=` announcements, and ngagr filtering.
      final deskIdx = '''
      <div class="borderwrap">
        <div class="maintitle"><a href="https://4pda.to/forum/index.php?showforum=281">Android</a></div>
        <table class="ipbtable"><tr><td><b><a href="https://4pda.to/forum/index.php?showforum=212">Программы</a></b></td></tr></table>
      </div>
    ''';
      final dIdx = parseWebForumIndex(deskIdx);
      expectEq(dIdx.length, 2);
      expect(dIdx[0].isHeader, 'десктоп-категория');
      expectEq(dIdx[1].id, 212);

      final deskForum = '''
      <div id="navstrip"><a href="https://4pda.to/forum/index.php?showforum=212">Программы</a></div>
      <div class="anonce_body"><a href="/forum/index.php?act=announce&amp;f=212&amp;st=239">Навигатор</a></div>
      <table class="ipbtable">
        <tr><td><a id="tid-link-555111" href="https://4pda.to/forum/index.php?showtopic=555111">Тема десктоп-скина</a>
        <div id="tid-desc-555111">Краткое описание</div></td>
        <td><a href="javascript:who_posted(555111)">42</a></td>
        <td><a href="https://4pda.to/forum/index.php?showuser=7">Admin</a></td></tr>
      </table>
    ''';
      final dfp = parseWebForumPage(deskForum, forumId: 212);
      expectEq(dfp.announcements.length, 1);
      expectEq(dfp.announcements.first.id, 239);
      expectEq(dfp.topics.length, 1);
      expectEq(dfp.topics.first.id, 555111);
      expectEq(dfp.topics.first.title, 'Тема десктоп-скина');
      expectEq(dfp.topics.first.replies, 42);
      expectEq(dfp.topics.first.lastAuthor, 'Admin');

      // 6. Auth form parser `parseWebAuthForm`.
      final authHtml = '''
      <form id="auth" method="POST">
        <div class="captcha">
          <input name="captcha-time" value="1700000" type="hidden"/>
          <input name="captcha-sig" value="abc123" type="hidden"/>
          <img src="https://4pda.to/s/cap.gif" data-captcha="renew-login"/>
        </div>
      </form>
    ''';
      final form = parseWebAuthForm(authHtml)!;
      expectEq(form.captchaTime, '1700000');
      expectEq(form.captchaSig, 'abc123');
      expectEq(form.captchaUrl, 'https://4pda.to/s/cap.gif');
    },
  );

  var failed = 0;
  for (final (name, body) in _tests) {
    try {
      await body().timeout(const Duration(seconds: 20));
      stdout.writeln('  ok    $name');
    } catch (e) {
      failed++;
      stdout.writeln('  FAIL  $name\n        $e');
    }
  }
  stdout.writeln(
    failed == 0
        ? 'OK: ${_tests.length} тестов'
        : 'ОШИБКИ: $failed из ${_tests.length}',
  );
  exit(failed == 0 ? 0 : 1);
}
