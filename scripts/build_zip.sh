#!/usr/bin/env bash
# Build the installable module zip from the repository root.
# Usage: scripts/build_zip.sh [version]
# Output: dist/NFC_Card_Emulator_Helper_v<version>.zip
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  VERSION="$(sed -n 's/^version=//p' module.prop | tr -d '\r' | head -n 1)"
fi
VERSION="${VERSION#v}"
[ -n "$VERSION" ] || { echo "error: cannot determine module version" >&2; exit 1; }

command -v zip >/dev/null 2>&1 || { echo "error: zip is required" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

for item in META-INF LICENSE README.md customize.sh module.prop service.sh uninstall.sh nfc_toggle; do
  [ -e "$item" ] || { echo "error: missing module item: $item" >&2; exit 1; }
  cp -R "$item" "$STAGE/"
done

find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE" -type f -exec chmod 644 {} +
find "$STAGE" -type f -name '*.sh' -exec chmod 755 {} +
chmod 755 "$STAGE/META-INF/com/google/android/update-binary"
for bb in "$STAGE"/nfc_toggle/bin/*/busybox; do
  [ -f "$bb" ] && chmod 755 "$bb"
done
# Fixed timestamps make the archive reproducible across CI runs/runners.
find "$STAGE" -type f -exec touch -t 202601010000.00 {} +

OUT_DIR="$ROOT/dist"
mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/NFC_Card_Emulator_Helper_v${VERSION}.zip"
rm -f "$OUT"

(
  cd "$STAGE"
  find . -type f | sed 's#^\./##' | LC_ALL=C sort | zip -X -q -9 "$OUT" -@
)

EXPECTED="$(find "$STAGE" -type f | wc -l | tr -d ' ')"
if command -v unzip >/dev/null 2>&1; then
  ACTUAL="$(unzip -Z1 "$OUT" | wc -l | tr -d ' ')"
  [ "$ACTUAL" = "$EXPECTED" ] || { echo "error: zip entry count $ACTUAL != $EXPECTED" >&2; exit 1; }
fi

echo "zip=$OUT"
echo "entries=$EXPECTED"
echo "size=$(wc -c < "$OUT" | tr -d ' ')"
if command -v sha256sum >/dev/null 2>&1; then
  echo "sha256=$(sha256sum "$OUT" | awk '{print $1}')"
fi
