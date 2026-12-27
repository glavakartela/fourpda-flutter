#!/usr/bin/env python3
"""
Кодек протокола официального клиента 4PDA (v1.9.43).

Восстановлен по smali (apktool), НЕ по живому трафику:
  u.k  -> decode()        парсер формата "u"
  u.r  -> encode()        сериализатор
  y$a  -> Inbound         разбор входящих WS-кадров (RSV1 = сжато)
  y.u  -> build_frame()   сборка исходящих кадров
  v$k.o-> make_request()  конверт запроса

Что проверено только чтением кода и помечено ниже как (UNVERIFIED):
  * экранирование в энкодере для символов вне cp1251
  * семантика команд и формат ответов (конверт ответа здесь не разбирается)
"""
from __future__ import annotations

import os
import struct
import zlib
from typing import List, Tuple, Union

Value = Union[int, str, list]


class UError(ValueError):
    pass


# --------------------------------------------------------------------------
# Формат "u": массивы, int32, строки в windows-1251
# --------------------------------------------------------------------------

def _wrap32(v: int) -> int:
    return ((v + 2**31) % 2**32) - 2**31


def _dec_byte(b: int) -> str:
    if b < 0x80:
        return chr(b)
    if b == 0x98:  # в cp1251 не определён; приложение подставляет пробел
        return " "
    return bytes([b]).decode("cp1251")


class _Reader:
    __slots__ = ("d", "p")

    def __init__(self, data: bytes):
        self.d = data
        self.p = 0

    def peek(self) -> int:
        return self.d[self.p] if self.p < len(self.d) else -1

    def read(self) -> int:
        if self.p < len(self.d):
            b = self.d[self.p]
            self.p += 1
            return b
        return -1


def _hex(b: int) -> int:
    if 0x30 <= b <= 0x39:
        return b - 0x30
    if 0x61 <= b <= 0x66:
        return b - 0x61 + 10
    if 0x41 <= b <= 0x46:
        return b - 0x41 + 10
    return 0  # как в приложении: не-hex считается нулём


def _parse_str(r: _Reader) -> str:
    sb: List[str] = []
    line0 = 0  # длина после последнего "\n" (нужно для "\t")
    while True:
        b = r.read()
        if b == -1:
            raise UError("EOF внутри строки")
        if b == 0x22:  # "
            break
        if b != 0x5C:  # не "\"
            sb.append(_dec_byte(b))
            continue
        e = r.read()
        if e == -1:
            raise UError("EOF после \\")
        if e == 0x5C:
            sb.append("\\")
        elif e == 0x74:  # \t: TAB + добивка пробелами до шага 5 (как в приложении)
            sb.append("\t")
            sb.extend(" " * (5 - ((len(sb) - line0) % 5)))
        elif e == 0x72:
            sb.append("\r")
        elif e == 0x6E:
            sb.append("\n")
            line0 = len(sb)
        elif e == 0x66:
            sb.append("\f")
        elif e == 0x62:
            sb.append("\b")
        elif e == 0x22:
            sb.append('"')
        elif e == 0x75:  # \uXXXX
            code = 0
            for _ in range(4):
                code = (code << 4) | _hex(r.read())
            sb.append(chr(code))
        else:
            sb.append(chr(e))
    s = "".join(sb)
    try:  # склеить суррогатные пары из \uD83D\uDE00
        s = s.encode("utf-16-le", "surrogatepass").decode("utf-16-le")
    except UnicodeDecodeError:
        pass
    return s


def _parse_int(r: _Reader) -> int:
    c = r.read()
    if c == 0x2D:
        v, sign = 0, -1
    else:
        v, sign = c - 0x30, 1
    while 0x30 <= r.peek() <= 0x39:
        v = _wrap32(v * 10 + (r.read() - 0x30))
    return _wrap32(v * sign)


def _parse_array(r: _Reader) -> list:
    if r.read() != 0x5B:
        raise UError("ожидался '['")
    out: list = []
    while True:
        while r.peek() == 0x20:
            r.p += 1
        c = r.peek()
        if c == 0x5B:
            out.append(_parse_array(r))
        elif c == 0x2D or 0x30 <= c <= 0x39:
            out.append(_parse_int(r))
        elif c == 0x22:
            r.p += 1
            out.append(_parse_str(r))
        # иначе элемента нет: "[]", "[,1]" и "[1,]" приложение принимает
        c = r.read()
        while c == 0x20:
            c = r.read()
        if c == 0x5D:
            return out
        if c != 0x2C:
            raise UError("ожидалось ',' или ']' на позиции %d" % (r.p - 1))


