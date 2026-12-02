#!/system/bin/sh
# Maps the lifecycle verbs used by service.sh, Action and the GXR installer:
#   resume  -> start the worker after KernelSU dispatches the service stage
#   enable  -> explicit start/retry (Action on)
#   disable -> stop everything and remove volatile state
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
    start_worker || exit 1
    # Action on reports the result, so give the daemon a moment to appear.
    if [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ]; then
      i=0
      while [ -z "$(lhsyncd_pid)" ] && [ "$i" -lt 10 ]; do
        sleep 1
        i=$((i + 1))
      done
      # Enabled with no daemon is not "on": fail closed so Action writes the
      # disable marker and the supervisor stops instead of retrying forever.
      if [ -z "$(lhsyncd_pid)" ]; then
        echo "DISABLED - Error: lhsyncd did not start; see $LOG"
        exit 1
      fi
    fi
    ;;
  disable)
    stop_worker || {
      echo "DISABLED - Error: processes did not stop"
      exit 1
    }
    ;;
  status)
    exec sh "$MODDIR/action.sh" status
    ;;
  *)
    echo "DISABLED - Error: expected resume, enable, disable or status"
    exit 1
    ;;
esac
