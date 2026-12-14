#!/system/bin/sh
# CLI and WebUI helper for gxr_headtracking_auto.
# Run as root, for example:
#   su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh status
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"

CMD=${1:-status}

usage() {
  cat <<EOF
headtracking.sh status                 show daemon, pointer and ownership
headtracking.sh apps                   list third-party packages
headtracking.sh get                    print the current config
headtracking.sh set APPS "<apps>"       set the target package names or * globs
headtracking.sh set TICK <seconds>     set the safety tick (5..300)
headtracking.sh log                    print the recent service log
headtracking.sh start|stop|restart     control the daemon
headtracking.sh reload                 reload the app list without a full restart
headtracking.sh restore                restore the saved input pointer now
headtracking.sh reset                  restore the default config
EOF
}

case "$CMD" in
  status)
    load_conf
    _sp=$(supervisor_pid)
    _pv=$(pointer_get || printf '?')
    _fg=$(foreground_target 2>/dev/null || true)
    printf 'module=%s version=%s\n' "$ID" "$(module_version)"
    if [ -n "$_sp" ]; then
      printf 'daemon=running pid=%s\n' "$_sp"
    elif supervisor_alive; then
      printf 'daemon=running (no pid file)\n'
    else
      printf 'daemon=stopped\n'
    fi
    printf 'input_pointer=%s (%s)\n' "$_pv" "$(pointer_label "$_pv")"
    if owned_read; then
      printf 'owned=yes app=%s original=%s override=%s since=%s\n' \
        "$OWN_PKG" "$OWN_ORIG" "$OWN_OVERRIDE" "$OWN_SINCE"
    else
      printf 'owned=no\n'
    fi
    printf 'foreground=%s\n' "${_fg:-none}"
    printf 'apps=%s\n' "$APPS"
    printf 'tick=%ss\n' "$TICK"
    ;;

  apps)
    pm list packages -3 2>/dev/null | sed 's/^package://' | sort
    ;;

  get)
    load_conf
    printf 'APPS="%s"\n' "$APPS"
    printf 'TICK=%s\n' "$TICK"
    ;;

  set)
    _key=$2
    _val=$3
    case "$_key" in
      APPS)
        _val=$(printf '%s' "$_val" | tr -s ' ')
        _val=${_val# }
        _val=${_val% }
        if [ -z "$_val" ]; then
          echo "APPS must not be empty"
          exit 1
        fi
        _bad=$(printf '%s' "$_val" | tr -d 'A-Za-z0-9._* -')
        if [ -n "$_bad" ]; then
          echo "APPS contains unsupported characters"
          exit 1
        fi
        for _pat in $_val; do
          case "$_pat" in
            [A-Za-z]*)
              ;;
            *)
              echo "APPS patterns must start with a package letter"
              exit 1
              ;;
          esac
        done
        ;;
      TICK)
        case "$_val" in
          ''|*[!0-9]*)
            echo "TICK must be an integer"
            exit 1
            ;;
        esac
        if [ "$_val" -lt 5 ] || [ "$_val" -gt "$MAX_TICK" ]; then
          echo "TICK must be between 5 and $MAX_TICK"
          exit 1
        fi
        ;;
      *)
        echo "expected APPS or TICK"
        exit 1
        ;;
    esac
    mkdir -p "$DATA" 2>/dev/null || {
      echo "cannot create $DATA"
      exit 1
    }
    [ -f "$CONF" ] || cp "$MODDIR/config.default.conf" "$CONF" 2>/dev/null || {
      echo "cannot create $CONF"
      exit 1
    }
    if [ "$_key" = APPS ]; then
      if grep -q '^APPS=' "$CONF" 2>/dev/null; then
        sed -i "s|^APPS=.*|APPS=\"$_val\"|" "$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      else
        printf 'APPS="%s"\n' "$_val" >>"$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      fi
      echo "APPS saved; reload to apply"
    else
      if grep -q '^TICK=' "$CONF" 2>/dev/null; then
        sed -i "s|^TICK=.*|TICK=$_val|" "$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      else
        printf 'TICK=%s\n' "$_val" >>"$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      fi
      echo "TICK saved; restart to apply the new tick"
    fi
    ;;

  log)
    tail -n 60 "$LOG" 2>/dev/null || echo "(no log)"
    ;;

  start)
    exec sh "$MODDIR/auto.sh" enable
    ;;

  stop)
    exec sh "$MODDIR/auto.sh" disable
    ;;

  restart)
    if [ -f "$MODDIR/disable" ]; then
      echo "module is disabled; enable it first"
      exit 1
    fi
    if ! sh "$MODDIR/auto.sh" disable >/dev/null 2>&1; then
      echo "restart failed: the daemon did not stop cleanly"
      exit 1
    fi
    exec sh "$MODDIR/auto.sh" enable
    ;;

  reload)
    if [ -f "$MODDIR/disable" ]; then
      echo "module is disabled; enable it first"
      exit 1
    fi
    _p=$(supervisor_pid)
    if [ -z "$_p" ]; then
      sh "$MODDIR/auto.sh" enable || exit 1
      echo "started"
      exit 0
    fi
    if fifo_send tick; then
      echo "reload requested"
    else
      echo "daemon state is missing; run restart"
      exit 1
    fi
    ;;

  restore)
    if ! owned_read; then
      echo "no ownership marker"
      exit 0
    fi
    if restore_owned; then
      # A stopped daemon has no reason to keep its volatile directory, and
      # is_stock would otherwise report a pending restore.
      supervisor_alive || rm -rf "$STATE" 2>/dev/null || true
      echo "restored"
    else
      echo "restore failed"
      exit 1
    fi
    ;;

  reset)
    cp "$MODDIR/config.default.conf" "$CONF" 2>/dev/null || {
      echo "cannot write $CONF"
      exit 1
    }
    fifo_send tick || true
    echo "config reset; restart if the tick changed"
    ;;

  *)
    usage
    exit 1
    ;;
esac
