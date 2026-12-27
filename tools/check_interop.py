#!/usr/bin/env python3
"""
Межъязыковые проверки, чтобы Dart- и Python-реализации не разъехались.

  check_interop.py fixtures <каталог test/fixtures>
      фикстуры Dart-тестов совпадают с Python-эталоном (кодек и разбор
      потока сервера с общим inflate-контекстом);
  check_interop.py frames <файл|->
      кадры, собранные Dart (tool/emit_frames.dart), читает Python.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fourpda_codec import Inbound, decode, encode  # noqa: E402


def fixtures(d: str) -> None:
    cases = json.load(open(os.path.join(d, "u_cases.json"), encoding="utf-8"))
    for c in cases["roundtrip"]:
        assert encode(c["value"]).hex() == c["hex"], ("encode", c["hex"])
        assert decode(bytes.fromhex(c["hex"])) == c["value"], ("decode", c["hex"])
    for c in cases["decode_only"]:
        assert decode(bytes.fromhex(c["hex"])) == c["value"], ("decode_only", c["hex"])
    n = 0
    for h in cases["bad"]:
        try:
            decode(bytes.fromhex(h))
        except Exception:
            n += 1
        else:
            raise AssertionError(("должно упасть", h))
    stream = open(os.path.join(d, "server_stream.bin"), "rb").read()
    expected = json.load(open(os.path.join(d, "server_messages.json"), encoding="utf-8"))
    inb, got, pings = Inbound(), [], 0
    for i in range(0, len(stream), 7):  # дробим поток, как TCP
        for op, pl in inb.feed(stream[i:i + 7]):
            if op == 9:
                pings += 1
            else:
                got.append(decode(pl))
    assert got == expected, "поток сервера разобран не так, как ожидают Dart-тесты"
    assert pings == 1
    print(f"OK: фикстуры согласованы ({len(cases['roundtrip'])} roundtrip, "
          f"{len(cases['decode_only'])} decode, {n} bad, {len(expected)} сообщений потока)")


def frames(path: str) -> None:
    src = sys.stdin if path == "-" else open(path, encoding="utf-8")
    n = 0
    for line in src.read().splitlines():
        kind, hx, extra = line.split("\t")
        # у клиентских кадров свой finish на сообщение -> свежий inflate на кадр
        (op, pl), = Inbound().feed(bytes.fromhex(hx))
        assert op == 1, (kind, op)
        if kind == "u":
            assert decode(pl) == json.loads(extra), ("не совпало", extra[:60])
        else:
            assert pl == b"A" * int(extra), "сырой payload не совпал"
        n += 1
    assert n > 0, "нет кадров"
    print(f"OK: Python прочитал {n} кадров, собранных Dart")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("fixtures", "frames"):
        sys.exit(__doc__)
    (fixtures if sys.argv[1] == "fixtures" else frames)(sys.argv[2])
