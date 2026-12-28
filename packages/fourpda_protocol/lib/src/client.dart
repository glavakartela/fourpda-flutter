import 'dart:async';
import 'dart:typed_data';

import 'endpoints.dart';
import 'frames.dart';
import 'transport.dart';
import 'web.dart';
import 'u_codec.dart';

class RequestTimeout implements Exception {
  RequestTimeout(this.cmd);
  final String cmd;
  @override
  String toString() => 'RequestTimeout: нет ответа на $cmd';
}

class ProtocolException implements Exception {
  ProtocolException(this.message);
  final String message;
  @override
  String toString() => 'ProtocolException: $message';
}

class AuthException implements Exception {
  AuthException(this.status);
  final int status;
  @override
  String toString() => 'AuthException: вход отклонён, статус $status';
}

/// Ответ сервера: `[id, status, ...body]`; status 0 = ОК.
class Response {
  Response(this.id, this.status, this.body);
  final int id;
  final int status;
  final List<Object> body;
  bool get ok => status == 0;
}

/// Мультиплексор запросов поверх [Transport]: запросы идут конвейером,
/// ответы приходят в любом порядке и сопоставляются по id.
class FourpdaClient {
  FourpdaClient(this._t, {this.mask = false}) {
    _t.input.listen(
      _onData,
      onError: (Object e) => _fail(e),
      onDone: () => _fail(TransportException('соединение закрыто сервером')),
      cancelOnError: true,
    );
  }

  final Transport _t;
  final bool mask;
  final InboundParser _parser = InboundParser();
  final Map<int, Completer<Response>> _pending = {};
  final StreamController<List<Object>> _unsolicited =
      StreamController<List<Object>>.broadcast();
  int _next = 1;
  Object? _failure;

  /// Пакеты, которые не являются ответом на наши запросы.
  Stream<List<Object>> get unsolicited => _unsolicited.stream;
  bool get isOpen => _failure == null;

  /// Отправляет лёгкий WebSocket-ping, чтобы NAT/мобильный оператор не
  /// обрывали простаивающее TCP-соединение.
  void ping() {
    if (_failure != null) return;
    try {
      _t.send(
        buildFrame(const [], opcode: opPing, compress: false, mask: mask),
      );
    } catch (e) {
      _fail(e);
    }
  }

  Future<Response> call(
    String cmd, [
    List<Object> params = const [],
    int flags = 0,
    Duration timeout = const Duration(seconds: 20),
  ]) {
    final f = _failure;
    if (f != null) return Future.error(f);
    final id = _next;
    _next = _next >= 0x0FFFFFFF ? 1 : _next + 1;
    final c = Completer<Response>();
    _pending[id] = c;
    final pkt = <Object>[(id | (flags << 28)) & 0x7FFFFFFF, cmd, ...params];
    try {
      _t.send(buildFrame(encodeU(pkt), mask: mask));
    } catch (e) {
      _pending.remove(id);
      _fail(e);
      return Future.error(e);
    }
    return c.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw RequestTimeout(cmd);
      },
    );
  }

  void _onData(Uint8List data) {
    try {
      for (final f in _parser.feed(data)) {
        _handle(f);
      }
    } on FrameException catch (e) {
      _fail(e);
    } on UFormatException catch (e) {
      _fail(e);
    }
  }

  void _handle(Frame f) {
    switch (f.opcode) {
      case opPing:
        try {
          _t.send(
            buildFrame(f.payload, opcode: opPong, compress: false, mask: mask),
          );
        } catch (e) {
          _fail(e);
        }
      case opClose:
        _fail(TransportException('сервер прислал close'));
      case opText:
      case opBinary:
        final m = decodeU(f.payload);
        if (m.isNotEmpty && m[0] is int) {
          final id = (m[0] as int) & 0x0FFFFFFF;
          final c = _pending.remove(id);
          if (c != null) {
            final status = m.length > 1 && m[1] is int ? m[1] as int : -1;
            c.complete(
              Response(id, status, m.length > 2 ? m.sublist(2) : const []),
            );
            return;
          }
        }
        if (!_unsolicited.isClosed) _unsolicited.add(m);
    }
  }

  void _fail(Object e) {
    if (_failure != null) return;
    _failure = e;
    final pend = _pending.values.toList();
    _pending.clear();
    for (final c in pend) {
      if (!c.isCompleted) c.completeError(e);
    }
    if (!_unsolicited.isClosed) _unsolicited.close();
  }

  Future<void> close() async {
    _fail(TransportException('клиент закрыт'));
    await _t.close();
  }
}

