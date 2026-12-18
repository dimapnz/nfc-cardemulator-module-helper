#!/system/bin/sh
# NFC_Card_Emulator per-device installer.
# Messages: Russian when device locale is Russian, otherwise English.

umask 022

if ! command -v ui_print >/dev/null 2>&1; then
  ui_print() { echo "$1"; }
fi
if ! command -v abort >/dev/null 2>&1; then
  abort() { echo "$1" >&2; exit 1; }
fi

detect_lang() {
  loc=""
  for p in persist.sys.locale ro.product.locale; do
    v=$(getprop "$p" 2>/dev/null)
    if [ -n "$v" ]; then loc="$v"; break; fi
  done
  if [ -z "$loc" ]; then
    l=$(getprop ro.product.locale.language 2>/dev/null)
    r=$(getprop ro.product.locale.region 2>/dev/null)
    [ -n "$l" ] && loc="$l${r:+-$r}"
  fi
  if [ -z "$loc" ]; then
    l=$(getprop persist.sys.language 2>/dev/null)
    r=$(getprop persist.sys.country 2>/dev/null)
    [ -n "$l" ] && loc="$l${r:+-$r}"
  fi
  loc=$(printf '%s' "$loc" | tr 'A-Z' 'a-z')
  case "$loc" in
    ru|ru[-_]*) INSTALL_LANG=ru ;;
    *) INSTALL_LANG=en ;;
  esac
}

