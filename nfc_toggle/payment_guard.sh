#!/system/bin/sh
# Short-lived post-OFF guard: the app may finish its ON root command a few seconds
# after the toggle and overwrite nfc_payment_default_component back to CardService.
# While emulation stays OFF, restore the remembered wallet if that late write happens.
# Exits immediately on new ON or if another wallet was chosen manually; no idle polling.
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"

target_file="$TOG/payment.guard"
pid_file="$TOG/payment_guard.pid"
echo $$ > "$pid_file"

cleanup_guard() {
  if [ "$(cat "$pid_file" 2>/dev/null)" = "$$" ]; then
    rm -f "$pid_file"
  fi
  rm -f "$target_file"
}
trap 'cleanup_guard; exit 0' TERM INT HUP
trap 'cleanup_guard' EXIT

guard_secs=${NFC_PAYMENT_GUARD_SECONDS:-8}
case "$guard_secs" in ''|*[!0-9]*) guard_secs=8 ;; esac
log_debug "[payment_guard] start pid=$$ secs=$guard_secs"
i=0
while [ "$i" -lt "$guard_secs" ]; do
  sleep 1
  i=$((i + 1))
  [ -f "$target_file" ] || { log_debug "[payment_guard] target file missing"; break; }
  target=$(head -n 1 "$target_file" 2>/dev/null | tr -d '\r')
  [ -n "$target" ] || { log_debug "[payment_guard] empty target"; break; }
  [ "$(cat "$TOG/active" 2>/dev/null)" = "off" ] || { log_debug "[payment_guard] active not off"; break; }
  cur=$(settings get secure nfc_payment_default_component 2>/dev/null | tr -d '\r')
  [ "$cur" = "$target" ] && continue
  case "$cur" in
    com.yuanwofei.cardemulator|com.yuanwofei.cardemulator.*)
      settings put secure nfc_payment_default_component "$target" >/dev/null 2>&1
      log_toggle "payment guard restored default wallet after app late write"
      log_debug "[payment_guard] restored target after late write"
      ;;
    *)
      # another wallet was chosen while OFF - do not fight the user
      log_debug "[payment_guard] another wallet selected, exit"
      break
      ;;
  esac
done
log_debug "[payment_guard] exit pid=$$ i=$i"
exit 0
