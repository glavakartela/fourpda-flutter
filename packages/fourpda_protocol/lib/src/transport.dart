import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'web_transport.dart';

/// Как подключаться. Официальный клиент знает два пути:
///  * rawTcp: обычный TCP, кадры сразу, БЕЗ HTTP-upgrade и без TLS;
///  * tlsWebSocket: TLS + `GET /ws/` (Sec-WebSocket-Protocol: app) + кадры;
///  * httpsWeb: запасной HTTPS-режим поверх `https://4pda.to` (Cloudflare),
///    когда сотовый оператор (4G/LTE) блокирует сервер `app.4pda.to:993`.
/// tcpWebSocket (upgrade без TLS) нужен для тестов.
enum TransportKind { rawTcp, tlsWebSocket, tcpWebSocket, httpsWeb }

class Endpoint {
  const Endpoint(this.host, this.port, this.kind);
  final String host;
  final int port;
  final TransportKind kind;

  String get label => '$host:$port (${kind.name})';

  Map<String, Object> toJson() => {
    'host': host,
    'port': port,
    'kind': kind.name,
  };

  static Endpoint? tryFromJson(Object? j) {
    if (j is! Map) return null;
    final host = j['host'], port = j['port'], kind = j['kind'];
    if (host is! String || port is! int) return null;
    for (final k in TransportKind.values) {
      if (k.name == kind) return Endpoint(host, port, k);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is Endpoint &&
      other.host == host &&
      other.port == port &&
      other.kind == kind;
  @override
  int get hashCode => Object.hash(host, port, kind);
  @override
  String toString() => label;
}

/// Запасной HTTPS-эндпоинт через `https://4pda.to` (Cloudflare) —
/// работает по мобильной сети 4G/LTE, даже когда `app.4pda.to:993` заблокирован.
const Endpoint httpsWebEndpoint = Endpoint(
  '4pda.to',
  443,
  TransportKind.httpsWeb,
);

/// Пути подключения к мобильному серверу 4PDA:
/// 1) `app.4pda.to:993` (основной TCP из официального клиента),
/// 2) прямой IP `31.131.253.250:993` (обход битого/блокирующего DNS мобильных операторов),
/// 3) `app.4pda.to:443` (TLS WebSocket на случай блокировки порта 993),
/// 4) `app.4pda.ru:443` (запасной TLS WebSocket).
const List<Endpoint> stockEndpoints = [
  Endpoint('app.4pda.to', 993, TransportKind.rawTcp),
  Endpoint('31.131.253.250', 993, TransportKind.rawTcp),
  Endpoint('app.4pda.to', 443, TransportKind.tlsWebSocket),
  Endpoint('app.4pda.ru', 443, TransportKind.tlsWebSocket),
];

class TransportException implements Exception {
  TransportException(this.message);
  final String message;
  @override
  String toString() => 'TransportException: $message';
}

abstract class Transport {
  Stream<Uint8List> get input;
  void send(List<int> data);
  Future<void> close();
}

class SocketTransport implements Transport {
  SocketTransport(this._socket) {
    _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
    // Перехватываем асинхронные ошибки записи на разорванном сокете
    // (например, при переключении Wi-Fi <-> 4G+ на Android), чтобы
    // `Socket.done` не падал неперехваченным `SocketException`.
    unawaited(_socket.done.then((_) {}, onError: _onError));
  }

  final Socket _socket;
  final StreamController<Uint8List> _ctrl = StreamController<Uint8List>();
  final BytesBuilder _hs = BytesBuilder();
  Completer<void>? _upgrade;
  bool _upgraded = true;
  bool _closed = false;
  String? lastHandshakeHead;

  @override
  Stream<Uint8List> get input => _ctrl.stream;

  @override
  void send(List<int> data) {
    if (_closed) return;
    try {
      _socket.add(data);
    } catch (e) {
      _onError(e);
    }
  }

  /// HTTP-upgrade для путей 443 и тестов; остаток после заголовков
  /// (кадры, пришедшие в том же сегменте) уходит в [input].
  Future<void> upgrade(String host, {required Duration timeout}) {
    _upgraded = false;
    final c = _upgrade = Completer<void>();
    final rnd = Random.secure();
    final key = base64.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
    _socket.add(
      ascii.encode(
        [
          'GET /ws/ HTTP/1.1',
          'Host: $host',
          'Upgrade: websocket',
          'Connection: Upgrade',
          'Sec-WebSocket-Key: $key',
          'Sec-WebSocket-Protocol: app',
          'Sec-WebSocket-Version: 13',
          '',
          '',
        ].join('\r\n'),
      ),
    );
    return c.future.timeout(
      timeout,
      onTimeout: () {
        throw TransportException('таймаут рукопожатия');
      },
    );
  }

  void _onData(Uint8List d) {
    if (_upgraded) {
      if (!_ctrl.isClosed) _ctrl.add(d);
      return;
    }
    _hs.add(d);
    final b = _hs.toBytes();
    final i = _find(b);
    if (i < 0) {
      if (b.length > 65536) {
        _failUpgrade(TransportException('слишком длинный ответ рукопожатия'));
      }
      return;
    }
    final head = ascii.decode(b.sublist(0, i), allowInvalid: true);
    lastHandshakeHead = head;
    final first = head.split('\r\n').first;
    if (!first.contains('101')) {
      _failUpgrade(TransportException('рукопожатие отклонено: $first'));
      return;
    }
    _upgraded = true;
    final rest = b.sublist(i + 4);
    _upgrade?.complete();
    if (rest.isNotEmpty && !_ctrl.isClosed) _ctrl.add(Uint8List.fromList(rest));
  }

  static int _find(Uint8List b) {
    for (var i = 0; i + 3 < b.length; i++) {
      if (b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _failUpgrade(Object e) {
    final u = _upgrade;
    if (u != null && !u.isCompleted) u.completeError(e);
  }

  void _onError(Object e) {
    _failUpgrade(e);
    if (!_ctrl.isClosed) {
      _ctrl.addError(e);
      _ctrl.close();
    }
  }

  void _onDone() {
    _failUpgrade(TransportException('соединение закрыто при рукопожатии'));
    if (!_ctrl.isClosed) _ctrl.close();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _socket.close().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _socket.destroy();
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

/// Открывает TCP-сокет с приоритетом IPv4 (устойчиво к «сломанному» IPv6
/// у мобильных 4G/LTE-операторов, где `Socket.connect` иначе падает с
/// `errno = 101 Network is unreachable`).
Future<Socket> _connectSocketSmart(
  String host,
  int port,
  Duration timeout,
) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) {
    return Socket.connect(literal, port, timeout: timeout);
  }
  List<InternetAddress> addrs;
  try {
    addrs = await InternetAddress.lookup(host).timeout(timeout);
  } catch (_) {
    return Socket.connect(host, port, timeout: timeout);
  }
  if (addrs.isEmpty) {
    return Socket.connect(host, port, timeout: timeout);
  }
  final v4 = addrs.where((a) => a.type == InternetAddressType.IPv4).toList();
  final v6 = addrs.where((a) => a.type == InternetAddressType.IPv6).toList();
  final ordered = [...v4, ...v6];
  if (ordered.length == 1) {
    return Socket.connect(ordered.first, port, timeout: timeout);
  }

  Object? lastError;
  final perAddrMs = (timeout.inMilliseconds / ordered.length).round().clamp(
    3000,
    timeout.inMilliseconds,
  );
  final perAddr = Duration(milliseconds: perAddrMs);
  for (final addr in ordered) {
    try {
      return await Socket.connect(addr, port, timeout: perAddr);
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError ?? SocketException('Не удалось подключиться к $host:$port');
}

/// Открывает транспорт к [e] (TCP/TLS + при необходимости upgrade,
/// либо HTTPS-транспорт `https://4pda.to` для [TransportKind.httpsWeb]).
Future<Transport> openEndpoint(Endpoint e, Duration timeout) async {
  if (e.kind == TransportKind.httpsWeb) {
    return WebFallbackTransport.connect(timeout: timeout);
  }
  Socket sock = await _connectSocketSmart(e.host, e.port, timeout);
  sock.setOption(SocketOption.tcpNoDelay, true);
  if (e.kind == TransportKind.tlsWebSocket) {
    try {
      sock = await SecureSocket.secure(sock, host: e.host).timeout(timeout);
    } catch (_) {
      sock.destroy();
      rethrow;
    }
  }
  final t = SocketTransport(sock);
  if (e.kind != TransportKind.rawTcp) {
    try {
      await t.upgrade(e.host, timeout: timeout);
    } catch (_) {
      await t.close();
      rethrow;
    }
  }
  return t;
}
