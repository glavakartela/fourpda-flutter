import 'dart:convert';
import 'dart:typed_data';

import 'cp1251.dart';

/// Формат «u»: массивы, int32 и строки в windows-1251. Восстановлен по
/// приложению (u.k / u.r), грамматика и странности сохранены как есть.
class UFormatException implements Exception {
  UFormatException(this.message);
  final String message;
  @override
  String toString() => 'UFormatException: $message';
}

int _wrap32(int v) {
  v &= 0xFFFFFFFF;
  return v >= 0x80000000 ? v - 0x100000000 : v;
}

class _Reader {
  _Reader(this.d);
  final List<int> d;
  int p = 0;
  int peek() => p < d.length ? d[p] : -1;
  int read() => p < d.length ? d[p++] : -1;
}

int _hexVal(int b) {
  if (b >= 0x30 && b <= 0x39) return b - 0x30;
  if (b >= 0x61 && b <= 0x66) return b - 0x61 + 10;
  if (b >= 0x41 && b <= 0x46) return b - 0x41 + 10;
  return 0; // как в приложении: не-hex считается нулём
}

String _parseStr(_Reader r) {
  final sb = StringBuffer();
  var len = 0;
  var line0 = 0; // длина после последнего "\n" (нужно для "\t")
  void put(int cu) {
    sb.writeCharCode(cu);
    len++;
  }

  while (true) {
    final b = r.read();
    if (b == -1) throw UFormatException('EOF внутри строки');
    if (b == 0x22) break;
    if (b != 0x5C) {
      put(b < 0x80 ? b : cp1251High[b - 0x80]);
      continue;
    }
    final e = r.read();
    if (e == -1) throw UFormatException('EOF после \\');
    switch (e) {
      case 0x5C:
        put(0x5C);
      case 0x74: // \t: TAB + добивка пробелами до шага 5 (как в приложении)
        put(9);
        final pad = 5 - ((len - line0) % 5);
        for (var i = 0; i < pad; i++) {
          put(0x20);
        }
      case 0x72:
        put(13);
      case 0x6E:
        put(10);
        line0 = len;
      case 0x66:
        put(12);
      case 0x62:
        put(8);
      case 0x22:
        put(0x22);
      case 0x75:
        var code = 0;
        for (var i = 0; i < 4; i++) {
          code = (code << 4) | _hexVal(r.read());
        }
        put(code);
      default:
        put(e);
    }
  }
  return sb.toString();
}

int _parseInt(_Reader r) {
  final c = r.read();
  int v, sign;
  if (c == 0x2D) {
    v = 0;
    sign = -1;
  } else {
    v = c - 0x30;
    sign = 1;
  }
  while (r.peek() >= 0x30 && r.peek() <= 0x39) {
    v = _wrap32(v * 10 + (r.read() - 0x30));
  }
  return _wrap32(v * sign);
}

List<Object> _parseArray(_Reader r) {
  if (r.read() != 0x5B) throw UFormatException("ожидался '['");
  final out = <Object>[];
  while (true) {
    while (r.peek() == 0x20) {
      r.p++;
    }
    final c = r.peek();
    if (c == 0x5B) {
      out.add(_parseArray(r));
    } else if (c == 0x2D || (c >= 0x30 && c <= 0x39)) {
      out.add(_parseInt(r));
    } else if (c == 0x22) {
      r.p++;
      out.add(_parseStr(r));
    }
    // иначе элемента нет: "[]", "[,1]" и "[1,]" приложение принимает
    var s = r.read();
    while (s == 0x20) {
      s = r.read();
    }
    if (s == 0x5D) return out;
    if (s != 0x2C) {
      throw UFormatException("ожидалось ',' или ']' на позиции ${r.p - 1}");
    }
  }
}

/// bytes -> вложенный List из int / String / List.
List<Object> decodeU(List<int> data) {
  final r = _Reader(data);
  if (r.peek() != 0x5B) {
    throw UFormatException('верхний уровень должен быть массивом');
  }
  return _parseArray(r);
}

final Map<int, int> _cp1251Rev = {
  for (var i = 0; i < 128; i++)
    if (0x80 + i != 0x98) cp1251High[i]: 0x80 + i,
};

void _encStr(String s, BytesBuilder out) {
  out.addByte(0x22);
  for (final u in s.codeUnits) {
    if (u == 0x22 || u == 0x5C) {
      out.addByte(0x5C);
      out.addByte(u);
    } else if (u == 10) {
      out.add(const [0x5C, 0x6E]);
    } else if (u == 13) {
      out.add(const [0x5C, 0x72]);
    } else if (u < 0x80) {
      out.addByte(u);
    } else {
      final b = _cp1251Rev[u];
      if (b != null) {
        out.addByte(b);
      } else {
        // вне cp1251; \uXXXX парсер приложения принимает
        out.add(ascii.encode('\\u${u.toRadixString(16).padLeft(4, '0')}'));
      }
    }
  }
  out.addByte(0x22);
}

void _encVal(Object? v, BytesBuilder out) {
  if (v is int) {
    if (v < -2147483648 || v > 2147483647) {
      throw RangeError('только int32: $v');
    }
    out.add(ascii.encode(v.toString()));
  } else if (v is String) {
    _encStr(v, out);
  } else if (v is List) {
    out.addByte(0x5B);
    for (var i = 0; i < v.length; i++) {
      if (i > 0) out.addByte(0x2C);
      _encVal(v[i], out);
    }
    out.addByte(0x5D);
  } else {
    throw ArgumentError('неподдерживаемый тип: ${v.runtimeType}');
  }
}

Uint8List encodeU(List<Object?> v) {
  final out = BytesBuilder(copy: false);
  _encVal(v, out);
  return out.toBytes();
}
