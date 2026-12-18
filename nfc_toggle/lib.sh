#!/system/bin/sh
# Shared functions for NFC_Card_Emulator (sourced, not executed standalone)
umask 022
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
if [ -f "$TOG/config.env" ]; then
  . "$TOG/config.env"
fi
# safe fallback (should normally be provided by config.env generated at install)
APP_PKG=${APP_PKG:-com.yuanwofei.cardemulator.pro}
APP_DATA=${APP_DATA:-/data/data/$APP_PKG}
PREFS=${PREFS:-$APP_DATA/shared_prefs/NfcSetting.xml}
DB=${DB:-$APP_DATA/databases/card_stroe}
PREFS_DIR=${PREFS_DIR:-${PREFS%/*}}
DB_DIR=${DB_DIR:-${DB%/*}}
CARD_RE='^([0-9A-F]{2}:){3}[0-9A-F]{2}$|^([0-9A-F]{2}:){6}[0-9A-F]{2}$|^([0-9A-F]{2}:){9}[0-9A-F]{2}$'
CARD_RE_ANY='^([0-9A-Fa-f]{2}:){3}[0-9A-Fa-f]{2}$|^([0-9A-Fa-f]{2}:){6}[0-9A-Fa-f]{2}$|^([0-9A-Fa-f]{2}:){9}[0-9A-Fa-f]{2}$'

# Detect the bundled static BusyBox for this ABI. It gives deterministic awk/stat/strings/
# inotifyd behaviour across old and new Android versions. If it cannot run, fall back to
# system tools (all call sites still work on Android toolbox/toybox in that case).
detect_bb() {
  BB=""
  bb_abi=$(getprop ro.product.cpu.abi 2>/dev/null)
  [ -n "$bb_abi" ] || bb_abi=$(uname -m 2>/dev/null)
  bb_dir=""
  case "$bb_abi" in
    arm64*|aarch64*) bb_dir=aarch64 ;;
    armeabi*|armv7*|armv8l*) bb_dir=armv7 ;;
    x86_64) bb_dir=x86_64 ;;
    i386|i686|x86) bb_dir=x86 ;;
  esac
  if [ -n "$bb_dir" ]; then
    bb_cand="$TOG/bin/$bb_dir/busybox"
    if [ -x "$bb_cand" ] && "$bb_cand" true >/dev/null 2>&1; then
      BB="$bb_cand"
      return 0
    fi
  fi
  for bb_cand in "$TOG"/bin/*/busybox; do
    [ -x "$bb_cand" ] || continue
    if "$bb_cand" true >/dev/null 2>&1; then
      BB="$bb_cand"
      return 0
    fi
  done
  return 0
}
detect_bb

if [ -n "$BB" ]; then
  AWK="$BB awk"
  PATCH_AWK="$BB awk"
  STRINGS="$BB strings"
  STAT_CMD="$BB stat"
  SORT_CMD="$BB sort"
else
  if command -v awk >/dev/null 2>&1; then
    AWK=awk
  elif command -v busybox >/dev/null 2>&1; then
    AWK="busybox awk"
  else
    AWK=awk
  fi
  PATCH_AWK="$AWK"
  if command -v busybox >/dev/null 2>&1 && busybox --list 2>/dev/null | grep -qx awk; then
    PATCH_AWK="busybox awk"
  fi
  STRINGS=strings
  STAT_CMD=stat
  SORT_CMD=sort
fi

uptime_ticks() {
  $AWK '{printf "%d", $1*100}' /proc/uptime 2>/dev/null
}

normalize_card() {
  printf '%s' "$1" | tr 'a-f' 'A-F' | tr -d ' \r\n'
}

valid_card() {
  printf '%s' "$1" | grep -Eq "$CARD_RE"
}

mask_card() {
  printf '%s' "$1" | $AWK -F: '{n=NF; o=""; for(i=1;i<=n;i++){v=(i==1||i==n)?$i:"**"; o=o (i>1?":":"") v}; printf "%s", o}'
}

trim_log() {
  _tl_file="$1"
  [ -f "$_tl_file" ] || return 0
  _tl_lines=$(wc -l < "$_tl_file" 2>/dev/null | tr -d ' \r\n')
  if [ -n "$_tl_lines" ] && [ "$_tl_lines" -gt 2000 ]; then
    tail -n 500 "$_tl_file" > "$_tl_file.tmp" && cat "$_tl_file.tmp" > "$_tl_file"
    rm -f "$_tl_file.tmp"
  fi
}

log_toggle() {
  f="$TOG/toggle.log"
  echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$f"
  trim_log "$f"
}

log_daemon() {
  f="$TOG/daemon.log"
  echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$f"
  trim_log "$f"
}

# Optional verbose trace (off by default: zero work/IO while disabled).
# Enabled by marker file "$TOG/debug" via: toggle.sh debug on
# or per-process env NFC_DEBUG=1.
DEBUG_FLAG="$TOG/debug"
DEBUG_LOG="$TOG/debug.log"
debug_enabled() {
  [ "${NFC_DEBUG:-0}" = "1" ] || [ -f "$DEBUG_FLAG" ]
}
log_debug() {
  debug_enabled || return 0
  echo "$(date '+%Y-%m-%d %H:%M:%S') pid=$$ $1" >> "$DEBUG_LOG"
  trim_log "$DEBUG_LOG"
}

# Mask any full colon-separated 4/7/10-byte card UID-looking sequences in a text stream.
mask_uids_stream() {
  $AWK '
    function masku(u,  a,n,i,o,v) {
      n=split(u,a,":"); o="";
      for(i=1;i<=n;i++){ v=(i==1||i==n)?toupper(a[i]):"**"; o=o (i>1?":":"") v }
      return o
    }
    {
      s=$0; out="";
      while (match(s, /[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]/)) {
        pre=substr(s,1,RSTART-1);
        u=substr(s,RSTART,RLENGTH);
        rest=substr(s,RSTART+RLENGTH);
        while (rest ~ /^:[0-9A-Fa-f][0-9A-Fa-f]/) { u=u substr(rest,1,3); rest=substr(rest,4) }
        out=out pre masku(u);
        s=rest;
      }
      print out s;
    }'
}

# Content comparison helpers used by diagnostics / debug tracing.
# Only equality/markers are reported; file contents (and UIDs inside) are never printed.
file_sum() {
  if [ -n "$BB" ] && "$BB" sha256sum "$1" >/dev/null 2>&1; then
    "$BB" sha256sum "$1" 2>/dev/null | $AWK '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" 2>/dev/null | $AWK '{print $1}'
  elif command -v md5sum >/dev/null 2>&1; then
    md5sum "$1" 2>/dev/null | $AWK '{print $1}'
  else
    cksum "$1" 2>/dev/null | $AWK '{print $1 ":" $2}'
  fi
}

same_file() {
  [ -f "$1" ] && [ -f "$2" ] || return 1
  _sf_a=$(file_sum "$1")
  _sf_b=$(file_sum "$2")
  [ -n "$_sf_a" ] && [ "$_sf_a" = "$_sf_b" ]
}

file_patched() {
  [ -f "$1" ] || return 1
  grep -Eq '33[,:]0[047A][,:]' "$1" 2>/dev/null
}

# overwrite file in place (keeps inode and bind mount)
apply_file() {
  src="$1"
  dst="$2"
  ctx="$3"
  [ -f "$src" ] || { log_debug "[apply_file] missing src=$src"; return 1; }
  mkdir -p "${dst%/*}" || { log_debug "[apply_file] mkdir failed dst=$dst"; return 1; }
  cat "$src" > "$dst" || { log_debug "[apply_file] write failed dst=$dst"; return 1; }
  chown 0:0 "$dst" 2>/dev/null
  chmod 644 "$dst" 2>/dev/null
  if command -v chcon >/dev/null 2>&1; then
    if [ -n "$ctx" ]; then
      chcon "$ctx" "$dst" 2>/dev/null || chcon u:object_r:vendor_configs_file:s0 "$dst" 2>/dev/null
    else
      chcon u:object_r:vendor_configs_file:s0 "$dst" 2>/dev/null
    fi
  fi
  return 0
}

# apply a manifest directory (orig or cards/<uid>) according to files.conf
apply_manifest_dir() {
  dir="$1"
  [ -f "$TOG/files.conf" ] || { log_debug "[apply_manifest_dir] files.conf missing"; return 1; }
  rc=0
  applied=0
  case "$dir" in
    cards/*) _aml_log="cards/$(mask_card "$(printf '%s' "${dir#cards/}" | tr '_' ':')")" ;;
    *) _aml_log="$dir" ;;
  esac
  log_debug "[apply_manifest_dir] begin dir=$_aml_log"
  while IFS='|' read -r idx name live rel ctx; do
    case "$idx" in ''|\#*) continue ;; esac
    if ! apply_file "$TOG/$dir/${idx}_${name}" "$MOD/$rel" "$ctx"; then
      log_debug "[apply_manifest_dir] failed idx=$idx name=$name rel=$rel"
      rc=1
      break
    fi
    applied=$((applied + 1))
  done < "$TOG/files.conf"
  [ "$applied" -gt 0 ] || rc=1
  if debug_enabled; then
    _aml_n=0
    _aml_live_eq=0
    _aml_live_orig=0
    _aml_live_patch=0
    _aml_overlay_patch=0
    while IFS='|' read -r idx name live rel ctx; do
      case "$idx" in ''|\#*) continue ;; esac
      _aml_n=$((_aml_n + 1))
      _aml_applied="$TOG/$dir/${idx}_${name}"
      _aml_ov="$MOD/$rel"
      _aml_orig="$TOG/orig/${idx}_${name}"
      _aml_le=no
      if same_file "$live" "$_aml_applied"; then _aml_le=yes; _aml_live_eq=$((_aml_live_eq + 1)); fi
      _aml_lo=no
      if same_file "$live" "$_aml_orig"; then _aml_lo=yes; _aml_live_orig=$((_aml_live_orig + 1)); fi
      _aml_lp=no
      if file_patched "$live"; then _aml_lp=yes; _aml_live_patch=$((_aml_live_patch + 1)); fi
      _aml_op=no
      if file_patched "$_aml_ov"; then _aml_op=yes; _aml_overlay_patch=$((_aml_overlay_patch + 1)); fi
      log_debug "[overlay] idx=$idx live_matches_applied=$_aml_le live_matches_orig=$_aml_lo live_patched=$_aml_lp overlay_patched=$_aml_op"
    done < "$TOG/files.conf"
    case "$dir" in
      cards/*) _aml_kind=cards ;;
      orig) _aml_kind=orig ;;
      *) _aml_kind=other ;;
    esac
    log_debug "[apply_manifest_dir] overlay_check dir=$_aml_kind files=$_aml_n live_matches_applied=$_aml_live_eq/$_aml_n live_matches_orig=$_aml_live_orig/$_aml_n live_patched=$_aml_live_patch/$_aml_n overlay_patched=$_aml_overlay_patch/$_aml_n"
  fi
  log_debug "[apply_manifest_dir] end dir=$_aml_log applied=$applied rc=$rc"
  return $rc
}

# Find NFC service/HAL processes on any device (com.android.nfc + vendor HALs).
# Deliberately narrow: other apps whose name merely contains "nfc" (e.g. wallet) must not match.
is_nfc_proc() {
  nfcn="$1"
  nfca="$2"
  nfc0="${nfca%% *}"
  nfc0="${nfc0##*/}"
  nfcn="${nfcn##*/}"
  for nfc_name in "$nfcn" "$nfc0"; do
    [ -n "$nfc_name" ] || continue
    case "$nfc_name" in
      com.android.nfc|com.android.nfc:*) return 0 ;;
    esac
    case "$nfc_name" in
      com.*) continue ;;
    esac
    case "$nfc_name" in
      android.hardware.*nfc*|android.hardware.*NFC*) return 0 ;;
      vendor.*nfc*|vendor.*NFC*) return 0 ;;
      nfc_*|*_nfc|*nfc_hal*|*nfcinxt*|*nxpnfc*|*nfc_nci*|*nfc-service*|*nfc_service*|*nfc@*) return 0 ;;
    esac
  done
  return 1
}

