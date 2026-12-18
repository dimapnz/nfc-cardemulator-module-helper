#!/system/bin/sh
# Deferred cache pruner, spawned by event.sh on app database events.
MOD=/data/adb/modules/NFC_Card_Emulator
TOG=$MOD/nfc_toggle
. "$TOG/lib.sh"
trap 'rmdir "$TOG/.prune.pending" 2>/dev/null' EXIT
sleep 1
rmdir "$TOG/.prune.pending" 2>/dev/null
prune_cards
