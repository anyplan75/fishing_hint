#!/usr/bin/env bash
# 아이폰·아이패드 공통 TestFlight 업로드입니다. 맥 앱은 만들지 않습니다.
# 비밀 열쇠 값은 출력하지 않습니다.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TEAM_ID="ZJYZ656BL8"
BUNDLE_ID="com.baronaksi.app"
BUILD_DIR="$ROOT/build/ios-phone"
ARCHIVE_PATH="$BUILD_DIR/BaroNaksi.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
EXE_DIR="$ROOT/EXE/아이폰"

KEY_DIR="${HOME}/.appstoreconnect/private_keys"
META_FILE="$(find "$KEY_DIR" -maxdepth 1 -name '*.txt' -print -quit)"
if [[ -z "$META_FILE" ]]; then
  echo "App Store Connect 열쇠 폴더에 이름 파일이 없습니다." >&2
  exit 1
fi

eval "$(python3 - "$META_FILE" <<'PY'
import shlex, sys
from pathlib import Path
vals = {}
for line in Path(sys.argv[1]).read_text().splitlines():
    if "=" not in line or line.strip().startswith("#"):
        continue
    key, value = line.split("=", 1)
    vals[key.strip()] = value.strip().strip('"').strip("'")
need = ("ASC_KEY_ID", "ASC_ISSUER_ID")
missing = [name for name in need if not vals.get(name)]
if missing:
    sys.stderr.write("열쇠 이름 파일에 필요한 항목이 없습니다.\n")
    sys.exit(1)
print(f"ASC_KEY_ID={shlex.quote(vals['ASC_KEY_ID'])}")
print(f"ASC_ISSUER_ID={shlex.quote(vals['ASC_ISSUER_ID'])}")
PY
)"

KEY_PATH="$KEY_DIR/AuthKey_${ASC_KEY_ID}.p8"
if [[ ! -f "$KEY_PATH" ]]; then
  echo "App Store Connect 비공개 열쇠 파일이 없습니다." >&2
  exit 1
fi

mkdir -p "$BUILD_DIR" "$EXE_DIR"
cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>export</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
PLIST

redact_log() {
  python3 -c 'import sys,re
text=sys.stdin.read()
text=re.sub(r"AuthKey_[A-Za-z0-9]+\.p8","AuthKey_[redacted].p8",text)
text=re.sub(r"identifier:\s*[A-Za-z0-9]+","identifier: [redacted]",text)
text=re.sub(r"issuer:\s*[0-9a-fA-F-]{8,}","issuer: [redacted]",text)
text=re.sub(r"(authenticationKeyID\s+)\S+",r"\1[redacted]",text)
text=re.sub(r"(authenticationKeyIssuerID\s+)\S+",r"\1[redacted]",text)
text=re.sub(r"(apiKey\s+)\S+",r"\1[redacted]",text)
text=re.sub(r"(apiIssuer\s+)\S+",r"\1[redacted]",text)
text=re.sub(r"(ASC_KEY_ID=)\S+",r"\1[redacted]",text)
text=re.sub(r"(ASC_ISSUER_ID=)\S+",r"\1[redacted]",text)
sys.stdout.write(text)'
}

echo "== 아이폰 아카이브 (서명 없이) =="
rm -rf "$ARCHIVE_PATH"
xcodebuild archive \
  -project BaroNaksi.xcodeproj \
  -scheme BaroNaksi \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  2>&1 | redact_log

echo "== Export =="
rm -rf "$EXPORT_DIR"
mkdir -p "$EXPORT_DIR"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
  -exportPath "$EXPORT_DIR" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  2>&1 | redact_log

IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.ipa' -print -quit)"
if [[ -z "$IPA" ]]; then
  echo "아이폰 설치 파일이 없습니다." >&2
  ls -la "$EXPORT_DIR" >&2 || true
  exit 1
fi

BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ARCHIVE_PATH/Products/Applications/BaroNaksi.app/Info.plist" 2>/dev/null || echo unknown)"
MARKETING="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ARCHIVE_PATH/Products/Applications/BaroNaksi.app/Info.plist" 2>/dev/null || echo unknown)"
DEST="$EXE_DIR/바로낚시-아이폰-${MARKETING}-빌드${BUILD_NUM}.ipa"
cp "$IPA" "$DEST"
echo "보관: $DEST"

echo "== TestFlight 업로드 =="
xcrun altool --upload-app \
  --type ios \
  --file "$IPA" \
  --apiKey "$ASC_KEY_ID" \
  --apiIssuer "$ASC_ISSUER_ID" \
  2>&1 | redact_log

echo "iOS 업로드 요청을 보냈습니다. 번들: ${BUNDLE_ID} 버전: ${MARKETING} 빌드: ${BUILD_NUM}"
