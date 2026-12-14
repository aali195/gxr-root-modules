#!/system/bin/sh
# Strict GXR Action contract for gxr_headtracking_auto:
#   no args / status -> report only, never start, stop or write state
#   on               -> explicit enable/start
#   off              -> disable, stop, restore input_pointer, verify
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
    log "warning: module checksum failure; stopping the module anyway"
  fi
fi

case "$MODE" in
  status)
    load_conf
    _m=$(model)
    _fw=$(firmware)
    _spid=$(supervisor_pid)
    _pv=$(pointer_get || printf '?')
    _nv=$(settings --user 0 get system natural_input_mode 2>/dev/null || true)
    _fg=$(foreground_target 2>/dev/null || true)

    log "module: $ID $(module_version)"
    log "device: ${_m:-unknown} firmware ${_fw:-unknown}"
    if [ -n "$_fw" ] && [ "$_fw" != "$TESTED_FIRMWARE" ]; then
      log "note: firmware $_fw is untested; this build was validated on $TESTED_FIRMWARE"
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
    log "input_pointer: $_pv ($(pointer_label "$_pv"))"
    log "natural_input_mode: ${_nv:-unknown}"
    if owned_read; then
      log "owned: yes app=$OWN_PKG original=$OWN_ORIG override=$OWN_OVERRIDE since=$OWN_SINCE"
    else
      log "owned: no"
    fi
    log "foreground target: ${_fg:-none}"
    log "apps: $APPS"
    log "tick: ${TICK}s"
    log "--- recent service log ---"
    tail -n 15 "$LOG" 2>/dev/null || log "(no log)"

    if [ ! -f "$MODDIR/disable" ] && [ "$_alive" = 0 ]; then
      log "warning: supervisor is not running; use Action on or the WebUI Apply to start it"
    fi

    if [ -f "$MODDIR/disable" ]; then
      if is_stock; then
        log "GXR_UPDATE_STATE=STOCK"
        log "DISABLED - Waiting"
      else
        log "DISABLED - Error: restore pending; run action.sh off"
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