localized() {
  key="$1"
  shift
  if [ "$INSTALL_LANG" = "ru" ]; then
    case "$key" in
      detected_app) printf '%s' "- Обнаружено приложение: $1" ;;
      detected_configs) printf '%s' "- Найдено NFC-конфигов: $1" ;;
      config_line) printf '%s' "- Конфиг: $1" ;;
      install_done) printf '%s' "- Установка завершена. Перезагрузите устройство. Включайте и выключайте эмуляцию кнопкой карты в CardEmulator." ;;
      note_data_missing) printf '%s' "- ПРИМЕЧАНИЕ: данные приложения ещё не созданы. Запустите CardEmulator один раз после перезагрузки, чтобы демон начал следить за ним." ;;
      error_enter) printf '%s' "ОШИБКА: не удалось перейти в каталог модуля: $1" ;;
      error_conflict) printf '%s' "ОШИБКА: другой модуль ($1) изменяет libnfc-*.conf. Удалите его и переустановите этот модуль." ;;
      error_no_pm) printf '%s' "ОШИБКА: менеджер пакетов (pm) недоступен в этой среде. Установка прервана." ;;
      error_no_pkg) printf '%s' "ОШИБКА: приложение CardEmulator не установлено (не найден пакет com.yuanwofei.cardemulator*). Сначала установите приложение, затем переустановите модуль." ;;
      error_no_appdata) printf '%s' "ОШИБКА: не найден каталог данных приложения для $1 (ожидался $2). Запустите приложение один раз и переустановите модуль." ;;
      error_no_configs) printf '%s' "ОШИБКА: на этом устройстве не найдены поддерживаемые NFC-конфиги (libnfc-*.conf с ключами NXP/TMS). Модуль не поддерживает это устройство; ничего не изменено." ;;
      error_missing_source) printf '%s' "ОШИБКА: не найден исходный штатный конфиг: $1" ;;
      error_backup) printf '%s' "ОШИБКА: не удалось сохранить резервную копию $1" ;;
      error_create_dir) printf '%s' "ОШИБКА: не удалось создать каталог модуля для $1" ;;
      error_baseline) printf '%s' "ОШИБКА: не удалось создать базовый конфиг $1" ;;
      error_config_env) printf '%s' "ОШИБКА: не удалось записать $1" ;;
      error_commit) printf '%s' "ОШИБКА: не удалось применить изменения установки; предыдущие файлы восстановлены." ;;
    esac
  else
    case "$key" in
      detected_app) printf '%s' "- Detected app: $1" ;;
      detected_configs) printf '%s' "- Detected NFC config files: $1" ;;
      config_line) printf '%s' "- Config: $1" ;;
      install_done) printf '%s' "- Install complete. Reboot the device. Use the CardEmulator card button to turn emulation ON/OFF." ;;
      note_data_missing) printf '%s' "- NOTE: app data was not created yet. Launch CardEmulator once after reboot so the daemon can start watching it." ;;
      error_enter) printf '%s' "ERROR: cannot enter module directory: $1" ;;
      error_conflict) printf '%s' "ERROR: another module ($1) modifies libnfc-*.conf. Remove it and reinstall this module." ;;
      error_no_pm) printf '%s' "ERROR: package manager (pm) is not available in this environment. Installation aborted." ;;
      error_no_pkg) printf '%s' "ERROR: CardEmulator app is not installed (no package matching com.yuanwofei.cardemulator* was found). Install the app first, then reinstall this module." ;;
      error_no_appdata) printf '%s' "ERROR: app data directory not found for $1 (expected $2). Launch the app once, then reinstall this module." ;;
      error_no_configs) printf '%s' "ERROR: no supported NFC config files (libnfc-*.conf with NXP/TMS keys) were found on this device. This module does not support this device; nothing was changed." ;;
      error_missing_source) printf '%s' "ERROR: stock NFC config source not found: $1" ;;
      error_backup) printf '%s' "ERROR: cannot back up $1" ;;
      error_create_dir) printf '%s' "ERROR: cannot create module directory for $1" ;;
      error_baseline) printf '%s' "ERROR: cannot create baseline config $1" ;;
      error_config_env) printf '%s' "ERROR: cannot write $1" ;;
      error_commit) printf '%s' "ERROR: failed to commit installation changes; previous files restored." ;;
    esac
  fi
}
INSTALL_LOG_FALLBACK=/data/local/tmp/NFC_Card_Emulator_install.log
INSTALL_MOD_LOG=""
install_log() {
  _il_ts=$(date '+%Y-%m-%d %H:%M:%S')
  _il_line="$_il_ts [installer] $1"
  if [ -n "$INSTALL_MOD_LOG" ]; then
    echo "$_il_line" >> "$INSTALL_MOD_LOG" 2>/dev/null
  fi
  echo "$_il_line" >> "$INSTALL_LOG_FALLBACK" 2>/dev/null
  chmod 644 "$INSTALL_LOG_FALLBACK" 2>/dev/null
}
say() {
  _say_key="$1"
  shift
  _say_msg=$(localized "$_say_key" "$@")
  ui_print "$_say_msg"
  # Keep install.log ASCII-only: localized UI text is for ui_print, the log
  # records a stable English key plus its arguments (avoids mojibake in viewers).
  install_log "say: key=$_say_key args=$*"
}
die() {
  install_log "ERROR key=$1 args=$*"
  install_log "context: MODPATH=${MODPATH:-} old_module=$([ -d "${OLD_MOD:-/nonexistent}" ] && echo yes || echo no) app_pkg=${APP_PKG:-} configs=${COUNT:-0} selinux=$(getenforce 2>/dev/null) locale=${loc:-} lang=${INSTALL_LANG:-}"
  if command -v cleanup_tmp >/dev/null 2>&1; then
    if command -v rollback_if_needed >/dev/null 2>&1; then rollback_if_needed; fi
    cleanup_tmp
  fi
  abort "$(localized "$@")"
}

: > "$INSTALL_LOG_FALLBACK" 2>/dev/null
chmod 644 "$INSTALL_LOG_FALLBACK" 2>/dev/null
detect_lang

MODPATH=${MODPATH:-$(pwd)}
cd "$MODPATH" || die error_enter "$MODPATH"
MOD_ID=NFC_Card_Emulator
MOD=/data/adb/modules/$MOD_ID
OLD_MOD="$MOD"
TOG="$MODPATH/nfc_toggle"
STAGE="$MODPATH/.old_backup"
TXN="$MODPATH/.txn_new.$$"
ROLLBACK="$MODPATH/.txn_old.$$"

cleanup_tmp() {
  rm -rf "$STAGE" "$TXN" "$ROLLBACK" 2>/dev/null
}

