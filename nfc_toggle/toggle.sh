#!/system/bin/sh
# NFC Card Emulator Helper: switch NFC config overlay on/off without reboot
# usage:
#   toggle.sh on <CARD_ID>      - apply patched configs for card
#   toggle.sh off               - apply stock configs + restore default payment component
#   toggle.sh status            - show current state
#   toggle.sh debug on|off|status - verbose debug.log tracing (off by default)
#   toggle.sh diag [path]       - collect sanitized diagnostic report for 4PDA
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"

usage() {
  echo "usage: $0 on <CARD_ID> | off | status | debug on|off|status | diag [output_file]"
}

do_debug() {
  case "$1" in
    on)
      : > "$TOG/debug"
      chmod 644 "$TOG/debug" 2>/dev/null
      log_toggle "debug logging enabled"
      echo "debug=on log=$TOG/debug.log"
      ;;
    off)
      rm -f "$TOG/debug"
      echo "debug=off"
      ;;
    status)
      if debug_enabled; then echo "debug=on"; else echo "debug=off"; fi
      ;;
    *)
      usage
      exit 2
      ;;
  esac
}

diag_section() {
  echo
  echo "===== $1 ====="
}

do_diag() {
  ts=$(date '+%Y%m%d-%H%M%S')
  out="$1"
  if [ -z "$out" ]; then
    out="/sdcard/Download/NFC_Card_Emulator_diag_${ts}.txt"
  fi
  tmp="/data/local/tmp/NFC_Card_Emulator_diag_tmp.$$"
  if ! { echo "NFC Card Emulator Helper diagnostic report" > "$tmp"; } 2>/dev/null; then
    tmp="$out"
    mkdir -p "${out%/*}" 2>/dev/null
  fi
  {
    echo "NFC Card Emulator Helper diagnostic report"
    echo "generated=$(date '+%Y-%m-%d %H:%M:%S %z')"
    echo "module_version=$(sed -n 's/^version=//p' "$MOD/module.prop" 2>/dev/null | tr -d '\r' | head -n 1)"
  } > "$tmp" 2>/dev/null

  diag_section "status" >> "$tmp"
  {
    state=$(cat "$TOG/active" 2>/dev/null)
    [ -z "$state" ] && state="unknown"
    case "$state" in
      on:*) state="on:$(mask_card "${state#on:}")" ;;
    esac
    echo "state=$state"
    echo "payment=$(settings get secure nfc_payment_default_component 2>/dev/null)"
    echo "app_pkg=$APP_PKG"
    echo "configs=$(grep -cvE '^[[:space:]]*(#|$)' "$TOG/files.conf" 2>/dev/null)"
    echo "orig_files=$(ls "$TOG/orig" 2>/dev/null | wc -l | tr -d ' ')"
    echo "cards=$(for d in "$TOG/cards"/*; do [ -d "$d" ] || continue; c=$(basename "$d" | tr '_' ':'); mask_card "$c"; done | tr '\n' ' ')"
    if debug_enabled; then echo "debug=on"; else echo "debug=off"; fi
  } >> "$tmp" 2>&1

  diag_section "device" >> "$tmp"
  {
    echo "model=$(getprop ro.product.model) device=$(getprop ro.product.device) manufacturer=$(getprop ro.product.manufacturer)"
    echo "android=$(getprop ro.build.version.release) sdk=$(getprop ro.build.version.sdk) abi=$(getprop ro.product.cpu.abi) build=$(getprop ro.build.display.id)"
    echo "selinux=$(getenforce 2>/dev/null) kernel=$(uname -r 2>/dev/null)"
    echo "boot_completed=$(getprop sys.boot_completed) ce_available=$(getprop sys.user.0.ce_available)"
    echo "uptime=$(cat /proc/uptime 2>/dev/null | awk '{print $1}')"
    echo "root_dirs:"
    for d in /data/adb/ap /data/adb/magisk /data/adb/ksu; do
      [ -d "$d" ] && echo "  $d"
    done
    if command -v magisk >/dev/null 2>&1; then
      echo "magisk_version=$(magisk -v 2>/dev/null | head -n 1)"
    fi
    echo "module_files:"
    ls -lZ "$TOG" 2>/dev/null | head -n 40
    echo "config_env:"
    cat "$TOG/config.env" 2>/dev/null
    echo "files_conf:"
    cat "$TOG/files.conf" 2>/dev/null
  } >> "$tmp" 2>&1

  diag_section "modules" >> "$tmp"
  {
    for m in /data/adb/modules/*; do
      [ -d "$m" ] || continue
      id=$(sed -n 's/^id=//p' "$m/module.prop" 2>/dev/null | head -n 1)
      name=$(sed -n 's/^name=//p' "$m/module.prop" 2>/dev/null | head -n 1)
      ver=$(sed -n 's/^version=//p' "$m/module.prop" 2>/dev/null | head -n 1)
      flags=""
      [ -e "$m/disable" ] && flags="$flags disable"
      [ -e "$m/remove" ] && flags="$flags remove"
      [ -e "$m/update" ] && flags="$flags update"
      echo "${id:-$(basename "$m")}|$name|$ver|${flags# }"
    done
  } >> "$tmp" 2>&1

  diag_section "processes" >> "$tmp"
  {
    echo "daemon_pid=$(cat "$TOG/daemon.pid" 2>/dev/null)"
    echo "watcher_pid=$(cat "$TOG/watcher.pid" 2>/dev/null)"
    echo "guard_pid=$(cat "$TOG/payment_guard.pid" 2>/dev/null)"
    ps -A -o PID,NAME,ARGS 2>/dev/null | grep -Ei 'daemon\.sh|inotifyd|payment_guard|com\.android\.nfc|android\.hardware.*nfc|vendor.*nfc|nfc@' | grep -v grep
  } >> "$tmp" 2>&1

  diag_section "logs" >> "$tmp"
  {
    for pair in "install.log:$TOG/install.log" "install_fallback:/data/local/tmp/NFC_Card_Emulator_install.log" "daemon.log:$TOG/daemon.log" "toggle.log:$TOG/toggle.log" "debug.log:$TOG/debug.log"; do
      label=${pair%%:*}
      path=${pair#*:}
      echo "--- $label ($path) ---"
      if [ -f "$path" ]; then tail -n 300 "$path" 2>/dev/null; else echo "(absent)"; fi
    done
  } >> "$tmp" 2>&1

  diag_section "logcat_filtered_last_300" >> "$tmp"
  {
    if command -v logcat >/dev/null 2>&1; then
      logcat -d -v threadtime -t 800 2>/dev/null | grep -iE 'nfc|cardemulator|yuanwofei|libnfc|FATAL EXCEPTION' | tail -n 300
    else
      echo "(logcat unavailable)"
    fi
  } >> "$tmp" 2>&1

  # Final sanitation: mask full colon-separated card UIDs in the whole report.
  if [ "$tmp" != "$out" ]; then
    if ! mask_uids_stream < "$tmp" > "$out" 2>/dev/null; then
      out="/data/local/tmp/NFC_Card_Emulator_diag_${ts}.txt"
      cp -f "$tmp" "$out" 2>/dev/null
      chmod 644 "$out" 2>/dev/null
    fi
    rm -f "$tmp" 2>/dev/null
  else
    cp -f "$out" "$out.san" 2>/dev/null && mask_uids_stream < "$out.san" > "$out" 2>/dev/null
    rm -f "$out.san" 2>/dev/null
  fi
  chmod 644 "$out" 2>/dev/null
  echo "diag=$out"
  echo "size=$(wc -c < "$out" 2>/dev/null | tr -d ' ')"
}

case "$1" in
  on)
    card=$(normalize_card "$2")
    if ! valid_card "$card"; then
      log_toggle "ON rejected: bad card id"
      log_debug "[toggle] on rejected: bad card id"
      echo fail
      exit 1
    fi
    if apply_on "$card"; then
      restart_nfc
      log_toggle "NFC restarted"
      echo "on:$card"
    else
      rc=$?
      echo fail
      exit "$rc"
    fi
    ;;
  off)
    if apply_off; then
      restart_nfc
      log_toggle "NFC restarted"
      echo off
    else
      rc=$?
      echo fail
      exit "$rc"
    fi
    ;;
  status)
    state=$(cat "$TOG/active" 2>/dev/null)
    [ -z "$state" ] && state="unknown"
    echo "state=$state"
    echo "payment=$(settings get secure nfc_payment_default_component 2>/dev/null)"
    echo "app_pkg=$APP_PKG"
    echo "configs=$(grep -cvE '^[[:space:]]*(#|$)' "$TOG/files.conf" 2>/dev/null)"
    echo "cards=$(ls "$TOG/cards" 2>/dev/null | tr '\n' ' ')"
    ;;
  debug)
    do_debug "$2"
    ;;
  diag)
    do_diag "$2"
    ;;
  *)
    usage
    exit 2
    ;;
esac
exit 0
