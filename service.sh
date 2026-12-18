#!/system/bin/sh
# Magisk/KernelSU/APatch service.sh: start NFC overlay daemon after boot
MOD=/data/adb/modules/NFC_Card_Emulator
(
  i=0
  while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do
    sleep 1
    i=$((i + 1))
  done
  sleep 5
  exec sh "$MOD/nfc_toggle/daemon.sh"
) >/dev/null 2>&1 &
exit 0