# ---- transaction helpers -------------------------------------------------
# All generated state is built in $TXN first. Commit renames old paths into
# $ROLLBACK and staged paths into place; any failure restores old paths.
rollback_if_needed() {
  [ -f "$ROLLBACK/committed.list" ] || return 0
  while IFS='|' read -r rb_dest rb_bak rb_had; do
    [ -n "$rb_dest" ] || continue
    install_log "rollback: restore dest=$rb_dest had_old=$rb_had"
    if [ "$rb_had" = "1" ] && { [ -e "$rb_bak" ] || [ -L "$rb_bak" ]; }; then
      rm -rf "$rb_dest" 2>/dev/null
      mv -f "$rb_bak" "$rb_dest" 2>/dev/null || cp -a "$rb_bak" "$rb_dest" 2>/dev/null
    else
      rm -rf "$rb_dest" 2>/dev/null
    fi
  done < "$ROLLBACK/committed.list"
  rm -f "$ROLLBACK/committed.list" 2>/dev/null
  return 0
}

commit_path() {
  c_dest="$1"
  c_src="$2"
  c_bak="$3"
  c_had=0
  if [ -e "$c_dest" ] || [ -L "$c_dest" ]; then
    if ! mv -f "$c_dest" "$c_bak"; then
      install_log "commit_path: mv old failed dest=$c_dest bak=$c_bak"
      return 1
    fi
    c_had=1
  fi
  if [ -e "$c_src" ] || [ -L "$c_src" ]; then
    if ! mv -f "$c_src" "$c_dest"; then
      install_log "commit_path: mv new failed src=$c_src dest=$c_dest"
      [ "$c_had" = "1" ] && mv -f "$c_bak" "$c_dest" 2>/dev/null
      return 1
    fi
  fi
  printf '%s|%s|%s\n' "$c_dest" "$c_bak" "$c_had" >> "$ROLLBACK/committed.list"
  return 0
}

rm -rf "$STAGE" "$TXN" "$ROLLBACK"
mkdir -p "$TOG" || die error_create_dir "$TOG"
install_log "start version=$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null | tr -d '\r' | head -n 1) module_path=$MODPATH"
install_log "device: model=$(getprop ro.product.model) device=$(getprop ro.product.device) android=$(getprop ro.build.version.release) sdk=$(getprop ro.build.version.sdk) abi=$(getprop ro.product.cpu.abi) selinux=$(getenforce 2>/dev/null) locale=${loc:-} lang=${INSTALL_LANG:-}"
install_log "root_dirs: $(for d in /data/adb/ap /data/adb/magisk /data/adb/ksu; do [ -d "$d" ] && printf '%s ' "$d"; done)"
if [ -f /data/adb/metamodule/module.prop ]; then
  _mm_id=$(sed -n 's/^id=//p' /data/adb/metamodule/module.prop 2>/dev/null | tr -d '\r' | head -n 1)
  _mm_ver=$(sed -n 's/^version=//p' /data/adb/metamodule/module.prop 2>/dev/null | tr -d '\r' | head -n 1)
  _mm_flag=$(sed -n 's/^metamodule=//p' /data/adb/metamodule/module.prop 2>/dev/null | tr -d '\r' | head -n 1)
  _mm_link=$(readlink /data/adb/metamodule 2>/dev/null)
  install_log "metamodule: present id=${_mm_id:-unknown} version=${_mm_ver:-unknown} flag=${_mm_flag:-unknown} link=${_mm_link:-none}"
else
  install_log "metamodule: absent (/data/adb/metamodule/module.prop not found)"
  if [ -d /data/adb/ksu ]; then
    install_log "overlay_hint: KernelSU-like root without a metamodule; module system overlays may not be mounted until a metamodule (e.g. meta-overlayfs) is installed or built-in Magic Mount is enabled"
  fi
fi
mkdir -p "$TXN/orig" "$TXN/system" || die error_create_dir "$TXN"
printf 'off\n' > "$TXN/active"
: > "$TXN/files.conf"