def decode(data: bytes) -> list:
    """bytes -> вложенный list из int / str / list."""
    r = _Reader(data)
    if r.peek() != 0x5B:
        raise UError("верхний уровень должен быть массивом")
    return _parse_array(r)


def _enc_str(s: str) -> bytes:
    out = bytearray(b'"')
    for ch in s:
        o = ord(ch)
        if ch == '"' or ch == "\\":
            out += b"\\" + ch.encode()
        elif ch == "\n":
            out += b"\\n"
        elif ch == "\r":
            out += b"\\r"
        elif o < 0x80:
            out.append(o)
        else:
            try:
                out += ch.encode("cp1251")
            except UnicodeEncodeError:
                # (UNVERIFIED) как именно это делает u.r, не выяснено;
                # \uXXXX парсер приложения принимает
                if o > 0xFFFF:
                    o -= 0x10000
                    units = [0xD800 + (o >> 10), 0xDC00 + (o & 0x3FF)]
                else:
                    units = [o]
                for u in units:
                    out += b"\\u%04x" % u
    out += b'"'
    return bytes(out)


def _enc_val(v: Value, out: bytearray) -> None:
    if isinstance(v, bool):
        raise TypeError("bool в формате u не существует")
    if isinstance(v, int):
        if not -(2**31) <= v < 2**31:
            raise OverflowError("только int32")
        out += str(v).encode()
    elif isinstance(v, str):
        out += _enc_str(v)
    elif isinstance(v, (list, tuple)):
        out.append(0x5B)
        for i, x in enumerate(v):
            if i:
                out.append(0x2C)
            _enc_val(x, out)
        out.append(0x5D)
    else:
        raise TypeError("неподдерживаемый тип: %r" % type(v))


def encode(v: list) -> bytes:
    if not isinstance(v, (list, tuple)):
        raise TypeError("верхний уровень должен быть списком")
    out = bytearray()
    _enc_val(v, out)
    return bytes(out)


# --------------------------------------------------------------------------
# WebSocket-кадры (как у клиента: свои, без маски, RSV1 = "сжато")
# --------------------------------------------------------------------------

RSV1 = 0x40
OP_TEXT, OP_BINARY, OP_CLOSE, OP_PING, OP_PONG = 1, 2, 8, 9, 10
_TAIL = b"\x00\x00\xff\xff"


def build_frame(payload: bytes, opcode: int = OP_TEXT, compress: bool = True,
                fin: bool = True, mask: bool = False) -> bytes:
    """Как y.u: raw DEFLATE (уровень 6, finish на каждое сообщение),
    перед данными uint32 LE с длиной распакованного. Клиент приложения
    кадры НЕ маскирует; mask=True добавлен только для совместимости с
    серверами, которые этого требуют по RFC."""
    if compress:
        c = zlib.compressobj(6, zlib.DEFLATED, -15)
        body = struct.pack("<I", len(payload)) + c.compress(payload) + c.flush()
    else:
        body = payload
    b0 = (0x80 if fin else 0) | (RSV1 if compress else 0) | (opcode & 0x0F)
    n = len(body)
    mbit = 0x80 if mask else 0
    if n <= 125:
        hdr = bytes([b0, mbit | n])
    elif n <= 0xFFFF:
        hdr = bytes([b0, mbit | 126]) + struct.pack(">H", n)
    else:
        hdr = bytes([b0, mbit | 127]) + struct.pack(">Q", n)
    if mask:
        key = os.urandom(4)
        body = bytes(b ^ key[i & 3] for i, b in enumerate(body))
        return hdr + key + body
    return hdr + body


