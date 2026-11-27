#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CVAssistant"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
DMG_FILE="$DIST_DIR/$APP_NAME.dmg"
USER_GUIDE="$ROOT/Docs/CVAssistant-使用说明.html"

cd "$ROOT"

if [[ "${SKIP_PACKAGE_APP:-0}" != "1" ]]; then
  Scripts/package_app.sh
fi

if [[ ! -d "$APP_DIR" ]]; then
  echo "未找到 App：$APP_DIR"
  echo "请先运行 Scripts/package_app.sh，或取消 SKIP_PACKAGE_APP。"
  exit 1
fi

STAGING_DIR="$(mktemp -d "$DIST_DIR/dmg-staging.XXXXXX")"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

ditto "$APP_DIR" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"
if [[ -f "$USER_GUIDE" ]]; then
  cp "$USER_GUIDE" "$STAGING_DIR/使用说明.html"
fi

rm -f "$DMG_FILE"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_FILE"

# 刚生成的 DMG 偶尔仍被 diskimages 挂着，verify 会报“资源暂时不可用”。
# 校验前卸载该文件残留的挂载（只处理本 DMG），失败则稍等重试。
detach_leftovers() {
  hdiutil info -plist | /usr/bin/python3 -c '
import plistlib, sys
target = sys.argv[1]
for image in plistlib.loads(sys.stdin.buffer.read()).get("images", []):
    if image.get("image-path") == target:
        entities = image.get("system-entities", [])
        if entities:
            print(entities[0]["dev-entry"])
' "$DMG_FILE" | while read -r device; do
    hdiutil detach "$device" -force -quiet || true
  done
}

verified=0
for attempt in 1 2 3 4 5; do
  detach_leftovers
  if hdiutil verify "$DMG_FILE"; then
    verified=1
    break
  fi
  echo "DMG 校验失败，${attempt} 秒后重试…"
  sleep "$attempt"
done
if [[ "$verified" != "1" ]]; then
  echo "DMG 校验失败：$DMG_FILE"
  exit 1
fi
echo "DMG：$DMG_FILE"