nfc_pids() {
  psraw=""
  if [ -n "$BB" ]; then
    psraw=$("$BB" ps -A -o pid,comm,args 2>/dev/null)
  fi
  if [ -z "$psraw" ]; then
    psraw=$(ps -A -o PID,NAME,ARGS 2>/dev/null)
    case "$psraw" in *PID*) ;; *) psraw="" ;; esac
  fi
  [ -n "$psraw" ] || return 0
  printf '%s\n' "$psraw" | while read -r pspid psname psargs; do
    case "$pspid" in ''|*[!0-9]*) continue ;; esac
    if is_nfc_proc "$psname" "$psargs"; then echo "$pspid"; fi
  done
}

restart_nfc() {
  rn_pids=$(nfc_pids)
  log_debug "[restart_nfc] pids=$(printf '%s' "$rn_pids" | tr '\n' ' ')"
  if [ -n "$rn_pids" ]; then
    for rn_pid in $rn_pids; do
      [ "$rn_pid" = "$$" ] && continue
      kill -9 "$rn_pid" 2>/dev/null
    done
    return 0
  fi
  # fallback for environments where process table parsing is unavailable
  if command -v pkill >/dev/null 2>&1; then
    pkill -9 -f 'android[.]hardware[.]nqnfc-service[.]nxp' 2>/dev/null
    pkill -9 -f 'android[.]hardware[.]nfc-service-tms' 2>/dev/null
  fi
  if command -v killall >/dev/null 2>&1; then
    killall -9 com.android.nfc 2>/dev/null
  fi
  return 0
}

