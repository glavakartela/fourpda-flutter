#!/usr/bin/env bash
# Fails if forbidden files or secret-like tokens are tracked in the repo
# (traces with session hashes, stock APK/smali, signing keys, tokens).
set -euo pipefail
fail=0

bad=$(git ls-files | grep -Ei '(\.apk$|\.aab$|\.smali$|(^|/)trace[^/]*\.txt$|\.env$|\.jks$|\.keystore$|\.p12$|\.pkcs12$|(^|/)key\.properties$)' || true)
if [ -n "$bad" ]; then
  echo "::error::в репозитории не должно быть этих файлов:"
  echo "$bad"
  fail=1
fi

# Session hash in `ma` packet: ["ma", id, "<32 hex>"]
if git grep -nE '"ma",[0-9]+,"[0-9a-f]{32}"' >/dev/null; then
  echo "::error::похоже на хэш сессии (пакет ma) в исходниках"
  git grep -nE '"ma",[0-9]+,"[0-9a-f]{32}"' | sed 's/"[0-9a-f]\{32\}"/"<хэш скрыт>"/' || true
  fail=1
fi

# FCM push token
if git grep -nE 'APA91b[A-Za-z0-9_-]{20,}' >/dev/null; then
  echo "::error::похоже на push-токен FCM в исходниках"
  fail=1
fi

[ "$fail" -eq 0 ] && echo "guard: чисто"
exit "$fail"