class Session {
  Session(
    this.endpoint,
    this.client,
    this.protocolVersion,
    this.elapsed, {
    this.authenticated = false,
  });
  final Endpoint endpoint;
  final FourpdaClient client;
  final String protocolVersion;
  final Duration elapsed;

  /// true после `ma` (вход по сохранённой сессии) или успешного `ml`.
  bool authenticated;

  /// Данные входа, чтобы читать сайт (см. `web.dart`). Только в памяти.
  int? memberId;
  String? loginKey;

  WebSession? get web =>
      (memberId != null && loginKey != null)
          ? WebSession(memberId!, loginKey!)
          : null;
}

class _Opened {
  _Opened(this.client, this.version);
  final FourpdaClient client;
  final String version;
}

/// Подключение «как в приложении»: выбрать рабочий путь (проверка = `ah`),
/// затем, если есть [sessionHash], войти по сохранённой сессии (`ma`).
/// Если прямые серверы `app.4pda.to` заблокированы мобильным оператором
/// (4G/LTE) и [allowHttpsFallback] включён, автоматически переключается на
/// запасной HTTPS-транспорт `https://4pda.to` (Cloudflare).
Future<Session> connectSession({
  int memberId = 0,
  String? sessionHash,
  String appVersion = '1.9.43',
  String installer = 'com.android.shell',
  List<Endpoint> candidates = stockEndpoints,
  Endpoint? preferred,
  Duration perAttempt = const Duration(seconds: 7),
  Duration stagger = const Duration(milliseconds: 350),
  int retries = 0,
  bool allowHttpsFallback = true,
  Future<Transport> Function(Endpoint, Duration)? opener,
  bool mask = false,
}) async {
  Future<_Opened> openAndHandshake(Endpoint e, Duration timeout) async {
    final t = await (opener ?? openEndpoint)(e, timeout);
    final c = FourpdaClient(t, mask: mask);
    try {
      final r = await c.call(
        'ah',
        [appVersion, '', installer, 0, memberId],
        0,
        timeout,
      );
      if (!r.ok) {
        throw ProtocolException('ah отклонён, статус ${r.status}');
      }
      final v =
          r.body.isNotEmpty && r.body[0] is String ? r.body[0] as String : '?';
      return _Opened(c, v);
    } catch (_) {
      await c.close();
      rethrow;
    }
  }

  ConnectResult<_Opened>? res;
  Object? lastError;
  // Не закрепляем httpsWeb как preferred для первой попытки, чтобы при
  // возвращении на Wi-Fi клиент снова быстро подключался по бинарному TCP.
  final binaryPreferred =
      preferred?.kind == TransportKind.httpsWeb ? null : preferred;
  for (var attempt = 0; attempt <= retries; attempt++) {
    try {
      res = await connectBest<_Opened>(
        candidates,
        openAndHandshake,
        preferred: attempt == 0 ? binaryPreferred : null,
        perAttempt: perAttempt,
        stagger: stagger,
        discard: (o) => o.client.close(),
      );
      break;
    } catch (e) {
      lastError = e;
      if (attempt < retries) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  final useWebFallback =
      allowHttpsFallback &&
      opener == null &&
      candidates.any(
        (e) => e.host.contains('4pda') || e.host == '31.131.253.250',
      ) &&
      !candidates.any((e) => e.kind == TransportKind.httpsWeb);
  if (res == null && useWebFallback) {
    try {
      final sw = Stopwatch()..start();
      final opened = await openAndHandshake(
        httpsWebEndpoint,
        const Duration(seconds: 12),
      );
      res = ConnectResult<_Opened>(httpsWebEndpoint, opened, sw.elapsed);
    } catch (webErr) {
      if (lastError is ConnectException) {
        lastError = ConnectException([
          ...lastError.errors,
          '${httpsWebEndpoint.label}: $webErr',
        ]);
      } else {
        lastError = webErr;
      }
    }
  }
  if (res == null) throw lastError!;
  final c = res.value.client;
  if (sessionHash == null) {
    return Session(res.endpoint, c, res.value.version, res.elapsed);
  }
  final r = await c.call('ma', [memberId, sessionHash]);
  if (!r.ok) {
    await c.close();
    throw AuthException(r.status);
  }
  return Session(
      res.endpoint,
      c,
      res.value.version,
      res.elapsed,
      authenticated: true,
    )
    ..memberId = memberId
    ..loginKey = sessionHash;
}
