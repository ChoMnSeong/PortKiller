#!/usr/bin/env bash
set -euo pipefail

# 포트킬러 빌드 (SwiftPM, 비샌드박스, ad-hoc 서명)
#   ./build.sh           → build/PortKiller.app 생성
#   ./build.sh install   → 빌드 후 /Applications 로 설치

BIN="PortKiller"
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
BUNDLE="$BUILD/$BIN.app"
CONTENTS="$BUNDLE/Contents"

echo "▶ swift build (release)…"
swift build -c release --product "$BIN"
BINPATH="$(swift build -c release --product "$BIN" --show-bin-path)/$BIN"

rm -rf "$BUILD"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINPATH" "$CONTENTS/MacOS/$BIN"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
[ -f "$ROOT/Resources/AppIcon.icns" ] && cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"

echo "▶ ad-hoc 서명…"
codesign --force --sign - "$BUNDLE"
echo "✅ 빌드 완료: $BUNDLE"

if [[ "${1:-}" == "install" ]]; then
    DEST="/Applications/$BIN.app"
    rm -rf "$DEST"
    cp -R "$BUNDLE" "$DEST"
    codesign --force --sign - "$DEST"
    echo "✅ 설치 완료: $DEST"
    echo "   실행:  open \"$DEST\""
else
    echo "   실행:  open \"$BUNDLE\""
    echo "   설치:  $0 install"
fi
