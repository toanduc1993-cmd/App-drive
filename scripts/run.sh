#!/usr/bin/env bash
# Chạy app trên máy/emulator theo môi trường:  scripts/run.sh lab [-d <device>]
source "$(dirname "$0")/_env.sh"
set -x
flutter run -t "$ENTRY" --dart-define-from-file="$ENV_FILE" "${@:2}"
