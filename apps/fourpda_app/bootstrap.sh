#!/usr/bin/env bash
# Создаёт платформенные папки (android, linux) вокруг наших lib/ и pubspec.yaml.
# Запуск:  cd apps/fourpda_app && bash bootstrap.sh
# Потом:   flutter run            (устройство/эмулятор)
#          flutter run -d linux   (десктоп, в т.ч. ARM64/Raspberry Pi)
set -euo pipefail
cd "$(dirname "$0")"
command -v flutter >/dev/null || { echo "flutter не найден в PATH"; exit 1; }

# flutter create может перезаписать наши файлы: сохраняем и возвращаем
tmp=$(mktemp -d)
cp -r lib "$tmp/lib"
cp pubspec.yaml analysis_options.yaml "$tmp/"

flutter create --platforms=android,linux --project-name fourpda_app --org dev.example .

rm -rf lib && cp -r "$tmp/lib" lib
cp "$tmp/pubspec.yaml" "$tmp/analysis_options.yaml" .
rm -f test/widget_test.dart

# INTERNET нужен и в release: шаблон кладёт его только в debug/profile манифесты
python3 - <<'PY'
import pathlib
p = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text(encoding="utf-8")
perm = '<uses-permission android:name="android.permission.INTERNET"/>'
if perm not in s:
    s = s.replace("<application", perm + "\n    <application", 1)
    p.write_text(s, encoding="utf-8")
    print("INTERNET добавлен в основной AndroidManifest.xml")
PY

flutter pub get
echo
echo "Готово. Дальше: flutter run   (или flutter build apk --debug)"
