#!/system/bin/sh
# CLI and WebUI helper for gxr_wifi_cycle.
# Run as root, for example:
#   su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh status
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"

CMD=${1:-status}

usage() {
  cat <<EOF
wifi.sh status                  show daemon, Wi-Fi and session state
wifi.sh apps                    list third-party packages
wifi.sh get                     print the current config
wifi.sh set APPS "<apps>"       set the target package names or * globs
wifi.sh set OFF_SECONDS <sec>   set the Wi-Fi off time (1..15)
wifi.sh set TICK <seconds>      set the safety tick (15..300)
wifi.sh set RESTORE_ADB <0|1>   re-enable wireless ADB after a cycle (default 1)
wifi.sh log                     print the recent service log
wifi.sh start|stop|restart      control the daemon
wifi.sh reload                  reload the app list, off time and ADB restore
wifi.sh cycle                   cycle Wi-Fi now through the daemon
wifi.sh restore                 re-enable Wi-Fi if the module disabled it
wifi.sh reset                   restore the default config
EOF
}

case "$CMD" in
  status)
    load_conf
    _sp=$(supervisor_pid)
    _wm=$(wifi_mode)
    _ws=$(wifi_setting)
    _adb=$(adb_wifi_setting)
    _fg=$(foreground_targets 2>/dev/null | tr '\n' ' ' || true)
    _ss=$(session_list 2>/dev/null | tr '\n' ' ' || true)
    printf 'module=%s version=%s\n' "$ID" "$(module_version)"
    if [ -n "$_sp" ]; then
      printf 'daemon=running pid=%s\n' "$_sp"
    elif supervisor_alive; then
      printf 'daemon=running (no pid file)\n'
    else
      printf 'daemon=stopped\n'
    fi
    printf 'wifi=%s setting=%s\n' "$_wm" "${_ws:-unknown}"
    printf 'adb_wifi=%s restore_adb=%s\n' "${_adb:-unknown}" "$RESTORE_ADB"
    if owned_read; then
      printf 'owned=yes since=%s adb_wifi=%s\n' "$OWNED_SINCE" "$OWNED_ADB"
    else
      printf 'owned=no\n'
    fi
    printf 'foreground=%s\n' "${_fg:-none}"
    printf 'sessions=%s\n' "${_ss:-none}"
    printf 'apps=%s\n' "$APPS"
    printf 'off_seconds=%ss\n' "$OFF_SECONDS"
    printf 'tick=%ss\n' "$TICK"
    ;;

  apps)
    pm list packages -3 2>/dev/null | sed 's/^package://' | sort
    ;;

  get)
    load_conf
    printf 'APPS="%s"\n' "$APPS"
    printf 'OFF_SECONDS=%s\n' "$OFF_SECONDS"
    printf 'TICK=%s\n' "$TICK"
    printf 'RESTORE_ADB=%s\n' "$RESTORE_ADB"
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
            [A-Za-z]*) ;;
            *)
              echo "APPS patterns must start with a package letter"
              exit 1
              ;;
          esac
        done
        ;;
      OFF_SECONDS)
        case "$_val" in
          ''|*[!0-9]*)
            echo "OFF_SECONDS must be an integer"
            exit 1
            ;;
        esac
        if [ "$_val" -lt "$MIN_OFF_SECONDS" ] || [ "$_val" -gt "$MAX_OFF_SECONDS" ]; then
          echo "OFF_SECONDS must be between $MIN_OFF_SECONDS and $MAX_OFF_SECONDS"
          exit 1
        fi
        ;;
      TICK)
        case "$_val" in
          ''|*[!0-9]*)
            echo "TICK must be an integer"
            exit 1
            ;;
        esac
        if [ "$_val" -lt "$MIN_TICK" ] || [ "$_val" -gt "$MAX_TICK" ]; then
          echo "TICK must be between $MIN_TICK and $MAX_TICK"
          exit 1
        fi
        ;;
      RESTORE_ADB)
        case "$_val" in
          0|1) ;;
          *)
            echo "RESTORE_ADB must be 0 or 1"
            exit 1
            ;;
        esac
        ;;
      *)
        echo "expected APPS, OFF_SECONDS, TICK or RESTORE_ADB"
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
      echo "APPS saved. Reload to apply."
    else
      if grep -q "^${_key}=" "$CONF" 2>/dev/null; then
        sed -i "s|^${_key}=.*|${_key}=${_val}|" "$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      else
        printf '%s=%s\n' "$_key" "$_val" >>"$CONF" || {
          echo "cannot write $CONF"
          exit 1
        }
      fi
      if [ "$_key" = TICK ]; then
        echo "TICK saved. Restart to apply the new tick."
      else
        echo "$_key saved. Reload to apply."
      fi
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
      echo "module is disabled. Enable it first."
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
      echo "module is disabled. Enable it first."
      exit 1
    fi
    _p=$(supervisor_pid)
    if [ -z "$_p" ] && ! supervisor_alive; then
      sh "$MODDIR/auto.sh" enable || exit 1
      echo "started"
      exit 0
    fi
    if fifo_send reload; then
      echo "reload requested"
    else
      echo "daemon state is missing. Run restart."
      exit 1
    fi
    ;;

  cycle)
    if [ -f "$MODDIR/disable" ]; then
      echo "module is disabled. Enable it first."
      exit 1
    fi
    if [ -z "$(supervisor_pid)" ] && ! supervisor_alive; then
      echo "daemon is not running. Use start first."
      exit 1
    fi
    if fifo_send cycle; then
      echo "cycle requested"
    else
      echo "daemon state is missing. Run restart."
      exit 1
    fi
    ;;

  restore)
    if ! owned_read; then
      echo "no ownership marker"
      exit 0
    fi
    if restore_owned; then
      supervisor_alive || rm -rf "$STATE" 2>/dev/null || true
      echo "restored"
    else
      echo "restore failed"
      exit 1
    fi
    ;;

  reset)
    mkdir -p "$DATA" 2>/dev/null || {
      echo "cannot create $DATA"
      exit 1
    }
    cp "$MODDIR/config.default.conf" "$CONF" 2>/dev/null || {
      echo "cannot write $CONF"
      exit 1
    }
    fifo_send reload || true
    echo "config reset. Restart if the tick changed."
    ;;

  *)
    usage
    exit 1
    ;;
esac
