#!/system/bin/sh
# NFC_Card_Emulator helper daemon: event-driven (inotifyd/toybox/busybox) with
# adaptive polling fallback and watcher watchdog. Idle cost: supervisor blocks in
# wait(), watcher blocks in inotify read(); no periodic polling while watcher works.
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"

if [ ! -f "$TOG/config.env" ]; then
  echo "ERROR: $TOG/config.env is missing; reinstall the module" >&2
  exit 1
fi

watcher_pid=""

cleanup_daemon() {
  if [ -n "$watcher_pid" ]; then
    kill "$watcher_pid" 2>/dev/null
    watcher_pid=""
  fi
  rm -f "$TOG/watcher.pid"
  if [ "$(cat "$TOG/daemon.pid" 2>/dev/null)" = "$$" ]; then
    rm -f "$TOG/daemon.pid"
  fi
}

# single instance (cmdline may be daemon.sh or inotifyd from an older version)
if [ -f "$TOG/daemon.pid" ]; then
  oldpid=$(cat "$TOG/daemon.pid" 2>/dev/null)
  if [ -n "$oldpid" ] && [ "$oldpid" != "$$" ] && [ -d "/proc/$oldpid" ] && tr '\0' ' ' < "/proc/$oldpid/cmdline" 2>/dev/null | grep -qE 'nfc_toggle/daemon\.sh|nfc_toggle/event\.sh|inotifyd .*nfc_toggle'; then
    exit 0
  fi
fi
echo $$ > "$TOG/daemon.pid"
_root_dirs=""
for _rd in /data/adb/ap /data/adb/magisk /data/adb/ksu; do
  [ -d "$_rd" ] && _root_dirs="$_root_dirs $_rd"
done
_root_dirs=${_root_dirs# }
_mm_id=none
if [ -f /data/adb/metamodule/module.prop ]; then
  _mm_id=$(sed -n 's/^id=//p' /data/adb/metamodule/module.prop 2>/dev/null | tr -d '\r' | head -n 1)
  _mm_id=${_mm_id:-present}
fi
log_debug "[daemon] start pid=$$ app_pkg=$APP_PKG configs=$(grep -cvE '^[[:space:]]*(#|$)' "$TOG/files.conf" 2>/dev/null) busybox=${BB:-none} root_dirs=${_root_dirs:-none} metamodule=${_mm_id}"
# Only the owning daemon installs cleanup traps (a rejected duplicate must not touch watcher.pid)
trap 'cleanup_daemon; exit 0' TERM INT HUP
trap 'cleanup_daemon' EXIT
rm -f "$TOG/watcher.pid"
rmdir "$TOG/.prune.pending" 2>/dev/null
for d in "$TOG/cards"/.*.tmp.*; do
  [ -d "$d" ] && rm -rf "$d" 2>/dev/null
done

# Wait until app data dirs are accessible (FBE may keep them locked until first unlock).
# Progressive backoff keeps wakeups negligible if the app is not launched/uninstalled.
wait_i=0
if [ ! -d "$PREFS_DIR" ] || [ ! -d "$DB_DIR" ]; then
  log_debug "[daemon] waiting for app data dirs prefs_dir=$PREFS_DIR db_dir=$DB_DIR"
fi
while [ ! -d "$PREFS_DIR" ] || [ ! -d "$DB_DIR" ]; do
  if [ "$wait_i" -lt 10 ]; then
    sleep 3
  elif [ "$wait_i" -lt 30 ]; then
    sleep 15
  else
    sleep 60
  fi
  wait_i=$((wait_i + 1))
done
log_debug "[daemon] app data dirs ready wait_i=$wait_i"

prune_cards
reconcile_state

find_watcher() {
  WATCHER_CMD=""
  WATCHER_DESC=""
  # Diagnostic/test hooks: force adaptive polling, or skip system/root busybox candidates
  # to exercise the bundled static busybox helper directly.
  [ "${NFC_FORCE_POLLING:-0}" = "1" ] && return 1
  if [ "${NFC_SKIP_SYSTEM_INOTIFYD:-0}" != "1" ]; then
    p=$(command -v inotifyd 2>/dev/null)
    if [ -n "$p" ]; then
      WATCHER_CMD="$p"
      WATCHER_DESC="inotifyd ($p)"
      return 0
    fi
    for p in /system/bin/inotifyd /system/xbin/inotifyd /vendor/bin/inotifyd; do
      if [ -x "$p" ]; then
        WATCHER_CMD="$p"
        WATCHER_DESC="inotifyd ($p)"
        return 0
      fi
    done
    for bb in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox; do
      if [ -x "$bb" ] && "$bb" --list 2>/dev/null | grep -qx inotifyd; then
        WATCHER_CMD="$bb inotifyd"
        WATCHER_DESC="busybox inotifyd ($bb)"
        return 0
      fi
    done
  fi
  # bundled static busybox (Alpine busybox-static) as portable inotifyd helper
  if [ -n "$BB" ] && "$BB" --list 2>/dev/null | grep -qx inotifyd; then
    bb_lbl="${BB%/busybox}"
    bb_lbl="${bb_lbl##*/}"
    WATCHER_CMD="$BB inotifyd"
    WATCHER_DESC="bundled static busybox inotifyd ($bb_lbl)"
    return 0
  fi
  return 1
}

file_sig() {
  $STAT_CMD -c '%Y:%s' "$1" 2>/dev/null
}

app_is_running() {
  if command -v pidof >/dev/null 2>&1 && pidof "$APP_PKG" >/dev/null 2>&1; then
    return 0
  fi
  if [ -n "$BB" ] && "$BB" pidof "$APP_PKG" >/dev/null 2>&1; then
    return 0
  fi
  psraw=""
  if [ -n "$BB" ]; then
    psraw=$("$BB" ps -A -o pid,comm,args 2>/dev/null)
  fi
  if [ -z "$psraw" ]; then
    psraw=$(ps -A -o PID,NAME,ARGS 2>/dev/null)
    case "$psraw" in *PID*) ;; *) psraw="" ;; esac
  fi
  ar_hit=""
  while read -r ar_pid ar_name ar_args; do
    case "$ar_pid" in ''|*[!0-9]*) continue ;; esac
    case "$ar_name" in "$APP_PKG"|"$APP_PKG":*) ar_hit=1; break ;; esac
    case "$ar_args" in "$APP_PKG"|"$APP_PKG "*) ar_hit=1; break ;; esac
  done <<EOF
