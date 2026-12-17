#!/system/bin/sh
# Strict GXR Action contract for gxr_wifi_cycle:
#   no args / status -> report only, never start, stop or write state
#   on               -> explicit enable/start
#   off              -> disable, stop, restore Wi-Fi, verify
# The last line is ENABLED, DISABLED - Waiting, or DISABLED - Error: ...
# GXR_UPDATE_STATE=STOCK is printed only when nothing of ours is left.
set -eu
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"
MODE=${1:-status}

log() { printf '%s\n' "$*"; }

fail() {
  log "DISABLED - Error: $*"
  : >"$MODDIR/disable" 2>/dev/null || true
  exit 1
}

if [ "$(id -u)" != 0 ]; then
  log "DISABLED - Error: root required"
  exit 1
fi
if [ ! -f "$MODDIR/module.prop" ]; then
  log "DISABLED - Error: not a module directory"
  exit 1
fi
case "$MODE" in
  on|off|status) ;;
  *) log "DISABLED - Error: expected on, off or status"; exit 1 ;;
esac

if [ "$MODE" != status ]; then
  if ! (cd "$MODDIR" && sha256sum -c SHA256SUMS) >/dev/null 2>&1; then
    if [ "$MODE" = on ]; then
      fail "module checksum failure"
    fi
    log "warning: module checksum failure. Stopping the module anyway"
  fi
fi

case "$MODE" in
  status)
    load_conf
    _m=$(model)
    _fw=$(firmware)
    _spid=$(supervisor_pid)
    _wm=$(wifi_mode)
    _ws=$(wifi_setting)
    _adb=$(adb_wifi_setting)
    _fg=$(foreground_targets 2>/dev/null | tr '\n' ' ' || true)
    _ss=$(session_list 2>/dev/null | tr '\n' ' ' || true)

    log "module: $ID $(module_version)"
    log "device: ${_m:-unknown} firmware ${_fw:-unknown}"
    if [ -n "$_fw" ] && [ "$_fw" != "$TESTED_FIRMWARE" ]; then
      log "note: firmware $_fw is untested. This build was validated on $TESTED_FIRMWARE"
    fi
    if [ -n "$_spid" ]; then
      log "supervisor: $_spid"
      _alive=1
    elif supervisor_alive; then
      log "supervisor: running (no pid file)"
      _alive=1
    else
      log "supervisor: not running"
      _alive=0
    fi
    log "wifi: mode=$_wm setting=${_ws:-unknown}"
    log "adb_wifi: setting=${_adb:-unknown} restore=$RESTORE_ADB"
    if owned_read; then
      log "owned: yes since=$OWNED_SINCE adb_wifi=$OWNED_ADB"
    else
      log "owned: no"
    fi
    log "foreground target: ${_fg:-none}"
    log "sessions: ${_ss:-none}"
    log "apps: $APPS"
    log "off_seconds: ${OFF_SECONDS}s"
    log "tick: ${TICK}s"
    log "restore_adb: $RESTORE_ADB"
    log "--- recent service log ---"
    tail -n 15 "$LOG" 2>/dev/null || log "(no log)"

    if [ ! -f "$MODDIR/disable" ] && [ "$_alive" = 0 ]; then
      log "warning: supervisor is not running. Use Action on or the WebUI Apply to start it"
    fi

    if [ -f "$MODDIR/disable" ]; then
      if is_stock; then
        log "GXR_UPDATE_STATE=STOCK"
        log "DISABLED - Waiting"
      else
        log "DISABLED - Error: restore pending. Run action.sh off"
        exit 1
      fi
    else
      log "ENABLED"
    fi
    ;;

  on)
    log "starting $ID $(module_version)"
    sh "$MODDIR/auto.sh" enable || fail "activation failed"
    exec sh "$MODDIR/action.sh" status
    ;;

  off)
    log "stopping $ID $(module_version)"
    : >"$MODDIR/disable"
    if ! sh "$MODDIR/auto.sh" disable; then
      log "$(sh "$MODDIR/action.sh" status 2>&1 || true)"
      fail "restore failed"
    fi
    OUT=$(sh "$MODDIR/action.sh" status 2>&1 || true)
    log "$OUT"
    case "$OUT" in
      *"GXR_UPDATE_STATE=STOCK"*) exit 0 ;;
      *) fail "restoration not verified" ;;
    esac
    ;;
esac
