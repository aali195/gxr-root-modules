#!/system/bin/sh
# Strict GXR service stage. Stay trivial: hand off to auto.sh and return
# immediately so boot is never blocked. On this headset root is established
# late, so the Manager's soft restart (or action.sh on) is the usual trigger.
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
[ -f "$MODDIR/module.prop" ] || exit 0
[ -f "$MODDIR/disable" ] && exit 0
[ -f "$MODDIR/remove" ] && exit 0
exec sh "$MODDIR/auto.sh" resume
