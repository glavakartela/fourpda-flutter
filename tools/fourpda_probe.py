#!/usr/bin/env python3
"""
Пробный клиент протокола 4PDA: проверяет, пускает ли сервер сторонний
клиент, и читает форум и ленту новостей. Только чтение.

Нужен fourpda_codec.py рядом. Реквизиты берутся из окружения, чтобы не
попадать в историю shell:

    export FOURPDA_ID=<member id>
    export FOURPDA_HASH=<32-hex из пакета ma>      # или введёшь скрытым вводом
    python3 fourpda_probe.py

Сценарий по умолчанию: ah -> ma -> fi -> fs 5 -> sl. Хэш нигде не
печатается. Между запросами пауза, так что нагрузка минимальная.

Чтобы выяснить, фильтрует ли сервер клиентов, прогоняй по очереди:
    (без флагов)                              # как официальный клиент
    --app-version 0.0.1                       # другая версия в ah
    --installer com.example.mine              # другой «установщик» в ah
    --raw                                     # путь app.4pda.to:993 клиента:
                                              # обычный TCP, без TLS и БЕЗ
                                              # HTTP-upgrade (сразу кадры)
"""
from __future__ import annotations

import argparse
import base64
import getpass
import json
import os
import socket
import ssl
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fourpda_codec import (Inbound, OP_BINARY, OP_CLOSE, OP_PING, OP_PONG,  # noqa: E402
                           OP_TEXT, UError, build_frame, decode, encode,
                           make_request)

# Команды, которые безопасно слать произвольно (чтение). Остальное только
# с --unsafe: назначение многих команд пока неизвестно.
READONLY = {"fi", "fs", "fn", "sl", "sa", "ms", "el", "mb", "mn", "ql", "qt"}


class ProbeError(Exception):
    pass


class Conn:
    def __init__(self, host: str, port: int, tls: bool, mask: bool, timeout: float,
                 raw: bool = False):
        self.host, self.port, self.tls, self.raw = host, port, tls, raw
        self.mask, self.timeout = mask, timeout
        self.inb = Inbound()
        self.next_id = 1
        self.sock: socket.socket | None = None
        self.queue: list = []

    def open(self) -> None:
        try:
            s = socket.create_connection((self.host, self.port), timeout=self.timeout)
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            if self.tls:
                s = ssl.create_default_context().wrap_socket(s, server_hostname=self.host)
        except OSError as e:
            raise ProbeError(
                f"не удалось подключиться к {self.host}:{self.port} ({e}). "
                "Проверь доступность: python3 fourpda_probe.py --diagnose")
        self.sock = s
        if self.raw:  # путь 993: официальный клиент не шлёт HTTP-upgrade
            return
        key = base64.b64encode(os.urandom(16)).decode()
        req = "\r\n".join([
            "GET /ws/ HTTP/1.1", f"Host: {self.host}", "Upgrade: websocket",
            "Connection: Upgrade", f"Sec-WebSocket-Key: {key}",
            "Sec-WebSocket-Protocol: app", "Sec-WebSocket-Version: 13", "", ""])
        s.sendall(req.encode("ascii"))
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = s.recv(4096)
            if not chunk:
                raise ProbeError("сервер закрыл соединение при рукопожатии")
            buf += chunk
            if len(buf) > 65536:
                raise ProbeError("слишком длинный ответ рукопожатия")
        head, rest = buf.split(b"\r\n\r\n", 1)
        first = head.split(b"\r\n", 1)[0].decode("latin-1")
        if "101" not in first:
            raise ProbeError("рукопожатие отклонено: " + first)
        if rest:
            self._ingest(rest)

    def _ingest(self, data: bytes) -> None:
        try:
            frames = self.inb.feed(data)
        except (UError, Exception) as e:  # zlib.error тоже сюда
            raise ProbeError(f"не удалось разобрать кадр: {e}")
        for op, payload in frames:
            if op == OP_PING:
                self.sock.sendall(build_frame(payload, OP_PONG, compress=False,
                                              mask=self.mask))
            elif op == OP_CLOSE:
                raise ProbeError("сервер прислал close")
            elif op in (OP_TEXT, OP_BINARY):
                try:
                    self.queue.append(decode(payload))
                except UError as e:
                    raise ProbeError(f"не удалось разобрать пакет: {e}")

    def call(self, cmd: str, params=(), flags: int = 0):
        rid = self.next_id
        self.next_id += 1
        pkt = make_request(cmd, list(params), rid, flags)
        self.sock.sendall(build_frame(encode(pkt), mask=self.mask))
        deadline = time.time() + self.timeout
        while True:
            for i, m in enumerate(self.queue):
                if m and isinstance(m[0], int) and (m[0] & 0x0FFFFFFF) == rid:
                    del self.queue[i]
                    return m[1], m[2:]
            left = deadline - time.time()
            if left <= 0:
                raise ProbeError(f"таймаут ответа на {cmd}")
            self.sock.settimeout(left)
            try:
                data = self.sock.recv(65536)
            except socket.timeout:
                raise ProbeError(f"таймаут ответа на {cmd}")
            if not data:
                raise ProbeError("соединение закрыто сервером")
            self._ingest(data)

    def close(self) -> None:
        try:
            if self.sock:
                self.sock.sendall(build_frame(b"", OP_CLOSE, compress=False,
                                              mask=self.mask))
                self.sock.close()
        except OSError:
            pass


