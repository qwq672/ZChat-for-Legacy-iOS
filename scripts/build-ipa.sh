#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export THEOS="${THEOS:-/opt/theos}"
PROJECT="$ROOT/ZChat"
OUT_DIR="$ROOT/build"

if [ ! -x "$THEOS/bin/theos" ] && [ ! -d "$THEOS/makefiles" ]; then
    echo "Theos not found at $THEOS (set THEOS=/path/to/theos)" >&2
    exit 1
fi

echo "==> Building ZChat with Theos (THEOS=$THEOS)"
JOBS="$(nproc 2>/dev/null || echo 2)"
make -C "$PROJECT" clean
make -C "$PROJECT" -j"$JOBS"

APP_PATH=""
while IFS= read -r candidate; do
    if [ -f "$candidate/Info.plist" ] && [ -f "$candidate/ZChat" ]; then
        APP_PATH="$candidate"
        break
    fi
done < <(find "$PROJECT/.theos" -type d -name 'ZChat.app' | sort)
if [ -z "$APP_PATH" ] || [ ! -d "$APP_PATH" ]; then
    echo "ZChat.app with Info.plist was not produced under $PROJECT/.theos" >&2
    exit 1
fi
echo "==> App bundle: $APP_PATH"

LDID="$THEOS/toolchain/linux/iphone/bin/ldid"
if [ -x "$LDID" ]; then
    echo "==> Ad-hoc signing binary with ldid"
    "$LDID" -S "$APP_PATH/ZChat" || true
fi

mkdir -p "$OUT_DIR"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload"
cp -R "$APP_PATH" "$STAGE/Payload/ZChat.app"

IPA_PATH="$OUT_DIR/ZChat-1.0-unsigned.ipa"
rm -f "$IPA_PATH"
(cd "$STAGE" && zip -qr -y "$IPA_PATH" Payload)

echo "==> IPA written to $IPA_PATH"
ls -lh "$IPA_PATH"
