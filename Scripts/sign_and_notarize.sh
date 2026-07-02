#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CVAssistant"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
SIGNED_ZIP="$DIST_DIR/$APP_NAME-signed.zip"
NOTARIZED_ZIP="$DIST_DIR/$APP_NAME-notarized.zip"
NOTARY_TIMEOUT="${NOTARY_TIMEOUT:-30m}"

cd "$ROOT"

find_identity() {
  security find-identity -v -p codesigning |
    awk -F '"' '/Developer ID Application/ { print $2; exit }'
}

SIGN_IDENTITY="${SIGN_IDENTITY:-$(find_identity)}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "未找到 Developer ID Application 签名身份。"
  echo "请先在钥匙串中安装 Developer ID Application 证书，或设置 SIGN_IDENTITY。"
  exit 1
fi

Scripts/package_app.sh

echo "使用签名身份：$SIGN_IDENTITY"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP_DIR/Contents/MacOS/$APP_NAME"
codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

rm -f "$SIGNED_ZIP" "$NOTARIZED_ZIP"
ditto -c -k --keepParent "$APP_DIR" "$SIGNED_ZIP"
echo "已生成签名压缩包：$SIGNED_ZIP"

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "未设置 NOTARY_PROFILE，已完成签名但跳过公证。"
  echo "保存公证凭据示例："
  echo "xcrun notarytool store-credentials CVAssistantNotaryProfile --apple-id <Apple ID> --team-id <Team ID>"
  echo "之后执行：NOTARY_PROFILE=CVAssistantNotaryProfile Scripts/sign_and_notarize.sh"
  exit 0
fi

echo "提交 Apple 公证：$NOTARY_PROFILE"
xcrun notarytool submit "$SIGNED_ZIP" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait \
  --timeout "$NOTARY_TIMEOUT"

xcrun stapler staple "$APP_DIR"
xcrun stapler validate "$APP_DIR"
ditto -c -k --keepParent "$APP_DIR" "$NOTARIZED_ZIP"
echo "已生成公证压缩包：$NOTARIZED_ZIP"
