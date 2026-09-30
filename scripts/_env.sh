# Dùng chung cho scripts/build.sh và scripts/run.sh: chọn entrypoint + file env theo môi trường.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV_NAME="${1:-}"
case "$ENV_NAME" in
  lab)     ENTRY=lib/main_dev.dart ;;
  staging) ENTRY=lib/main_staging.dart ;;
  prod)    ENTRY=lib/main.dart ;;
  *) echo "Môi trường: lab | staging | prod" >&2; exit 1 ;;
esac
ENV_FILE="env/$ENV_NAME.json"
if [ ! -f "$ENV_FILE" ]; then
  echo "Thiếu $ENV_FILE — copy env/example.json rồi chạy: dart run tool/firebase_env.dart $ENV_NAME <google-services.json>" >&2
  exit 1
fi
if ! grep -q '"FIREBASE_PROJECT_ID": "[^"]' "$ENV_FILE"; then
  echo "Lưu ý: $ENV_FILE chưa có FIREBASE_* — app chạy nhưng tắt thông báo đẩy." >&2
fi