# Snapshot the previous module's orig backups + manifest BEFORE touching anything.
# This also makes in-place reinstall (MODPATH == /data/adb/modules/<id>) safe and lets
# an update reuse true stock configs even when currently active overlay is patched.
OLD_MANIFEST=""
OLD_ORIG=""
if [ -d "$OLD_MOD/nfc_toggle/orig" ]; then
  mkdir -p "$STAGE/orig" 2>/dev/null
  if [ -f "$OLD_MOD/nfc_toggle/files.conf" ]; then
    cp -f "$OLD_MOD/nfc_toggle/files.conf" "$STAGE/files.conf" 2>/dev/null
    [ -f "$STAGE/files.conf" ] && OLD_MANIFEST="$STAGE/files.conf"
  fi
  for f in "$OLD_MOD/nfc_toggle/orig"/*; do
    [ -f "$f" ] || continue
    cp -f "$f" "$STAGE/orig/" 2>/dev/null
  done
  if [ -d "$STAGE/orig" ]; then OLD_ORIG="$STAGE/orig"; fi
fi
install_log "old_state: manifest=$([ -n "$OLD_MANIFEST" ] && echo yes || echo no) orig_files=$(ls "$STAGE/orig" 2>/dev/null | wc -l | tr -d ' ')"

# 1. Conflict check: other enabled modules must not overlay libnfc configs
for m in /data/adb/modules/*; do
  [ -d "$m" ] || continue
  mid=$(basename "$m")
  [ "$mid" = "$MOD_ID" ] && continue
  [ -f "$m/module.prop" ] || continue
  [ -f "$m/disable" ] && continue
  [ -f "$m/remove" ] && continue
  conflict=0
  for sub in system vendor odm product system_ext; do
    if [ -d "$m/$sub" ] && find "$m/$sub" -type f -name 'libnfc-*.conf' 2>/dev/null | grep -q .; then
      conflict=1
      break
    fi
  done
  if [ "$conflict" = 1 ]; then
    install_log "conflict: module=$mid modifies libnfc-*.conf"
    die error_conflict "$mid"
  fi
done

# 2. Find CardEmulator package (com.yuanwofei.cardemulator*)
pm_ok=0
rawpkgs=""
if command -v pm >/dev/null 2>&1; then
  rawpkgs=$(pm list packages 2>/dev/null)
  if [ $? -eq 0 ]; then pm_ok=1; fi
fi
pkgs=""
if [ "$pm_ok" = 1 ]; then
  pkgs=$(printf '%s\n' "$rawpkgs" | tr -d '\r' | sed 's/^package://' | grep -E '^com\.yuanwofei\.cardemulator([.]|$)' | sort | tr '\n' ' ')
else
  # recovery/manager without pm: fall back to existing app data directories
  pkgs=$(for d in /data/data/com.yuanwofei.cardemulator* /data/user/0/com.yuanwofei.cardemulator*; do
    [ -d "$d" ] && basename "$d"
  done 2>/dev/null | grep -E '^com\.yuanwofei\.cardemulator([.]|$)' | sort -u | tr '\n' ' ')
fi
APP_PKG=""
for cand in com.yuanwofei.cardemulator.pro com.yuanwofei.cardemulator.free com.yuanwofei.cardemulator; do
  for p in $pkgs; do
    if [ "$p" = "$cand" ]; then APP_PKG="$p"; break; fi
  done
  [ -n "$APP_PKG" ] && break
done
if [ -z "$APP_PKG" ]; then
  for p in $pkgs; do
    APP_PKG="$p"
    break
  done
fi
if [ -z "$APP_PKG" ]; then
  if [ "$pm_ok" = 1 ]; then
    die error_no_pkg
  else
    die error_no_pm
  fi
fi
APP_DATA="/data/data/$APP_PKG"
if [ ! -d "$APP_DATA" ] && [ -d "/data/user/0/$APP_PKG" ]; then
  APP_DATA="/data/user/0/$APP_PKG"
fi
if [ ! -d "$APP_DATA" ]; then
  dd=$(dumpsys package "$APP_PKG" 2>/dev/null | grep -m1 'dataDir=' | sed 's/.*dataDir=\([^ ]*\).*/\1/')
  if [ -n "$dd" ] && [ -d "$dd" ]; then APP_DATA="$dd"; fi
