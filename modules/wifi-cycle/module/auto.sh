#!/system/bin/sh
# Maps the lifecycle verbs used by service.sh, Action and the GXR installer:
#   resume  -> start the worker after KernelSU dispatches the service stage
#   enable  -> explicit start (Action on)
#   disable -> stop everything and restore Wi-Fi if the module disabled it
#   status  -> delegate to action.sh
set -eu
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"
VERB=${1:-status}

case "$VERB" in
  resume)
    if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; then exit 0; fi
    start_worker || exit 1
    ;;

  enable)
    if [ -f "$MODDIR/remove" ]; then
      echo "DISABLED - Error: module is marked for removal"
      exit 1
    fi
    rm -f "$MODDIR/disable"
    if ! start_worker; then
      : >"$MODDIR/disable"
      echo "DISABLED - Error: start failed"
      exit 1
    fi
    _i=0
    while [ -z "$(supervisor_pid)" ] && [ "$_i" -lt 20 ]; do
      sleep 0.5
      _i=$((_i + 1))
    done
    if [ -z "$(supervisor_pid)" ]; then
      : >"$MODDIR/disable"
      echo "DISABLED - Error: supervisor did not start. See $LOG"
      exit 1
    fi
    ;;

  disable)
    if ! stop_worker; then
      echo "DISABLED - Error: processes did not stop or Wi-Fi restore failed"
      exit 1
    fi
    ;;

  status)
    exec sh "$MODDIR/action.sh" status
    ;;

  *)
    echo "DISABLED - Error: expected resume, enable, disable or status"
    exit 1
    ;;
esac
