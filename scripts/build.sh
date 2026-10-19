#!/usr/bin/env bash
# Build app theo môi trường, tự chọn entrypoint + env/<env>.json.
#   scripts/build.sh lab                 # apk debug
#   scripts/build.sh staging apk --release
#   scripts/build.sh prod appbundle      # prod mặc định --release
#   scripts/build.sh staging ipa --build-number=2   # ipa luôn --release (TestFlight/App Store)
source "$(dirname "$0")/_env.sh"
TARGET="${2:-apk}"
EXTRA=("${@:3}")
MODE=""
case "${EXTRA[0]:-}" in
  --debug|--profile|--release) MODE="${EXTRA[0]}"; EXTRA=("${EXTRA[@]:1}") ;;
esac
if [ "$TARGET" = ipa ]; then
  # IPA debug không tải lên được App Store Connect và không mở được từ TestFlight (iOS 14+).
  if [ -n "$MODE" ] && [ "$MODE" != --release ]; then
    echo "ipa chỉ build --release (bỏ $MODE)." >&2
  fi
  MODE=--release
elif [ -z "$MODE" ]; then
  if [ "$ENV_NAME" = prod ]; then MODE=--release; else MODE=--debug; fi
fi
set -x
flutter build "$TARGET" "$MODE" -t "$ENTRY" --dart-define-from-file="$ENV_FILE" ${EXTRA[@]+"${EXTRA[@]}"}
