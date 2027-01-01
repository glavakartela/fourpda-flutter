# 4PDA Client (Flutter)

Unofficial cross-platform client for **4PDA** (Android, Linux, Windows, and macOS), available in two editions:
- **4PDA** (`apps/fourpda_app`) — full client with custom themes, Liquid Glass, interactive theme studio, auto-translation, and notifications.
- **4PDA Lite** (`apps/fourpda_lite`) — lightweight low-RAM edition with minimal UI and core forum/news/QMS features.

## Features
- **News & Comments**: Paginated news feed, full articles with images and BBCode, and threaded comments.
- **Forum & Topics**: Searchable forum index, subforums, announcements, paginated topics, 20-post reader with quotes, spoilers, code blocks, smileys, partial quoting, and posting replies.
- **In-App Navigation**: Topics, posts, forums, news, user profiles, reputation history & voting, DevDB device pages, favorites, mentions, and downloads open natively inside the app.
- **QMS**: Contacts, dialogs, messages with inline image previews and attachment downloads.
- **Notifications**: Unread badges and native OS notifications for QMS, mentions, and favorite topic updates.
- **Multi-Language & Auto-Translation**: 12 UI languages and BBCode-safe post/article translation.
- **Mobile-Ready Networking**: Automatic fallback to HTTPS (`4pda.to`) when mobile carriers block the default port, plus guest mode and saved login sessions.
- **Custom Themes (Full edition)**: Clean Material You by default, plus an interactive customization studio and support for custom `.zip`, `.dart`, `.json`, and GitHub themes (see [docs/THEMES.md](docs/THEMES.md)).

## Building from Source

Requires **Flutter** (Dart SDK >= 3.7).

```bash
# Full edition
cd apps/fourpda_app
flutter pub get
flutter build apk --release
flutter build linux --release

# Lite edition
cd apps/fourpda_lite
flutter pub get
flutter build apk --release
flutter build linux --release
```

Prebuilt releases for Android, Linux, Windows, and macOS are available on the [Releases](https://github.com/glavakartela/fourpda-flutter/releases) page.
