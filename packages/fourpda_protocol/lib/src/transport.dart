import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Как подключаться. Официальный клиент знает два пути:
///  * rawTcp: обычный TCP, кадры сразу, БЕЗ HTTP-upgrade и без TLS;
///  * tlsWebSocket: TLS + `GET /ws/` (Sec-WebSocket-Protocol: app) + кадры.
/// tcpWebSocket (upgrade без TLS) нужен для тестов.
enum TransportKind { rawTcp, tlsWebSocket, tcpWebSocket }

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

/// Пути, зашитые в официальном клиенте 1.9.43, в его порядке: сначала
/// обычный TCP на 993, при неудаче TLS на 443.
const List<Endpoint> stockEndpoints = [
  Endpoint('app.4pda.to', 993, TransportKind.rawTcp),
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
  void send(List<int> data) => _socket.add(data);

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

/// Открывает транспорт к [e] (TCP/TLS + при необходимости upgrade).
Future<SocketTransport> openEndpoint(Endpoint e, Duration timeout) async {
  final Socket sock =
      e.kind == TransportKind.tlsWebSocket
          ? await SecureSocket.connect(e.host, e.port, timeout: timeout)
          : await Socket.connect(e.host, e.port, timeout: timeout);
  sock.setOption(SocketOption.tcpNoDelay, true);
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
