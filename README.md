# 4PDA Client (Flutter)

Unofficial cross-platform client for the **4PDA** forum and news portal, built
with a pure-Dart protocol layer and a customizable Flutter UI for **Android,
Linux, Windows, and macOS**.

```
packages/fourpda_protocol/   Pure-Dart 4PDA mobile protocol client, codecs, BBCode/HTML parsers, HTTPS fallback
apps/fourpda_app/            Full Flutter application (news & comments, forum, topics, QMS, Liquid Glass, Theme Studio)
apps/fourpda_lite/           Ultra-lightweight 4PDA Lite app (minimal RAM/APK footprint, zero shaders or theme bloat)
tools/                       Python reference codec, mock server tests, and interop verification scripts
docs/PROTOCOL.md             4PDA mobile protocol specification
```

## Features
- **News & Threaded Comments**: Paginated news feed with comment counters, full
  articles (BBCode, inline images, clickable tags), and threaded comment trees
  with karma scores, edited badges, collapsible reply branches, and author
  profile links.
- **Forum & Topics**: Filterable forum index, subforums, announcements,
  paginated topic lists, and full topic reader (20 posts per page, pinned
  header, quotes, spoilers, code blocks, tables, attachments, jump-to-post).
- **In-App Navigation**: Internal 4PDA links — topics, posts, forums, news,
  user profiles, reputation history, DevDB device cards, favorites, mentions,
  attachments, and forum pages — all open natively inside the app.
- **QMS & Attachments**: Contacts, dialogs, messages with BBCode, inline image
  previews with full-screen zoom and saving, and clickable file attachment
  downloads/viewers (automatically resolving 4PDA `dlsess` attachment links
  with session cookies).
- **Favorites & Mentions**: Account favorites (`act=fav`), protocol bookmarks
  (`mb`), local starred topics, and mentions/system alerts inside one unified
  view.
- **Real-Time & Periodic Notifications**: Subscribes to live server events
  (`ea`) and polls QMS, mentions, and favorite topic updates with dock unread
  badges, an in-app notification feed/banner, and native OS notifications on
  Android, Linux, Windows, and macOS.
- **Guest Mode & Authentication**: Sign in via login/password (with captcha),
  session hash (`ma`), or browse news, comments, forums, topics, and profiles
  in **guest mode**. Layout preferences, favorites, saved login key, and
  preferred endpoint persist locally across restarts, with automatic socket
  reconnection.
- **Mobile-Resilient Networking**: Automatic failover across raw TCP
  (`app.4pda.to:993`), TLS WebSocket, and an automatic **HTTPS web fallback
  (`4pda.to:443`)** when cellular 4G/LTE carriers block port 993, with
  IPv4-first socket resolution and crash-safe handover handling.
- **Interactive Theme Studio & Liquid Glass**: Default Material You theme plus
  an in-app **Customization Engine** with tap-to-inspect per-element editing
  (AppBar, cards, quotes, code blocks, spoilers, buttons, inputs, dock),
  live Flutter `.dart` / JSON code editor with instant preview, Impeller
  `ThemeLens` refraction shader, and a dual-spring draggable liquid dock thumb.
  Import custom themes from `.zip`, `.dart`, `.json`, or GitHub repositories
  (see [docs/THEMES.md](docs/THEMES.md)).

## Getting Started

Requires **Flutter** (Dart SDK >= 3.7).

```bash
cd apps/fourpda_app
flutter pub get
flutter run                # Android / connected device
flutter run -d linux       # Linux desktop
flutter run -d windows     # Windows desktop
flutter run -d macos       # macOS desktop
```

### Building Releases

```bash
cd apps/fourpda_app
flutter build apk --release        # Android universal APK
flutter build linux --release      # Linux x64 / ARM64
flutter build windows --release    # Windows x64 / ARM64 (built on Windows)
flutter build macos --release      # macOS (built on macOS)
```

Prebuilt release artifacts for **Android, Linux, Windows, and macOS** are also
produced automatically by GitHub Actions (`.github/workflows/build.yml`).

## Running Tests & Checks

```bash
cd packages/fourpda_protocol && dart pub get && dart analyze --fatal-infos && dart run test/run_tests.dart
cd apps/fourpda_app && flutter pub get && dart analyze && XDG_CONFIG_HOME=$(mktemp -d) flutter test
python3 tools/fourpda_codec.py
python3 tools/test_probe_mock.py
python3 tools/check_interop.py fixtures packages/fourpda_protocol/test/fixtures
bash tools/ci/guard.sh
```

## Security & Repository Hygiene

Never commit raw traffic traces (`trace*.txt` — they contain session hashes and
push tokens), proprietary APKs/smali, signing keystores, or local machine config
(`android/local.properties`). `.gitignore` excludes them and `tools/ci/guard.sh`
enforces this in CI.
