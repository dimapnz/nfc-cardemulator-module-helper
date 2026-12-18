#!/system/bin/sh
# Event handler invoked by inotifyd: event.sh EVENTS WATCHED_DIR FILENAME
# Also used as fallback polling loop when inotifyd is not available.
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"

if [ "$#" -ge 2 ]; then
  ev="$1"
  dir="$2"
  file="$3"
  log_debug "[event] ev=$ev dir=$dir file=$file"
  case "$dir" in
    "$PREFS_DIR")
      if [ "$file" = "NfcSetting.xml" ]; then
        # react only when file is complete: closed writable (w) or rename/replace (m).
        # Some old toybox inotifyd builds (e.g. Android 9) report the rename target
        # with 'y' instead of 'm', so accept 'y' too (we re-check current file state).
        case "$ev" in
          *w*|*m*|*y*) reconcile_state ;;
        esac
      fi
      ;;
    "$DB_DIR")
      case "$file" in
        card_stroe*)
          # debounce: one deferred pruner at a time, then prune latest DB state
          if mkdir "$TOG/.prune.pending" 2>/dev/null; then
            sh "$TOG/event_prune.sh" </dev/null >/dev/null 2>&1 &
          fi
          ;;
      esac
      ;;
  esac
  exit 0
fi

# no args: not expected (daemon.sh runs the watcher)
exit 0
