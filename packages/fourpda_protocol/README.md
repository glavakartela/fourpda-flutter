# fourpda_protocol

Pure-Dart (`dart:io`, zero external dependencies) implementation of the 4PDA
mobile client protocol, web parsers, BBCode parser, and UI layout model.

```yaml
dependencies:
  fourpda_protocol:
    path: ../../packages/fourpda_protocol
```

Supports Android, iOS, Linux (x64 & ARM64), Windows, and macOS. Does not target
web because raw TCP/TLS sockets (`dart:io`) are required.

## Running Tests

```bash
dart pub get
dart analyze --fatal-infos
dart run test/run_tests.dart
```

## Quick Example

```dart
final session = await connectSession(
  memberId: id,
  sessionHash: hash,
  preferred: savedEndpoint,
);
final news = await session.client.newsList(offset: 0, limit: 30);
final article = await session.client.newsArticle(news.items.first.id);
final commentTree = article.commentTree;
```

## Architecture
- **Transport & Framing**: Staggered endpoint racing (`app.4pda.to:993` raw TCP
  and `app.4pda.ru:443` TLS WebSocket upgrade), RFC 6455 framing with raw
  DEFLATE compression and persistent connection inflate context.
- **Codec (`u`)**: Windows-1251 string encoding, int32 values, nested arrays,
  byte-verified against the Python reference codec in `tools/fourpda_codec.py`.
- **Protocol APIs**: Authentication (`ah`, `ma`, `ml`), news & threaded
  comments (`sl`, `sa`), forums & announcements (`fi`, `fs`, `fn`), QMS
  (`ql`, `qt`), bookmarks (`mb`), profile summary (`ms`), event subscription
  (`ea`).
- **Web Parsers**: Topics & posts (HTML to `BbNode` tree), profiles, reputation
  history, DevDB device specs, favorites, mentions, search results, and
  `dlsess` attachment resolution.
- **Layout Model (`AppLayout`)**: Platform-independent JSON model for dock
  placement, theme, seed color, text scaling, and WCAG contrast validation.