app_saved_payment() {
  [ -r "$PREFS" ] || return 0
  sed -n 's/.*<string name="nfc_payment_default_component">\([^<]*\)<.*/\1/p' "$PREFS" 2>/dev/null | head -n 1
}

valid_payment_component() {
  comp="$1"
  case "$comp" in ''|null) return 1 ;; esac
  case "$comp" in */*) ;; *) return 1 ;; esac
  pkg=${comp%%/*}
  [ -n "$pkg" ] || return 1
  case "$pkg" in
    com.yuanwofei.cardemulator|com.yuanwofei.cardemulator.*) return 1 ;;
  esac
  [ "$pkg" != "$APP_PKG" ] || return 1
  if command -v pm >/dev/null 2>&1; then
    pm path "$pkg" >/dev/null 2>&1 || return 1
  fi
  return 0
}

# Remember whatever wallet was default before the app switches it to its own CardService
remember_payment() {
  cur=$(settings get secure nfc_payment_default_component 2>/dev/null | tr -d '\r')
  log_debug "[remember_payment] current=$cur"
  if valid_payment_component "$cur"; then
    printf '%s\n' "$cur" > "$TOG/payment.saved"
    log_toggle "remembered current default payment wallet"
    log_debug "[remember_payment] saved current=$cur"
    return 0
  fi
  if [ ! -s "$TOG/payment.saved" ]; then
    appv=$(app_saved_payment)
    log_debug "[remember_payment] current invalid; app_saved=$appv"
    if valid_payment_component "$appv"; then
      printf '%s\n' "$appv" > "$TOG/payment.saved"
      log_toggle "remembered app-saved default payment wallet"
      log_debug "[remember_payment] saved app_saved=$appv"
    fi
  fi
  return 0
}

open_payment_chooser() {
  if command -v am >/dev/null 2>&1; then
    am start -a android.settings.NFC_PAYMENT_SETTINGS >/dev/null 2>&1 && return 0
    am start -a android.settings.NFC_SETTINGS >/dev/null 2>&1 && return 0
  fi
  return 1
}

# Restore the wallet that was default before emulation; fallback to the app's saved value;
# if the saved wallet app was uninstalled, open the system payment method chooser.
restore_payment() {
  target=""
  if [ -s "$TOG/payment.saved" ]; then
    saved=$(head -n 1 "$TOG/payment.saved" 2>/dev/null | tr -d '\r')
    log_debug "[restore_payment] saved=$saved"
    if valid_payment_component "$saved"; then
      target="$saved"
    fi
  fi
  if [ -z "$target" ]; then
    appv=$(app_saved_payment)
    log_debug "[restore_payment] saved invalid/missing; app_saved=$appv"
    if valid_payment_component "$appv"; then
      target="$appv"
      log_toggle "remembered wallet unavailable, using app-saved fallback"
    fi
  fi
  if [ -n "$target" ]; then
    cur=$(settings get secure nfc_payment_default_component 2>/dev/null | tr -d '\r')
    log_debug "[restore_payment] target=$target current=$cur"
    if [ "$cur" != "$target" ]; then
      settings put secure nfc_payment_default_component "$target" >/dev/null 2>&1
    fi
    log_toggle "default payment wallet restored"
    # Guard against the app finishing its ON root command a few seconds late and
    # writing its own CardService after we already restored the wallet.
    printf '%s\n' "$target" > "$TOG/payment.guard"
    gpid=$(cat "$TOG/payment_guard.pid" 2>/dev/null)
    if [ -z "$gpid" ] || [ ! -d "/proc/$gpid" ] || ! tr '\0' ' ' < "/proc/$gpid/cmdline" 2>/dev/null | grep -q 'payment_guard\.sh'; then
      sh "$TOG/payment_guard.sh" </dev/null >/dev/null 2>&1 &
      echo $! > "$TOG/payment_guard.pid"
      log_debug "[restore_payment] guard started pid=$!"
    fi
  else
    log_toggle "saved default payment wallet unavailable, opening payment method chooser"
    log_debug "[restore_payment] no target; opening chooser"
    open_payment_chooser
  fi
  rm -f "$TOG/payment.saved"
  return 0
}

ensure_card() {
  card="$1"
  cdir="cards/$(printf '%s' "$card" | tr ':' '_')"
  was_new=0
  [ -d "$TOG/$cdir" ] || was_new=1
  log_debug "[ensure_card] card=$(mask_card "$card") was_new=$was_new"
  if ! sh "$TOG/gen_card.sh" "$card" >/dev/null 2>&1; then
    log_debug "[ensure_card] gen_card failed card=$(mask_card "$card")"
    return 1
  fi
  if [ "$was_new" = 1 ]; then
    log_toggle "generated configs for $(mask_card "$card")"
  fi
  return 0
}

# apply configs + update active state, NO NFC restart (caller decides how to restart)
apply_on() {
  card=$(normalize_card "$1")
  if ! valid_card "$card"; then
    log_toggle "ON rejected: bad card id"
    log_debug "[apply_on] rejected bad card id"
    return 1
  fi
  log_debug "[apply_on] begin card=$(mask_card "$card")"
  remember_payment
  if ! ensure_card "$card"; then
    log_toggle "ON rejected: cannot generate configs for $(mask_card "$card")"
    return 2
  fi
  cdir="cards/$(printf '%s' "$card" | tr ':' '_')"
  if ! apply_manifest_dir "$cdir"; then
    log_toggle "ON failed: cannot apply configs for $(mask_card "$card")"
    return 1
  fi
  APPLY_TICKS=$(uptime_ticks)
  printf 'on:%s\n' "$card" > "$TOG/active"
  log_toggle "ON card=$(mask_card "$card") (patched UID)"
  log_debug "[apply_on] done card=$(mask_card "$card") ticks=$APPLY_TICKS"
  return 0
}

apply_off() {
  log_debug "[apply_off] begin"
  if ! apply_manifest_dir orig; then
    log_toggle "OFF failed: cannot apply original configs"
    return 1
  fi
  APPLY_TICKS=$(uptime_ticks)
  restore_payment
  printf 'off\n' > "$TOG/active"
  log_toggle "OFF (stock configs, payment component restored)"
  log_debug "[apply_off] done ticks=$APPLY_TICKS"
  return 0
}

# remove cached card dirs for cards that no longer exist in the app database;
# if the currently active card was removed/edited, restore stock configs.
prune_cards() {
  if [ ! -r "$DB" ] && [ ! -r "${DB}-wal" ]; then return 0; fi
  ids=$(
    {
      [ -r "$DB" ] && $STRINGS "$DB" 2>/dev/null
      [ -r "${DB}-wal" ] && $STRINGS "${DB}-wal" 2>/dev/null
    } | grep -E "$CARD_RE_ANY" | tr 'a-f' 'A-F' | $SORT_CMD -u
  )
  [ -n "$ids" ] || return 0
  active_state=$(cat "$TOG/active" 2>/dev/null)
  active_removed=0
  case "$active_state" in
    on:*)
      acid=${active_state#on:}
      if ! printf '%s\n' "$ids" | grep -qx "$acid"; then
        log_daemon "active card $(mask_card "$acid") missing in app database (removed/edited) -> restoring stock"
        if apply_off; then
          restart_nfc
          log_daemon "NFC restarted (active card gone)"
          active_removed=1
          active_state=off
        fi
      fi
      ;;
  esac
  for d in "$TOG/cards"/*; do
    [ -d "$d" ] || continue
    name=${d##*/}
    cid=$(printf '%s' "$name" | tr '_' ':')
    if [ "$active_removed" = 0 ]; then
      case "$active_state" in
        on:*) [ "$active_state" = "on:$cid" ] && continue ;;
      esac
    fi
    if ! printf '%s\n' "$ids" | grep -qx "$cid"; then
      rm -rf "$d"
      log_daemon "pruned cache $(mask_card "$cid") (card removed)"
    fi
  done
  return 0
}

