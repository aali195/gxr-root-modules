#!/system/bin/sh
# Strict GXR service stage. Hand off immediately so boot is never blocked.
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
exec sh "$MODDIR/auto.sh" resume
