#!/usr/bin/env bash
# Build app theo môi trường, tự chọn entrypoint + env/<env>.json.
#   scripts/build.sh lab                 # apk debug
#   scripts/build.sh staging apk --release
#   scripts/build.sh prod appbundle      # prod mặc định --release
#   scripts/build.sh prod ipa
source "$(dirname "$0")/_env.sh"
TARGET="${2:-apk}"
MODE="${3:-}"
if [ -z "$MODE" ]; then
  if [ "$ENV_NAME" = prod ]; then MODE=--release; else MODE=--debug; fi
fi
set -x
flutter build "$TARGET" "$MODE" -t "$ENTRY" --dart-define-from-file="$ENV_FILE" "${@:4}"
