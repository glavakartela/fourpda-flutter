# Клиент 4PDA (Flutter)

Неофициальный кроссплатформенный клиент форума и сайта 4PDA: чистый Dart-слой
протокола мобильного приложения + Flutter-оболочка с настраиваемым интерфейсом
для Android, Linux, Windows и macOS. Протокол описан в [docs/PROTOCOL.md](docs/PROTOCOL.md).

```
packages/fourpda_protocol/   протокол, выбор адреса, модели, парсер BBCode и HTML (чистый Dart)
apps/fourpda_app/            Flutter-приложение (новости с комментариями, форум, темы, поиск, QMS, профиль)
tools/                       Python: эталонный кодек, пробный клиент, проверки совместимости
docs/PROTOCOL.md             описание протокола мобильного клиента 4PDA
docs/TRACE_PLAN.md           план трасс для будущих функций (постинг, синхронизация, репутация)
```

## Возможности
- **Новости и комментарии**: лента с подгрузкой страниц и счётчиком комментариев,
  полная новость (BBCode, картинки, теги, поиск по тегу), древовидные комментарии
  с кармой, отметками редактирования, сворачиванием веток и переходом в профили авторов.
- **Форум и темы**: список разделов с фильтром, разделы с описанием, объявлениями,
  подразделами и постраничными темами; чтение тем по 20 постов на страницу с шапкой,
  цитатами, спойлерами, кодом, вложениями и переходом к конкретному посту.
- **BBCode**: `b`, `i`, `u`, `s`, `color`, `size`, `font`, `background`, `sub`/`sup`,
  `url`/`email` (внутренние ссылки 4PDA открываются внутри приложения), `img`,
  `quote`, `spoiler`, `code`, `list`/`numlist`, `table`, `left`/`center`/`right`,
  `offtop`, `mod`/`ex`/`cur`, `attachment`, `hr`.
- **Поиск**: разделы, темы выбранного раздела (включая подразделы) и новости
  со строгим ранжированием совпадений.
- **QMS**: контакты, диалоги, сообщения с BBCode, картинками и вложениями;
  системные оповещения 4PDA.
- **Профили**: свой профиль и профиль любого участника (статус, репутация,
  статистика, устройства, достижения).
- **Избранное**: локальные закладки тем на устройстве + быстрый переход к
  избранному и упоминаниям на сайте.
- **Вход и гостевой режим**: вход по логину/паролю (с капчей), по хэшу сессии
  или просмотр новостей, комментариев, форума, тем и профилей **без входа (гость)**.
  Настройки интерфейса, избранное и ключ сессии (при включённом «Запомнить вход»)
  сохраняются локально.
- **Кастомизация**: тема (система/светлая/тёмная), основной цвет, масштаб текста,
  положение панели навигации, порядок, видимость и цвета кнопок.

## Запуск и сборка
Нужен установленный Flutter (Dart SDK >= 3.7):

```bash
cd apps/fourpda_app
flutter pub get
flutter run                # Android / подключённое устройство
flutter run -d linux       # Linux desktop
flutter run -d windows     # Windows desktop
flutter run -d macos       # macOS desktop
```

Релизная сборка:
```bash
cd apps/fourpda_app
flutter build apk --release        # Android APK
flutter build linux --release      # Linux x64/ARM64
flutter build windows --release    # Windows x64 (собирается на Windows)
flutter build macos --release      # macOS (собирается на macOS)
```

Готовые сборки для всех платформ также автоматически собираются в GitHub Actions
(`.github/workflows/build.yml`).

## Проверки (CI)
```bash
cd packages/fourpda_protocol && dart pub get && dart analyze --fatal-infos && dart run test/run_tests.dart
cd apps/fourpda_app && flutter pub get && dart analyze && XDG_CONFIG_HOME=$(mktemp -d) flutter test
python3 tools/fourpda_codec.py
python3 tools/test_probe_mock.py
python3 tools/check_interop.py fixtures packages/fourpda_protocol/test/fixtures
bash tools/ci/guard.sh
```

## Что нельзя коммитить
Трассы (`trace*.txt`: в них хэш сессии и push-токен), APK и smali официального
клиента, ключи подписи, локальные файлы настроек (`android/local.properties`).
`.gitignore` их исключает, а `tools/ci/guard.sh` в CI проверяет индекс репозитория.