proc_start_ticks() {
  [ -n "$1" ] && [ -r "/proc/$1/stat" ] || return 1
  $AWK '{sub(/^.*\) /,""); print $20}' "/proc/$1/stat" 2>/dev/null
}

# returns all (no old NFC processes left), changed (some new and some old), none (all old)
restart_state() {
  rs_ticks="$1"
  rs_all=1
  rs_changed=0
  for rs_pid in $(nfc_pids); do
    rs_st=$(proc_start_ticks "$rs_pid")
    [ -n "$rs_st" ] || continue
    if [ "$rs_st" -ge "$rs_ticks" ]; then
      rs_changed=1
    else
      rs_all=0
    fi
  done
  if [ "$rs_all" = 1 ]; then
    echo all
  elif [ "$rs_changed" = 1 ]; then
    echo changed
  else
    echo none
  fi
}

# After applying configs: the app itself kills/restarts NFC processes right after
# writing prefs; wait for that to finish so HAL reloads new configs with no extra kill.
# If no app kill happens within 2s (manual/synthetic change), restart NFC ourselves.
coordinate_nfc_restart() {
  cs_ticks="$1"
  if [ -z "$cs_ticks" ]; then
    restart_nfc
    log_daemon "NFC restarted by daemon (no apply ticks)"
    return 0
  fi
  cs_start=$(uptime_ticks)
  cs_saw=0
  while :; do
    cs_st=$(restart_state "$cs_ticks")
    if [ "$cs_st" = all ]; then
      log_daemon "NFC reloaded by app"
      return 0
    fi
    [ "$cs_st" = changed ] && cs_saw=1
    cs_now=$(uptime_ticks)
    cs_age=$((cs_now - cs_start))
    if [ "$cs_saw" = 0 ] && [ "$cs_age" -ge 200 ]; then
      break
    fi
    if [ "$cs_age" -ge 650 ]; then
      break
    fi
    sleep 1
  done
  log_debug "[coordinate_nfc_restart] no app reload in time (saw=$cs_saw ticks=$cs_ticks)"
  restart_nfc
  log_daemon "NFC restarted by daemon"
  return 0
}