fi
if [ ! -d "$APP_DATA" ]; then
  die error_no_appdata "$APP_PKG" "$APP_DATA"
fi
PREFS="$APP_DATA/shared_prefs/NfcSetting.xml"
DB="$APP_DATA/databases/card_stroe"
PREFS_DIR="${PREFS%/*}"
DB_DIR="${DB%/*}"
say detected_app "$APP_PKG"
install_log "app: pkg=$APP_PKG pm_ok=$pm_ok data=$APP_DATA prefs_dir_exists=$([ -d "$PREFS_DIR" ] && echo yes || echo no) db_dir_exists=$([ -d "$DB_DIR" ] && echo yes || echo no)"

# 3. Discover NFC config files on this device
LIST="$TXN/found.list"
SEEN="$TXN/seen.list"
: > "$LIST"
: > "$SEEN"
for dir in /vendor/etc /odm/etc /system/etc /system/vendor/etc /system_ext/etc /product/etc /vendor/etc/nfc /odm/etc/nfc /system/etc/nfc /system/vendor/etc/nfc /system_ext/etc/nfc /product/etc/nfc; do
  [ -d "$dir" ] || continue
  for f in "$dir"/libnfc-*.conf; do
    [ -f "$f" ] || continue
    live=$(readlink -f "$f" 2>/dev/null)
    [ -n "$live" ] || live="$f"
    [ -f "$live" ] || continue
    case "$live" in
      /vendor/*|/odm/*|/system/*|/system_ext/*|/product/*) ;;
      *) continue ;;
    esac
    if grep -qxF "$live" "$SEEN" 2>/dev/null; then continue; fi
    printf '%s\n' "$live" >> "$SEEN"
    if grep -Eq '^[[:space:]]*(NXP_CORE_CONF|CORE_CONF_PROP|TMS_CORE_CONF|NXP_NFC_PROFILE_EXTN|NXP_CORE_RF_FIELD|NXP_SE_CONF_ESE|NXP_SE_CONF_SIM|NXP_NFC_MERGE_RF_PARAMS|NXP_DEFAULT_SE|DEFAULT_AID_ROUTE|DEFAULT_ROUTE|NXP_PRFD_TECH_SE|DEFAULT_NFCF_ROUTE|DEFAULT_OFFHOST_ROUTE|DEFAULT_SYS_CODE_ROUTE|NXP_CHECK_DEFAULT_PROTO_SE_ID|DEFAULT_MIFARE_CLT_ROUTE|DEFAULT_FELICA_CLT_ROUTE|DEFAULT_ISODEP_ROUTE|DEFAULT_TECH_ABF_ROUTE|DEFAULT_DESFIRE_ROUTE|NFA_DM_START_UP_CFG)[[:space:]]*=' "$live"; then
      printf '%s\n' "$live" >> "$LIST"
    fi
  done
done
sort -u "$LIST" > "$LIST.tmp" 2>/dev/null || cp -f "$LIST" "$LIST.tmp" 2>/dev/null
mv -f "$LIST.tmp" "$LIST" 2>/dev/null
if [ ! -s "$LIST" ]; then
  die error_no_configs
fi
COUNT=$(wc -l < "$LIST" | tr -d ' \r\n')
say detected_configs "$COUNT"
install_log "configs: count=$COUNT list=$(tr '\n' ' ' < "$LIST" 2>/dev/null)"

# 4. Build manifest + orig backups + baseline overlay files inside $TXN (not live yet)
idx=0
while IFS= read -r live; do
  [ -n "$live" ] || continue
  idx=$((idx + 1))
  num=$(printf '%02d' "$idx")
  name=$(basename "$live")
  src=""
  if [ -n "$OLD_MANIFEST" ] && [ -f "$OLD_MANIFEST" ] && [ -n "$OLD_ORIG" ] && [ -d "$OLD_ORIG" ]; then
    oldline=$(awk -F'|' -v p="$live" '$3==p{print $1 " " $2; exit}' "$OLD_MANIFEST")
    if [ -z "$oldline" ]; then
      # Live path may resolve differently between installer environments
      # (e.g. /vendor vs /system/vendor): match by unique config basename.
      oldline=$(awk -F'|' -v n="$name" '$2==n{c++; line=$1 " " $2} END{if(c==1) print line}' "$OLD_MANIFEST")
    fi
    if [ -n "$oldline" ]; then
      oi=${oldline%% *}
      oname=${oldline#* }
      cand="$OLD_ORIG/${oi}_${oname}"
      [ -f "$cand" ] && src="$cand"
    fi
  fi
  if [ -z "$src" ] && [ -n "$OLD_ORIG" ] && [ -d "$OLD_ORIG" ]; then
    case "$live" in
      /vendor/*|/system/vendor/*) prefix=vendor_ ;;
      /odm/*) prefix=odm_ ;;
      *) prefix= ;;
    esac
    cand="$OLD_ORIG/${prefix}${name}"
    [ -f "$cand" ] && src="$cand"
    if [ -z "$src" ]; then
      cand="$OLD_ORIG/$name"
      [ -f "$cand" ] && src="$cand"
    fi
  fi
  [ -z "$src" ] && src="$live"
  if [ ! -f "$src" ]; then
    die error_missing_source "$src"
  fi
  cp -f "$src" "$TXN/orig/${num}_${name}" || die error_backup "$src"
  # Module overlay path: $MOD/system/<mirror> where mirror is the live path relative to root.
  # /system/... must not get a second "system/" prefix (e.g. /system/etc/x -> system/etc/x).
  rel="${live#/}"
  case "$rel" in
    system/*) ;;
    *) rel="system/$rel" ;;
  esac
  ctx=$(ls -Z "$live" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /^u:object_r:/){print $i; exit}}')
  # A reinstall may see live /vendor|/odm through our previous module file whose
  # label was reset to system_file by the root manager. Vendor NFC configs must
  # keep vendor_configs_file so the HAL can read them under SELinux Enforcing.
  case "$live" in
    /vendor/*|/odm/*|/system/vendor/*)
      if [ -z "$ctx" ] || [ "$ctx" = "u:object_r:system_file:s0" ]; then
        ctx="u:object_r:vendor_configs_file:s0"
      fi
      ;;
  esac
  if [ -z "$ctx" ]; then
    case "$live" in
      /system/vendor/*|/vendor/*|/odm/*|/product/*|/system_ext/*) ctx="u:object_r:vendor_configs_file:s0" ;;
      /system/*) ctx="u:object_r:system_file:s0" ;;
      *) ctx="u:object_r:vendor_configs_file:s0" ;;
    esac
  fi
  printf '%s|%s|%s|%s|%s\n' "$num" "$name" "$live" "$rel" "$ctx" >> "$TXN/files.conf"
  install_log "config[$num]: live=$live rel=$rel ctx=$ctx source=$([ "$src" = "$live" ] && echo live || echo old_orig)"
  stage_sys="${rel#system/}"
  mkdir -p "$TXN/system/$(dirname "$stage_sys")" || die error_create_dir "$rel"
  chmod 755 "$TXN/system/$(dirname "$stage_sys")" 2>/dev/null
  cat "$TXN/orig/${num}_${name}" > "$TXN/system/$stage_sys" || die error_baseline "$rel"
  chown 0:0 "$TXN/system/$stage_sys" 2>/dev/null
  chmod 644 "$TXN/system/$stage_sys" 2>/dev/null
  if command -v chcon >/dev/null 2>&1; then
    chcon "$ctx" "$TXN/system/$stage_sys" 2>/dev/null || chcon u:object_r:vendor_configs_file:s0 "$TXN/system/$stage_sys" 2>/dev/null
  fi
  say config_line "$live"
done < "$LIST"

# 5. Write staged runtime config.env
cat > "$TXN/config.env" <<EOF
APP_PKG='$APP_PKG'
APP_DATA='$APP_DATA'
PREFS='$PREFS'
DB='$DB'
PREFS_DIR='$PREFS_DIR'
DB_DIR='$DB_DIR'
EOF
if [ ! -f "$TXN/config.env" ]; then
  die error_config_env "$TXN/config.env"
fi
install_log "staged: files_conf=$(grep -cvE '^[[:space:]]*(#|$)' "$TXN/files.conf" 2>/dev/null) orig=$(ls "$TXN/orig" 2>/dev/null | wc -l | tr -d ' ') active=$(cat "$TXN/active" 2>/dev/null)"

# 6. Commit transaction: swap old paths to rollback, then staged paths into place.
#    Any failure restores the previous module paths before aborting.
mkdir -p "$ROLLBACK" || die error_create_dir "$ROLLBACK"
install_log "commit: start"
commit_failed=0
commit_path "$TOG/orig" "$TXN/orig" "$ROLLBACK/orig" || commit_failed=1
if [ "$commit_failed" = 0 ]; then commit_path "$MODPATH/system" "$TXN/system" "$ROLLBACK/system" || commit_failed=1; fi
if [ "$commit_failed" = 0 ]; then commit_path "$TOG/files.conf" "$TXN/files.conf" "$ROLLBACK/files.conf" || commit_failed=1; fi
if [ "$commit_failed" = 0 ]; then commit_path "$TOG/config.env" "$TXN/config.env" "$ROLLBACK/config.env" || commit_failed=1; fi
if [ "$commit_failed" = 0 ]; then commit_path "$TOG/active" "$TXN/active" "$ROLLBACK/active" || commit_failed=1; fi
if [ "$commit_failed" != 0 ]; then
  install_log "commit: failed, rolling back"
  rollback_if_needed
  die error_commit
fi
install_log "commit: ok"
# From this point the new state is committed; drop old runtime/cache files only now.
rm -rf "$TOG/cards" "$TOG/patched" "$TOG/template" "$TOG/payment.saved" "$TOG/daemon.log" "$TOG/toggle.log" "$TOG/daemon.pid" "$TOG/watcher.pid" "$TOG/.prune.pending" "$TOG/.prune.pending.tmp" "$TOG/payment.guard" "$TOG/payment_guard.pid"
rm -f "$ROLLBACK/committed.list" 2>/dev/null

# 7. Permissions for module scripts and bundled helper binaries
chown -R 0:0 "$TOG" 2>/dev/null
chmod 755 "$TOG" "$TOG/bin" 2>/dev/null
for d in "$TOG"/bin/*; do
  [ -d "$d" ] && chmod 755 "$d" 2>/dev/null
done
chmod 755 "$TOG/toggle.sh" "$TOG/daemon.sh" "$TOG/gen_card.sh" "$TOG/event.sh" "$TOG/event_prune.sh" "$TOG/lib.sh" "$TOG/payment_guard.sh" 2>/dev/null
chmod 755 "$TOG"/bin/*/busybox 2>/dev/null
chmod 644 "$TOG/patch_conf.awk" "$TOG/config.env" "$TOG/files.conf" "$TOG"/orig/* "$TOG/bin/README.txt" "$TOG/bin/COPYING.GPL-2.0" 2>/dev/null
if command -v chcon >/dev/null 2>&1; then
  chcon -R u:object_r:system_file:s0 "$TOG" 2>/dev/null
fi

if [ ! -d "$PREFS_DIR" ] || [ ! -d "$DB_DIR" ]; then
  say note_data_missing
fi
say install_done
install_log "done: version=$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null | tr -d '\r' | head -n 1) configs=${COUNT:-0} debug_hint='toggle.sh debug on|off, toggle.sh diag'"
tail -n 500 "$INSTALL_LOG_FALLBACK" > "$TOG/install.log" 2>/dev/null
chown 0:0 "$TOG/install.log" 2>/dev/null
chmod 644 "$TOG/install.log" 2>/dev/null
cleanup_tmp
# NOTE: customize.sh is SOURCED by Magisk/APatch/KernelSU installers; do not call
# `exit` here or the installer will skip update marker / permissions / Done steps.
:
