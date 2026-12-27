#!/usr/bin/env bash
# Падает, если в репозиторий попало то, чего там быть не должно:
# трассы (в них хэш сессии), APK и smali официального клиента (чужой
# закрытый код), ключи подписи, похожие на секреты строки.
set -euo pipefail
fail=0

bad=$(git ls-files | grep -Ei '(\.apk$|\.aab$|\.smali$|(^|/)trace[^/]*\.txt$|\.env$|\.jks$|\.keystore$|\.p12$|\.pkcs12$|(^|/)key\.properties$)' || true)
if [ -n "$bad" ]; then
  echo "::error::в репозитории не должно быть этих файлов:"
  echo "$bad"
  fail=1
fi

# хэш сессии в пакете ma: ["ma", id, "<32 hex>"]
if git grep -nE '"ma",[0-9]+,"[0-9a-f]{32}"' >/dev/null; then
  echo "::error::похоже на хэш сессии (пакет ma) в исходниках"
  git grep -nE '"ma",[0-9]+,"[0-9a-f]{32}"' | sed 's/"[0-9a-f]\{32\}"/"<хэш скрыт>"/' || true
  fail=1
fi

# push-токен FCM
if git grep -nE 'APA91b[A-Za-z0-9_-]{20,}' >/dev/null; then
  echo "::error::похоже на push-токен FCM в исходниках"
  fail=1
fi

[ "$fail" -eq 0 ] && echo "guard: чисто"
exit "$fail"
