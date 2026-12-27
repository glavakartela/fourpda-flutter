#!/usr/bin/env python3
"""
Патч v2: пишет в logcat каждый пакет протокола ru.fourpda.client 1.9.43
в сериализованном виде (то, что реально идёт по проводу, после распаковки):

  тег 4PDA_IN   - входящий пакет (u.j, после разбора)
  тег 4PDA_OUT  - исходящий пакет (u.q, до сериализации)

Отличие от v1: u.toString() не печатает вложенные массивы (ветка пустая),
поэтому v1 терял списки. v2 пересериализует пакет через u.r и пишет
строку целиком (windows-1251 -> текст), вложенность сохраняется.

    python3 patch_logging_v2.py <путь/к/ru.fourpda.client-1.9.43_src>

Работает на чистом проекте, на проекте с патчем v1 (обновляет) и
идемпотентен для v2.
    adb logcat -c
    adb logcat -v tag -s 4PDA_IN:D 4PDA_OUT:D > trace.txt
"""
import re
import sys
from pathlib import Path

V1 = "# 4PDA_TRACE_PATCH"
V2 = "# 4PDA_TRACE_PATCH_V2"

ZLOG = """
# 4PDA_TRACE_PATCH
.method static zlog(Ljava/lang/String;Ljava/lang/String;)V
    .locals 4

    const/4 v0, 0x0

    invoke-virtual {p1}, Ljava/lang/String;->length()I

    move-result v1

    :zloop
    if-ge v0, v1, :zdone

    add-int/lit16 v2, v0, 0x5dc

    invoke-static {v2, v1}, Ljava/lang/Math;->min(II)I

    move-result v2

    invoke-virtual {p1, v0, v2}, Ljava/lang/String;->substring(II)Ljava/lang/String;

    move-result-object v3

    invoke-static {p0, v3}, Landroid/util/Log;->d(Ljava/lang/String;Ljava/lang/String;)I

    move v0, v2

    goto :zloop

    :zdone
    return-void
.end method
"""

ZRAW = """
# 4PDA_TRACE_PATCH_V2
.method static zraw(Ljava/lang/String;Lru/fourpda/client/u;)V
    .locals 4

    new-instance v0, Ljava/io/ByteArrayOutputStream;

    invoke-direct {v0}, Ljava/io/ByteArrayOutputStream;-><init>()V

    iget-object v1, p1, Lru/fourpda/client/u;->a:Lru/fourpda/client/u$a;

    invoke-static {v0, v1}, Lru/fourpda/client/u;->r(Ljava/io/ByteArrayOutputStream;Lru/fourpda/client/u$a;)V

    invoke-virtual {v0}, Ljava/io/ByteArrayOutputStream;->toByteArray()[B

    move-result-object v1

    new-instance v2, Ljava/lang/String;

    const-string v3, "windows-1251"

    invoke-direct {v2, v1, v3}, Ljava/lang/String;-><init>([BLjava/lang/String;)V

    invoke-static {p0, v2}, Lru/fourpda/client/u;->zlog(Ljava/lang/String;Ljava/lang/String;)V

    return-void
.end method
"""


def call(tag: str) -> str:
    return (f'\n    const-string v1, "{tag}"\n\n'
            "    invoke-static {v1, p0}, Lru/fourpda/client/u;->zraw"
            "(Ljava/lang/String;Lru/fourpda/client/u;)V\n")


V1_BLOCK = re.compile(
    r'(    const-string v1, "4PDA_(?:IN|OUT)"\n)\n'
    r"    invoke-virtual \{p0\}, Lru/fourpda/client/u;->toString\(\)Ljava/lang/String;\n\n"
    r"    move-result-object v2\n\n"
    r"    invoke-static \{v1, v2\}, Lru/fourpda/client/u;->zlog\(Ljava/lang/String;Ljava/lang/String;\)V\n")


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    f = Path(sys.argv[1]) / "smali" / "ru" / "fourpda" / "client" / "u.smali"
    if not f.is_file():
        sys.exit(f"не найден {f}")
    s = f.read_text(encoding="utf-8")
    if V2 in s:
        print("v2 уже применён")
        return
    if V1 in s:  # апгрейд с v1
        s, n = V1_BLOCK.subn(
            lambda m: m.group(1) + "\n    invoke-static {v1, p0}, Lru/fourpda/client/u;->zraw"
            "(Ljava/lang/String;Lru/fourpda/client/u;)V\n", s)
        assert n == 2, f"ожидал 2 вставки v1, нашёл {n}"
        f.write_text(s.rstrip("\n") + "\n" + ZRAW, encoding="utf-8")
        print("обновлено v1 -> v2:", f)
        return

    j = re.compile(
        r"(\.method public j\(Ljava/io/ByteArrayInputStream;\)Z\n)"
        r"    \.locals 1\n(.*?)(    move-result p1\n)(\n    return p1\n\.end method)", re.S)
    s, n = j.subn(lambda m: m.group(1) + "    .locals 3\n" + m.group(2)
                  + m.group(3) + call("4PDA_IN") + m.group(4), s, count=1)
    assert n == 1, "u.j не совпал с ожидаемой формой"
    q = re.compile(r"(\.method public q\(Ljava/io/ByteArrayOutputStream;\)V\n)    \.locals 1\n")
    s, n = q.subn(lambda m: m.group(1) + "    .locals 3\n" + call("4PDA_OUT"), s, count=1)
    assert n == 1, "u.q не совпал с ожидаемой формой"
    f.write_text(s.rstrip("\n") + "\n" + ZLOG + ZRAW, encoding="utf-8")
    print("готово:", f)


if __name__ == "__main__":
    main()
