# 4PDA Mobile Client Protocol (Client 1.9.43, Server Protocol 0.2.2)

Sources: client disassembly and live traffic traces. Markers:
**[code]** observed in client code, **[trace]** confirmed in live traces,
**[?]** hypothesis. No secrets (session hashes or push tokens) are stored here.

## Transport
Two built-in endpoints tried in staggered order **[code]**:
1. **`app.4pda.to:993`, raw TCP (no TLS, no HTTP upgrade)**: RFC 6455 frames
   start immediately.
2. **`app.4pda.ru:443`, TLS + HTTP WebSocket upgrade** **[code]**:
   `GET /ws/ HTTP/1.1` with `Host`, `Upgrade: websocket`, `Connection: Upgrade`,
   `Sec-WebSocket-Key`, `Sec-WebSocket-Protocol: app`, `Sec-WebSocket-Version: 13`
   (no `Origin` or `User-Agent`).

Frames follow RFC 6455 without client masking **[code]**. RSV1 bit indicates
compression: `uint32 LE uncompressed length` + raw DEFLATE. Incoming inflate
context is shared per connection (appending `00 00 FF FF`); outgoing frames use
a fresh deflater per message. Ping (`9`) replies with Pong (`10`).

## Data Format `u` [code]
Nested arrays, int32 integers, and Windows-1251 strings (no float/bool/null):
`array := "[" [value {"," value}] "]"`. Verified against `tools/fourpda_codec.py`.

## Envelope
- Request: `[id | (flags << 28), "cmd", ...args]`
- Response: `[id, status, ...body]` (flags cleared on `id`; `status == 0` = OK)
- Requests are pipelined and matched by `id` out of order **[trace]**.
- Rich text fields use **BBCode**; timestamps are Unix seconds UTC **[trace]**.

## Session & Events
| Command | Arguments | Response / Notes |
|---|---|---|
| `ah` | `[version "1.9.43", "", installer, 0, member_id]` | `["0.2.2"]` protocol handshake |
| `ml` | `[login, password, hidden (0/1), captcha_code]` | `status 0`: `[member_id, login_key, ...]`; `status 4`: `[captcha_challenge]` |
| `ma` | `[member_id, login_key]` | `[]` resume saved session |
| `ms` | `[]` | `[member_id, nick, ..., forum_posts (#3), avatar_url (#4), ...]` |
| `ea` | `["u<member_id>"]` | `[]` subscribe to user push event channel |
| `mb` | `[since_ts, []]` | `[server_ts, deleted_ids, [[id, ..., title (#6), url (#7)], ...]]` bookmarks sync |
| `mf` | `[offset, limit]` | `[total, [...]]` member favorites |
| `mn` | `[since_ts, 0, 0]` | `[server_ts, 0, 0, 0, [...]]` mentions / notifications cursor |
| `ai` | `[fcm_token, 23, 0]` | `[]` push registration |

Server-initiated push packets arrive with `id == 0` or `id == 0x7665` (`"ev"`).

## Forum
- `fi []` -> `[[[id, name, flags, optional_link], ...]]` flat forum index
  (`flags == 16` indicates group headers).
- `fs [forum_id, offset, limit]` -> `[crumbs, id, title, flags, description,
  announcements, subforums, total_topics, topics]`.
  Topic row: `[topic_id, title, description, flags, replies, last_ts,
  last_author_id, last_author_nick]`.
- `fn [announcement_id]` -> `[title, bbcode]`.
- `fd [forum_id]` -> forum metadata and moderators.

## News & Comments
- `sl [offset, limit, category (-1 = all), 0]` -> `[total, [news_item, ...]]`.
  Item (13 fields): `[id, ts, 0, [], flags, author_id, author, comments_count (#7),
  image_url, title, lead, [], tags [[id, name]]]`.
- `sa [id]` -> same header fields plus `#10` full BBCode text, `#11` inline
  images `[[idx, url, w, h, "", ""]]`, and `#13` full comments list:
  `[[id, ts, flags, author_id, author, parent_id, text, karma, avatar_url], ...]`.
  Comment flags: bit `2` = deleted, bit `32` = edited; `parent_id == 0` is a
  root comment. HTML numeric entities (`&#128514;`) are used for emoji.

## QMS
- `ql []` -> `[[contact, ...]]`. Contact: `[member_id, nick, group, avatar_url,
  last_activity, last_msg_ts, unread, dialogs]`.
  System contact `member_id == 0` ("Сообщения 4PDA") carries the "Оповещения"
  dialog inline.
- `ql [member_id]` -> `[[contact]]` with populated dialogs `[dialog_id, created,
  last_msg_ts, title, msg_count, unread, last_msg_id]`.
- `qt [dialog_id, 0, -N]` -> dialog header + last `N` messages:
  `[msg_id, author_id, ts, bbcode, attachments]`.
  Attachment: `[id, kind, name, size, preview_or_url, width, height]`.

## Site Endpoints (HTTP)
Using Dart's default `HttpClient` `User-Agent` (without spoofing a browser UA)
avoids Cloudflare JS challenges on topics, profiles, reputation history, DevDB,
favorites, mentions, and attachments:
- Topics: `https://4pda.to/forum/index.php?showtopic=ID&st=OFFSET`
- Profiles: `https://4pda.to/forum/index.php?showuser=ID`
- Reputation history: `https://4pda.to/forum/index.php?act=rep&view=history&mid=ID`
- Favorites / Mentions (with `member_id` & `pass_hash` cookies):
  `https://4pda.to/forum/index.php?act=fav`, `act=mentions`
- DevDB: `https://4pda.to/devdb/<slug>`
- Short CDN images: `https://4pda.to/s/<token>`
- Attachments: `https://4pda.to/forum/dl/post/<id>/<name>` (resolves directly
  or via `index.php?act=attach&id=<id>&dlsess=<token>`).

## Still Undocumented
Write/mutating protocol layouts (`qp` QMS send, `fm` topic post, `sc` news
comment post, `mr` reputation change) and native `fj` topic packet arguments.