def short(s, n=60) -> str:
    s = str(s).replace("\n", " ")
    return s if len(s) <= n else s[:n] + "…"


def parse_args(raw: str):
    out = []
    for a in filter(None, (x.strip() for x in raw.split(","))):
        try:
            out.append(int(a))
        except ValueError:
            out.append(a)
    return out


def diagnose(timeout: float) -> int:
    """Достижимость двух путей официального клиента (без реквизитов)."""
    print("Пути, зашитые в официальном клиенте:")
    ok = False
    for host, port, kind in (("app.4pda.ru", 443, "TLS"),
                             ("app.4pda.to", 993, "обычный TCP, без TLS")):
        try:
            ip = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)[0][4][0]
            t = time.time()
            socket.create_connection((host, port), timeout=timeout).close()
            print(f"  {host}:{port} ({kind}) -> {ip}: доступен, {time.time() - t:.2f} с")
            ok = True
        except OSError as e:
            print(f"  {host}:{port} ({kind}): НЕДОСТУПЕН ({e})")
    if ok:
        print("Путь app.4pda.to:993 включается флагом --raw (без HTTP-upgrade).")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default=None)
    ap.add_argument("--port", type=int, default=None)
    ap.add_argument("--raw", action="store_true",
                    help="путь 993: обычный TCP, кадры сразу, без TLS и без HTTP-upgrade (по умолчанию app.4pda.to:993)")
    ap.add_argument("--plain", action="store_true", help="без TLS, но с HTTP-upgrade (для тестов)")
    ap.add_argument("--mask", action="store_true", help="маскировать кадры (официальный клиент этого не делает)")
    ap.add_argument("--member-id", type=int, default=None)
    ap.add_argument("--app-version", default="1.9.43")
    ap.add_argument("--installer", default="com.android.shell")
    ap.add_argument("--timeout", type=float, default=15.0)
    ap.add_argument("--cmd", help="выполнить одну команду из белого списка вместо сценария")
    ap.add_argument("--args", default="", help="аргументы команды через запятую")
    ap.add_argument("--diagnose", action="store_true", help="проверить доступность адресов клиента и выйти")
    ap.add_argument("--unsafe", action="store_true", help="разрешить команды вне белого списка")
    a = ap.parse_args()

    if a.diagnose:
        return diagnose(a.timeout)

    mid = a.member_id or int(os.environ.get("FOURPDA_ID", "0"))
    if not mid:
        print("нужен --member-id или FOURPDA_ID", file=sys.stderr)
        return 2
    h = os.environ.get("FOURPDA_HASH") or getpass.getpass("хэш сессии (ввод скрыт): ")

    host = a.host or ("app.4pda.to" if a.raw else "app.4pda.ru")
    port = a.port or (993 if a.raw else 443)
    c = Conn(host, port, not (a.plain or a.raw), a.mask, a.timeout, raw=a.raw)
    try:
        c.open()
        print(f"соединение с {host}:{port} установлено, "
              + ("кадры без HTTP-upgrade" if a.raw else "WS 101 получен"))

        st, body = c.call("ah", [a.app_version, "", a.installer, 0, mid])
        if st != 0:
            raise ProbeError(f"ah отклонён, статус {st}")
        print(f"ah ok: версия протокола {body[0] if body else '?'}")

        st, _ = c.call("ma", [mid, h])
        if st != 0:
            raise ProbeError(f"ma (вход) отклонён, статус {st}")
        print("ma ok: вход выполнен")
        time.sleep(0.3)

        if a.cmd:
            if a.cmd not in READONLY and not a.unsafe:
                raise ProbeError(f"{a.cmd} не в белом списке {sorted(READONLY)}; нужен --unsafe")
            st, body = c.call(a.cmd, parse_args(a.args))
            print(f"{a.cmd} статус {st}")
            print(short(json.dumps(body, ensure_ascii=False), 3000))
            return 0

        st, body = c.call("fi")
        print(f"fi статус {st}: разделов {len(body[0])}; первые:",
              ", ".join(short(x[1], 24) for x in body[0][:5]))
        time.sleep(0.3)

        st, body = c.call("fs", [5, 0, 30])
        print(f"fs 5 статус {st}: «{body[2]}», тем всего {body[7]}")
        for t in body[8][:5]:
            print("   тема", t[0], short(t[1]))
        time.sleep(0.3)

        st, body = c.call("sl", [0, 5, -1, 0])
        print(f"sl статус {st}: новостей всего {body[0]}")
        for n in body[1][:5]:
            print("   новость", n[0], short(n[9]))
        print("OK: сервер принял клиент, чтение работает")
        return 0
    except (ProbeError, OSError, IndexError, TypeError) as e:
        print("ОШИБКА:", e, file=sys.stderr)
        return 1
    finally:
        c.close()


if __name__ == "__main__":
    sys.exit(main())
