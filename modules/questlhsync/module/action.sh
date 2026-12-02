#!/system/bin/sh
# Strict GXR Action contract for gxr_questlhsync:
#   no args / status -> report only, never start or stop
#   on               -> explicit enable/start/retry
#   off              -> disable, stop, remove volatile state, verify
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
  # Fail closed: an uncertain start must not be retried automatically in the
  # same boot. status is read-only and never reaches this.
  : >"$MODDIR/disable" 2>/dev/null || true
  exit 1
}

# status is read-only: a non-root or wrong-directory status must not write the
# disable marker. on/off fail closed as before.
if [ "$(id -u)" != 0 ]; then
  if [ "$MODE" = status ]; then
    log "DISABLED - Error: root required"
    exit 1
  fi
  fail "root required"
fi
if [ ! -f "$MODDIR/module.prop" ]; then
  if [ "$MODE" = status ]; then
    log "DISABLED - Error: not a module directory"
    exit 1
  fi
  fail "not a module directory"
fi
case "$MODE" in
  on|off|status) ;;
  *) fail "expected on, off or status" ;;
esac

# status may still report a damaged install; on refuses to run with altered
# payloads, off warns and restores anyway.
if [ "$MODE" != status ]; then
  if ! (cd "$MODDIR" && sha256sum -c SHA256SUMS) >/dev/null 2>&1; then
    [ "$MODE" = on ] && fail "module checksum failure"
    log "warning: module checksum failure; stopping the module anyway"
  fi
fi

case "$MODE" in
  status)
    m=$(model)
    fw=$(firmware)
    daemon_pid=$(lhsyncd_pid || true)
    rpid=$(reader_pid || true)
    spid=$(supervisor_pid || true)
    cal=$(tail -n 60 "$LOG" 2>/dev/null | grep -i 'calibration' | tail -n 1 || true)

    log "module: $ID $(module_version)"
    log "device: ${m:-unknown} firmware ${fw:-unknown}"
    case "$m" in
      SM-I610*) ;;
      *) [ -n "$m" ] && log "note: not a Galaxy XR; this build cannot read its cameras" ;;
    esac
    if [ -n "$fw" ] && [ "$fw" != "$CAL_FIRMWARE" ]; then
      log "note: firmware $fw is untested; live calibration is off unless $CAL_FIRMWARE"
    fi
    log "battery: $(dumpsys battery 2>/dev/null | grep -E 'level:|AC powered:|temperature:' | tr '\n' ' ')"
    log "battery saver: $(settings get global low_power 2>/dev/null)"
    log "thermal: $(dumpsys thermalservice 2>/dev/null | grep -m1 -i 'Thermal Status')"
    log "supervisor: ${spid:-not running}"
    log "lhsyncd: ${daemon_pid:-not running}"
    log "lhsight-gxr: ${rpid:-not running}"
    if is_live; then log "live: yes"; else log "live: no"; fi
    [ -n "$cal" ] && log "calibration: $cal"
    log "--- recent service log ---"
    tail -n 12 "$LOG" 2>/dev/null || log "(no log)"
    log "--- recent QuestLHSync logcat ---"
    logcat -d -t 20 -s QuestLHSync 2>/dev/null || true

    # Decide the final line before printing, so STOCK and the label agree.
    if [ -f "$MODDIR/disable" ]; then
      if is_stock; then
        log "GXR_UPDATE_STATE=STOCK"
        log "DISABLED - Waiting"
      else
        log "DISABLED - Error: restore pending; run action.sh off"
      fi
    else
      # Enabled, whether or not the service stage has started it yet.
      log "ENABLED"
    fi
    ;;

  on)
    case "$(model)" in
      SM-I610*) ;;
      *) fail "not a Galaxy XR ($(model))" ;;
    esac
    log "starting $ID $(module_version)"
    sh "$MODDIR/auto.sh" enable || fail "activation failed"
    exec sh "$MODDIR/action.sh" status
    ;;

  off)
    log "stopping $ID $(module_version)"
    : >"$MODDIR/disable"
    sh "$MODDIR/auto.sh" disable || fail "restore failed"
    OUT=$(sh "$MODDIR/action.sh" status 2>&1 || true)
    log "$OUT"
    case "$OUT" in
      *"GXR_UPDATE_STATE=STOCK"*) exit 0 ;;
      *) fail "restoration not verified" ;;
    esac
    ;;
esac