$psraw
EOF
  [ -n "$ar_hit" ]
}

fallback_loop() {
  log_daemon "fallback polling started"
  stat_ok=0
  if $STAT_CMD -c '%Y:%s' "$PREFS" >/dev/null 2>&1; then
    stat_ok=1
  fi
  last_psig=""
  last_dsig=""
  [ "$stat_ok" = 1 ] && last_psig=$(file_sig "$PREFS")
  [ "$stat_ok" = 1 ] && last_dsig=$(file_sig "$DB")
  last_prune=$(uptime_ticks)
  reconcile_state
  while true; do
    if app_is_running; then
      interval=5
    else
      interval=30
    fi
    if [ "$stat_ok" = 1 ]; then
      psig=$(file_sig "$PREFS")
      if [ "$psig" != "$last_psig" ]; then
        reconcile_state
        last_psig="$psig"
      fi
      dsig=$(file_sig "$DB")
      if [ "$dsig" != "$last_dsig" ]; then
        prune_cards
        last_dsig="$dsig"
      fi
    else
      reconcile_state
      now=$(uptime_ticks)
      if [ $((now - last_prune)) -ge 6000 ]; then
        prune_cards
        last_prune=$now
      fi
    fi
    sleep "$interval"
  done
}

if ! find_watcher; then
  log_debug "[daemon] no inotifyd available, using fallback polling"
  fallback_loop
  exit 0
fi

fastfail=0
while true; do
  log_daemon "watcher starting ($WATCHER_DESC)"
  log_debug "[daemon] watcher spawn cmd=$WATCHER_CMD"
  start_ticks=$(uptime_ticks)
  $WATCHER_CMD "$TOG/event.sh" "$PREFS_DIR:cwmnyd" "$DB_DIR:cwmnyd" &
  watcher_pid=$!
  echo "$watcher_pid" > "$TOG/watcher.pid"
  wait "$watcher_pid"
  rc=$?
  watcher_pid=""
  now_ticks=$(uptime_ticks)
  if [ $((now_ticks - start_ticks)) -lt 300 ]; then
    fastfail=$((fastfail + 1))
  else
    fastfail=0
  fi
  log_daemon "watcher exited rc=$rc; restarting in 5s"
  log_debug "[daemon] watcher exit rc=$rc fastfail=$fastfail lifetime_ticks=$((now_ticks - start_ticks))"
  if [ "$fastfail" -ge 3 ]; then
    log_daemon "watcher failed repeatedly; switching to fallback polling"
    fallback_loop
    exit 0
  fi
  sleep 5
done
