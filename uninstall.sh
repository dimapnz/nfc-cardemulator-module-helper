#!/system/bin/sh
# Uninstall helper: stop daemon and watcher processes before module files are removed.
MOD=/data/adb/modules/NFC_Card_Emulator
TOG="$MOD/nfc_toggle"
for f in "$TOG/daemon.pid" "$TOG/watcher.pid" "$TOG/payment_guard.pid"; do
  [ -f "$f" ] || continue
  pids=$(cat "$f" 2>/dev/null)
  for pid in $pids; do
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    [ -d "/proc/$pid" ] || continue
    cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
    case "$cmd" in
      *nfc_toggle*|*inotifyd*|*daemon.sh*)
        kill "$pid" 2>/dev/null
        sleep 1
        kill -9 "$pid" 2>/dev/null
        ;;
    esac
  done
done
rm -rf "$TOG/.prune.pending"
rm -f "$TOG/payment.guard" "$TOG/payment_guard.pid"
exit 0
