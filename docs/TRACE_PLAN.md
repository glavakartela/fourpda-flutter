# Trace Capture Plan

To document remaining write operations (posting replies, sending QMS messages,
changing reputation, posting news comments), capture sanitized traces from the
official Android client patched with `tools/patch_logging_v2.py`:

```bash
adb logcat -c && adb logcat -v tag -s 4PDA_IN:D 4PDA_OUT:D > trace_<scenario>.txt
```

**Before sharing any trace**, redact passwords (`ml`), `login_key` (`ml`/`ma`),
and FCM push tokens (`ai`) with `XXX`. Never commit `trace*.txt` files (enforced
by `.gitignore` and `tools/ci/guard.sh`).

## Remaining Scenarios
| # | Scenario | Target Commands |
|---|---|---|
| 1 | Open a topic page 1, page 2, and jump to a specific post | `fj`, `fk` |
| 2 | Reply to a test topic and edit the post | `fm`, `fp` |
| 3 | Send a QMS message with text and an attachment | `qp`, `n$f`, `n$h` |
| 4 | Post a comment on a news article | `sc` |
| 5 | Change reputation on a post / profile | `mr` |
| 6 | Trigger real-time mention & reputation events from a second account | Push events (`id = 0` / `"ev"`) |

## Web Diagnostics
Use `packages/fourpda_protocol/bin/web_fetch.dart` to capture redacted UTF-8
HTML samples of 4PDA web pages for parser tests:

```bash
cd packages/fourpda_protocol
dart run bin/web_fetch.dart "https://4pda.to/forum/index.php?showuser=1" sample.html
```
