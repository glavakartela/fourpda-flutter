import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// WebSocket-подобные кадры клиента 4PDA: RFC 6455, но клиентские кадры
/// без маски, а бит RSV1 означает «payload сжат»: uint32 LE длины
/// распакованного + raw DEFLATE.
const int rsv1 = 0x40;
const int opText = 1, opBinary = 2, opClose = 8, opPing = 9, opPong = 10;

class FrameException implements Exception {
  FrameException(this.message);
  final String message;
  @override
  String toString() => 'FrameException: $message';
}

class Frame {
  Frame(this.opcode, this.payload);
  final int opcode;
  final Uint8List payload;
}

Uint8List buildFrame(
  List<int> payload, {
  int opcode = opText,
  bool compress = true,
  bool fin = true,
  bool mask = false,
}) {
  final out = BytesBuilder(copy: false);
  Uint8List body;
  if (compress) {
    final z = ZLibEncoder(raw: true, level: 6).convert(payload);
    final b = BytesBuilder(copy: false);
    final len = ByteData(4)..setUint32(0, payload.length, Endian.little);
    b.add(len.buffer.asUint8List());
    b.add(z);
    body = b.toBytes();
  } else {
    body = payload is Uint8List ? payload : Uint8List.fromList(payload);
  }
  out.addByte((fin ? 0x80 : 0) | (compress ? rsv1 : 0) | (opcode & 0x0F));
  final n = body.length;
  final m = mask ? 0x80 : 0;
  if (n <= 125) {
    out.addByte(m | n);
  } else if (n <= 0xFFFF) {
    out.addByte(m | 126);
    out.add((ByteData(2)..setUint16(0, n)).buffer.asUint8List());
  } else {
    out.addByte(m | 127);
    out.add((ByteData(8)..setUint64(0, n)).buffer.asUint8List());
  }
  if (mask) {
    final rnd = Random.secure();
    final key = List<int>.generate(4, (_) => rnd.nextInt(256));
    out.add(key);
    final masked = Uint8List(n);
    for (var i = 0; i < n; i++) {
      masked[i] = body[i] ^ key[i & 3];
    }
    out.add(masked);
  } else {
    out.add(body);
  }
  return out.toBytes();
}

class _Collector implements Sink<List<int>> {
  final BytesBuilder b = BytesBuilder(copy: false);
  @override
  void add(List<int> data) => b.add(data);
  @override
  void close() {}
  Uint8List take() => b.takeBytes();
}

class _Inflater {
  _Inflater() {
    _sink = ZLibDecoder(raw: true).startChunkedConversion(_col);
  }
  final _Collector _col = _Collector();
  late final ByteConversionSink _sink;

  Uint8List inflate(List<int> input) {
    _sink.add(input);
    return _col.take();
  }
}

const List<int> _syncTail = [0x00, 0x00, 0xFF, 0xFF];

/// Разбор входящего потока кадров.
///
/// [persistentInflate] = true: один inflate-контекст на соединение (так
/// клиент читает ответы сервера). false: свежий контекст на каждое
/// сообщение (так клиент сжимает свои запросы, у каждого свой finish).
class InboundParser {
  InboundParser({this.persistentInflate = true});
  final bool persistentInflate;
  Uint8List _buf = Uint8List(0);
  _Inflater _inf = _Inflater();

  void resetInflater() => _inf = _Inflater();

  List<Frame> feed(List<int> data) {
    final nb =
        Uint8List(_buf.length + data.length)
          ..setRange(0, _buf.length, _buf)
          ..setRange(_buf.length, _buf.length + data.length, data);
    _buf = nb;
    final out = <Frame>[];
    while (true) {
      if (_buf.length < 2) break;
      final b0 = _buf[0], b1 = _buf[1];
      var n = b1 & 0x7F;
      var off = 2;
      final bd = ByteData.sublistView(_buf);
      if (n == 126) {
        if (_buf.length < 4) break;
        n = bd.getUint16(2);
        off = 4;
      } else if (n == 127) {
        if (_buf.length < 10) break;
        n = bd.getUint64(2);
        off = 10;
      }
      List<int>? key;
      if (b1 & 0x80 != 0) {
        if (_buf.length < off + 4) break;
        key = _buf.sublist(off, off + 4);
        off += 4;
      }
      if (_buf.length < off + n) break;
      var payload = Uint8List.fromList(_buf.sublist(off, off + n));
      _buf = Uint8List.fromList(_buf.sublist(off + n));
      if (key != null) {
        for (var i = 0; i < payload.length; i++) {
          payload[i] ^= key[i & 3];
        }
      }
      final op = b0 & 0x0F;
      if ((op == opText || op == opBinary) && (b0 & rsv1) != 0) {
        if (payload.length < 4)
          throw FrameException('сжатый кадр короче 4 байт');
        final ulen = ByteData.sublistView(payload).getUint32(0, Endian.little);
        if (!persistentInflate) resetInflater();
        final input =
            BytesBuilder(copy: false)
              ..add(payload.sublist(4))
              ..add(persistentInflate ? _syncTail : const <int>[]);
        Uint8List raw;
        try {
          raw = _inf.inflate(input.toBytes());
        } on FormatException catch (e) {
          throw FrameException('inflate: ${e.message}');
        } on Exception catch (e) {
          throw FrameException('inflate: $e');
        }
        if (raw.length != ulen) {
          throw FrameException(
            'длина после inflate ${raw.length} != заявленной $ulen',
          );
        }
        payload = raw;
      }
      out.add(Frame(op, payload));
    }
    return out;
  }
}
