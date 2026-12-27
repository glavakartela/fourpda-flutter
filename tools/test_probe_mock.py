#!/usr/bin/env python3
"""
Проверка fourpda_probe.py и кодека на локальном сервере-имитаторе.
Имитатор работает по тому, что видно из трассы: свой WS-handshake с
Sec-WebSocket-Protocol: app, кадры RSV1 (uint32 LE + raw DEFLATE с общим
контекстом и sync-flush на сервере), конверт [id, cmd, ...] и ответ
[id, status, ...]. Против настоящего сервера это НЕ проверка.

    python3 test_probe_mock.py
"""
import base64
import hashlib
import os
import socket
import struct
import subprocess
import sys
import threading
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from fourpda_codec import Inbound, decode, encode  # noqa: E402

GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
GOOD = "0123456789abcdef0123456789abcdef"


def serve(lst: socket.socket, seen: dict, raw: bool = False) -> None:
    conn, _ = lst.accept()
    rest = b""
    if not raw:  # путь 443: HTTP-upgrade; путь 993 (raw): сразу кадры
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += conn.recv(4096)
        head, rest = buf.split(b"\r\n\r\n", 1)
        hdr = {l.split(b": ", 1)[0].lower(): l.split(b": ", 1)[1]
               for l in head.split(b"\r\n")[1:] if b": " in l}
        seen["proto"] = hdr.get(b"sec-websocket-protocol")
        seen["first"] = head.split(b"\r\n")[0]
        acc = base64.b64encode(hashlib.sha1(hdr[b"sec-websocket-key"] + GUID).digest())
        conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n"
                     b"Connection: Upgrade\r\nSec-WebSocket-Accept: " + acc + b"\r\n"
                     b"Sec-WebSocket-Protocol: app\r\n\r\n")
    comp = zlib.compressobj(6, zlib.DEFLATED, -15)  # общий контекст на сервере
    inb = Inbound()

    def send(v, ping_first=False):
        raw = encode(v)
        if ping_first:
            conn.sendall(bytes([0x89, 0]))
        z = (comp.compress(raw) + comp.flush(zlib.Z_SYNC_FLUSH))[:-4]
        body = struct.pack("<I", len(raw)) + z
        n = len(body)
        h = bytes([0xC1]) + (bytes([n]) if n <= 125 else b"\x7e" + struct.pack(">H", n))
        conn.sendall(h + body)

    def handle(m):
        rid, cmd, args = m[0], m[1], m[2:]
        seen.setdefault("cmds", []).append(cmd)
        if cmd == "ah":
            seen["ah"] = args
            send([rid, 0, "0.2.2"])
        elif cmd == "ma":
            send([rid, 0 if args == [7, GOOD] else 1])
        elif cmd == "fi":
            send([rid, 0, [[200, "Административный", 16], [5, "Раздел", 96]]])
        elif cmd == "fs":
            send([rid, 0, [[1, 200, "Административный"]], args[0], "Тестовый раздел", 64, "",
                  [], [], 2,
                  [[11, "Тема один", "", 37, 1, 1747658926, 765, "tab"],
                   [12, "Тема два", "", 96, 7, 1747658930, 4809754, "user"]]],
                 ping_first=True)
        elif cmd == "sl":
            send([rid, 0, 162389, [[1, 1793775600, 0, [], 64, 5, "Автор", 0, "http://x/y.jpg",
                                    "Заголовок новости", "Лид", [], [[1, "тег"]]]]])
        else:
            send([rid, 4])

    data = rest
    try:
        while True:
            # клиентские сообщения сжимаются отдельно (свежий Deflater, finish),
            # поэтому inflate-контекст на сервере сбрасываем после каждого
            for op, pl in (inb.feed(data) if data else []):
                if op == 8:
                    conn.close()
                    return
                if op == 10:
                    seen["pong"] = True
                    continue
                if op in (1, 2):
                    handle(decode(pl))
                    inb.reset()
            data = conn.recv(65536)
            if not data:
                return
    finally:
        conn.close()


def run(env_hash, extra=(), raw=False):
    lst = socket.socket()
    lst.bind(("127.0.0.1", 0))
    lst.listen(1)
    seen: dict = {}
    t = threading.Thread(target=serve, args=(lst, seen, raw), daemon=True)
    t.start()
    env = dict(os.environ, FOURPDA_ID="7", FOURPDA_HASH=env_hash, PYTHONIOENCODING="utf-8")
    p = subprocess.run([sys.executable, os.path.join(HERE, "fourpda_probe.py"),
                        "--raw" if raw else "--plain",
                        "--host", "127.0.0.1", "--port", str(lst.getsockname()[1]),
                        "--timeout", "5", *extra],
                       env=env, capture_output=True, text=True, timeout=30)
    t.join(2)
    lst.close()
    return p, seen


def main() -> None:
    p, seen = run(GOOD)
    out = p.stdout
    assert p.returncode == 0, (p.returncode, out, p.stderr)
    for s in ("ah ok: версия протокола 0.2.2", "ma ok", "Тестовый раздел",
              "Тема два", "Заголовок новости", "OK:"):
        assert s in out, (s, out)
    assert seen["cmds"] == ["ah", "ma", "fi", "fs", "sl"], seen["cmds"]
    assert seen["proto"] == b"app" and seen["first"].startswith(b"GET /ws/ HTTP/1.1")
    assert seen["pong"], "клиент не ответил pong на ping"
    assert GOOD not in out + p.stderr, "хэш не должен печататься"

    p, _ = run("f" * 32)
    assert p.returncode == 1 and "ma (вход) отклонён" in p.stderr, (p.stdout, p.stderr)

    p, seen = run(GOOD, ("--app-version", "0.0.1", "--installer", "x.y"))
    assert p.returncode == 0 and seen["ah"][0] == "0.0.1" and seen["ah"][2] == "x.y"

    p, seen = run(GOOD, raw=True)  # путь 993: кадры без HTTP-upgrade
    assert p.returncode == 0 and seen["cmds"] == ["ah", "ma", "fi", "fs", "sl"], (p.stdout, p.stderr)
    assert "без HTTP-upgrade" in p.stdout

    p, _ = run(GOOD, ("--cmd", "zz"))  # вне белого списка
    assert p.returncode == 1 and "белом списке" in p.stderr
    print("OK: probe + codec работают на имитаторе")


if __name__ == "__main__":
    main()