# Read prefs, compare with active state, apply and coordinate NFC restart.
reconcile_state() {
  xml=$(cat "$PREFS" 2>/dev/null)
  [ -n "$xml" ] || { log_debug "[reconcile_state] prefs unreadable/empty"; return 0; }
  case "$xml" in *'<map'*) ;; *) log_debug "[reconcile_state] prefs not xml map"; return 0 ;; esac
  restored=true
  rv=$(printf '%s\n' "$xml" | sed -n 's/.*name="IS_RESTORED"[^>]*value="\([^"]*\)".*/\1/p' | head -n 1)
  case "$rv" in false) restored=false ;; esac
  card=$(printf '%s\n' "$xml" | sed -n 's/.*<string name="card_id">\([^<]*\)<.*/\1/p' | head -n 1)
  card=$(normalize_card "$card")
  desired=off
  if [ "$restored" = false ] && valid_card "$card"; then
    desired="on:$card"
  fi
  cur=$(cat "$TOG/active" 2>/dev/null)
  case "$cur" in
    on:*) _cur_log="on:$(mask_card "${cur#on:}")" ;;
    *) _cur_log="${cur:-unknown}" ;;
  esac
  if [ "$desired" = "$cur" ]; then
    log_debug "[reconcile_state] no change current=$_cur_log"
    return 0
  fi
  case "$desired" in
    on:*) dcard=${desired#on:}; dlog="on:$(mask_card "$dcard")" ;;
    *) dlog=off ;;
  esac
  log_daemon "desired $dlog (restored=$restored card=$(mask_card "$card")) apply"
  log_debug "[reconcile_state] current=$_cur_log desired=$dlog restored_raw=$rv"
  case "$desired" in
    on:*)
      dcard=${desired#on:}
      apply_on "$dcard"
      ;;
    *)
      apply_off
      ;;
  esac
  rc=$?
  if [ "$rc" -ne 0 ]; then
    log_daemon "apply $dlog failed (rc=$rc)"
    log_debug "[reconcile_state] apply failed rc=$rc desired=$dlog"
    return 1
  fi
  coordinate_nfc_restart "$APPLY_TICKS"
  return 0
}
