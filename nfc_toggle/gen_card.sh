#!/system/bin/sh
# Generate patched NFC configs for any 4/7/10-byte card UID using device's stock files.
# usage: gen_card.sh <CARD_ID>   (e.g. 11:22:33:44 or AA:BB:CC:DD:EE:FF:01)
# result: $TOG/cards/<AA_BB_CC_DD>/* (files named <idx>_<name> per files.conf)
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"

card=$(normalize_card "$1")
if ! valid_card "$card"; then
  echo "fail: bad card id" >&2
  exit 1
fi
[ -f "$TOG/files.conf" ] || { echo "fail: files.conf missing" >&2; exit 1; }
[ -f "$TOG/patch_conf.awk" ] || { echo "fail: patch_conf.awk missing" >&2; exit 1; }

# PATCH_AWK is chosen in lib.sh: bundled busybox awk when available (deterministic
# across Android versions; old one-true-awk on some ROMs crashes on complex scripts),
# otherwise system busybox awk / system awk.
if [ -z "$PATCH_AWK" ]; then PATCH_AWK="$AWK"; fi

san=$(printf '%s' "$card" | tr ':' '_')
final="$TOG/cards/$san"
mkdir -p "$TOG/cards" || exit 1

all=1
while IFS='|' read -r idx name live rel ctx; do
  case "$idx" in ''|\#*) continue ;; esac
  [ -f "$final/${idx}_${name}" ] || { all=0; break; }
done < "$TOG/files.conf"
if [ "$all" = 1 ] && [ -d "$final" ]; then
  echo "$final"
  exit 0
fi

tmp="$TOG/cards/.$san.tmp.$$"
rm -rf "$tmp"
mkdir -p "$tmp" || exit 1
ok=1
count=0
while IFS='|' read -r idx name live rel ctx; do
  case "$idx" in ''|\#*) continue ;; esac
  src="$TOG/orig/${idx}_${name}"
  if [ ! -f "$src" ]; then
    ok=0
    break
  fi
  $PATCH_AWK -v card_id="$card" -f "$TOG/patch_conf.awk" "$src" > "$tmp/${idx}_${name}" || { ok=0; break; }
  [ -s "$tmp/${idx}_${name}" ] || { ok=0; break; }
  count=$((count + 1))
done < "$TOG/files.conf"
if [ "$ok" != 1 ] || [ "$count" -lt 1 ]; then
  rm -rf "$tmp"
  echo "fail: config generation failed" >&2
  exit 1
fi

chown -R 0:0 "$tmp" 2>/dev/null
chmod 755 "$tmp"
find "$tmp" -type f -exec chmod 644 {} \; 2>/dev/null
if command -v chcon >/dev/null 2>&1; then
  chcon -R u:object_r:system_file:s0 "$tmp" 2>/dev/null
fi
rm -rf "$final"
mv "$tmp" "$final" || { rm -rf "$tmp"; exit 1; }
echo "$final"