class Inbound:
    """Разбор потока входящих кадров. Inflater общий на соединение
    (контекст между сообщениями сохраняется), как в y$a."""

    def __init__(self) -> None:
        self.buf = b""
        self.inf = zlib.decompressobj(-15)

    def reset(self) -> None:  # приложение сбрасывает Inflater по флагу
        self.inf = zlib.decompressobj(-15)

    def feed(self, data: bytes) -> List[Tuple[int, bytes]]:
        """Возвращает [(opcode, payload)], payload для RSV1 уже распакован."""
        self.buf += data
        out: List[Tuple[int, bytes]] = []
        while True:
            b = self.buf
            if len(b) < 2:
                break
            b0, b1 = b[0], b[1]
            n, off = b1 & 0x7F, 2
            if n == 126:
                if len(b) < 4:
                    break
                n, off = struct.unpack(">H", b[2:4])[0], 4
            elif n == 127:
                if len(b) < 10:
                    break
                n, off = struct.unpack(">Q", b[2:10])[0], 10
            key = b""
            if b1 & 0x80:
                key, off = b[off:off + 4], off + 4
                if len(key) < 4:
                    break
            if len(b) < off + n:
                break
            payload = b[off:off + n]
            self.buf = b[off + n:]
            if key:
                payload = bytes(x ^ key[i & 3] for i, x in enumerate(payload))
            op = b0 & 0x0F
            if op in (OP_TEXT, OP_BINARY) and b0 & RSV1:
                ulen = struct.unpack("<I", payload[:4])[0]
                data_ = self.inf.decompress(payload[4:] + _TAIL)
                if len(data_) != ulen:
                    raise UError("длина после inflate %d != заявленной %d"
                                 % (len(data_), ulen))
                payload = data_
            out.append((op, payload))
        return out


# --------------------------------------------------------------------------
# Конверт запроса:  [ id | flags<<28, "<cmd>", *params ]
# --------------------------------------------------------------------------

def cmd_from_code(code: int) -> str:
    """16-битный код из v$k.<init>(I) -> двухсимвольная команда,
    младший байт первым (0x6174 -> 'ta')."""
    return chr(code & 0xFF) + chr((code >> 8) & 0xFF)


def make_request(cmd: Union[str, int], params: list = (), req_id: int = 1,
                 flags: int = 0) -> list:
    if isinstance(cmd, int):
        cmd = cmd_from_code(cmd)
    return [_wrap32(req_id | (flags << 28)), cmd, *params]


# --------------------------------------------------------------------------
# Самопроверка
# --------------------------------------------------------------------------

def _selftest() -> None:
    cases = [
        [], [1], [-5, 0, 2147483647, -2147483648], ["abc"], [[]], [[1, [2, [3]]], "x"],
        ["Привет, мир!", "Ёё № «кавычки» — тире…"], ['a"b\\c\nd\re'],
        [1, "Ж", [2, "Я"]], ["😀 вне cp1251"],
    ]
    for c in cases:
        assert decode(encode(c)) == c, c

    # толерантность парсера приложения
    assert decode(b"[ 1 , 2 ,]") == [1, 2]
    assert decode(b"[,1]") == [1]
    # \t дополняется пробелами до шага 5
    assert decode(b'["a\\tb"]') == [["a\t" + " " * 3 + "b"][0]]
    # байты cp1251 напрямую
    assert decode(b'["\xcf\xf0\xe8\xe2\xe5\xf2"]') == ["Привет"]
    for bad in (b"", b"1", b"[1", b'["a', b"[1 2]"):
        try:
            decode(bad)
        except UError:
            pass
        else:
            raise AssertionError(bad)

    # кадры: несколько сообщений с общим inflate-контекстом, как у сервера
    msgs = [encode(["сообщение", i, list(range(i))]) for i in range(5)]
    comp = zlib.compressobj(6, zlib.DEFLATED, -15)
    wire = b""
    for m in msgs:
        z = comp.compress(m) + comp.flush(zlib.Z_SYNC_FLUSH)
        assert z.endswith(_TAIL)
        z = z[:-4]  # хвост клиент дописывает сам
        body = struct.pack("<I", len(m)) + z
        wire += bytes([0x80 | RSV1 | OP_TEXT]) + (
            bytes([len(body)]) if len(body) <= 125 else
            b"\x7e" + struct.pack(">H", len(body))) + body
    inb = Inbound()
    got = []
    for i in range(0, len(wire), 7):  # дробим поток, как TCP
        got += inb.feed(wire[i:i + 7])
    assert [p for _, p in got] == msgs

    # исходящий кадр читается нашим же разборщиком (без/с маской)
    req = encode(make_request("ta", [123, "Привет"], req_id=7))
    for mk in (False, True):
        (op, pl), = Inbound().feed(build_frame(req, mask=mk))
        assert op == OP_TEXT and pl == req
    big = encode([["x" * 100] * 50])
    (op, pl), = Inbound().feed(build_frame(big))
    assert pl == big
    assert cmd_from_code(0x6174) == "ta" and cmd_from_code(0x6166) == "fa"
    print("OK: все проверки пройдены")


if __name__ == "__main__":
    _selftest()
    r = make_request(0x6161, [], req_id=1)
    print("запрос:", encode(r))
    print("кадр:  ", build_frame(encode(r)).hex())
