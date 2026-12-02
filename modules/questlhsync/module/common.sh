#!/system/bin/sh
# Shared paths and helpers for gxr_questlhsync. Sourced by the lifecycle
# scripts, never executed directly. The caller sets MODDIR before sourcing.

ID=gxr_questlhsync
# Volatile state: locks, the live log and the supervisor's pid. /dev is tmpfs,
# so a reboot clears all of it and a stale guard cannot survive a cold boot.
STATE=${STATE:-/dev/.questlhsync}
LOG=$STATE/service.log
PIDFILE=$STATE/service.pid
LOCK=$STATE/start.lock
# lhsight-gxr runs from here because /data/local/tmp is the linker namespace
# that can load the vendor camera library; see galaxy_xr.c's install_reader.
TMP=${TMP:-/data/local/tmp/questlhsync}
# galaxy_xr.c's CAL_FIRMWARE. Keep in sync. This is a status note only: a new
# firmware is allowed to run and report whether the live calibration is on.
CAL_FIRMWARE=I610UEU2AZF3

module_version() {
  sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1
}

say() {
  [ -d "$STATE" ] || return 0
  printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >>"$LOG" 2>/dev/null || true
}

model() { getprop ro.product.model 2>/dev/null; }
firmware() { getprop ro.build.version.incremental 2>/dev/null; }

lhsyncd_pid() { pidof lhsyncd 2>/dev/null; }
reader_pid() { pidof lhsight-gxr 2>/dev/null; }

supervisor_pid() {
  # The pid file is written by the supervisor itself. A pid whose cmdline is
  # not supervisor.sh is a reused number, not ours.
  [ -f "$PIDFILE" ] || return 0
  p=$(cat "$PIDFILE" 2>/dev/null || true)
  case "$p" in
    ''|*[!0-9]*) return 0 ;;
  esac
  case "$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)" in
    *supervisor.sh*) printf '%s\n' "$p" ;;
  esac
}

is_live() {
  [ -n "$(lhsyncd_pid)" ] || [ -n "$(reader_pid)" ]
}

is_stock() {
  [ -z "$(lhsyncd_pid)" ] &&
  [ -z "$(reader_pid)" ] &&
  [ -z "$(supervisor_pid)" ] &&
  [ ! -e "$STATE" ] &&
  [ ! -e "$TMP" ]
}

start_worker() {
  [ -f "$MODDIR/disable" ] && return 0
  [ -f "$MODDIR/remove" ] && return 0

  # The GXR reader assumes Samsung's QVR camera stack. A Quest is a wrong
  # package, not a firmware experiment, so that one fails closed.
  case "$(model)" in
    SM-I610*) ;;
    *)
      : >"$MODDIR/disable" 2>/dev/null || true
      return 1
      ;;
  esac

  mkdir -p "$STATE" 2>/dev/null || return 1
  chmod 0755 "$STATE" 2>/dev/null || true

  p=$(supervisor_pid)
  [ -n "$p" ] && return 0

  # Serialize starts. The supervisor removes the lock once it has written its
  # pid; a lock left by a start that died is cleared after a grace period.
  if ! mkdir "$LOCK" 2>/dev/null; then
    i=0
    while [ "$i" -lt 5 ]; do
      p=$(supervisor_pid)
      [ -n "$p" ] && return 0
      sleep 1
      i=$((i + 1))
    done
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || return 0
  fi

  # Advisory only. The native side skips the live head-transform query when
  # the build does not match and falls back to the factory OpenPX profile.
  if [ "$(firmware)" != "$CAL_FIRMWARE" ]; then
    say "note: firmware $(firmware) is untested; live calibration is off unless $CAL_FIRMWARE"
  fi

  if command -v setsid >/dev/null 2>&1; then
    setsid sh "$MODDIR/supervisor.sh" </dev/null >/dev/null 2>&1 &
  else
    nohup sh "$MODDIR/supervisor.sh" </dev/null >/dev/null 2>&1 &
  fi
  return 0
}

stop_worker() {
  p=$(supervisor_pid)
  if [ -n "$p" ]; then
    say "stopping the supervisor (pid $p)"
    kill -TERM "$p" 2>/dev/null || true
    i=0
    while [ -d "/proc/$p" ] && [ "$i" -lt 10 ]; do
      sleep 1
      i=$((i + 1))
    done
    [ -d "/proc/$p" ] && kill -KILL "$p" 2>/dev/null || true
  fi
  rm -f "$PIDFILE" 2>/dev/null || true

  # lhsyncd is the supervisor's child and lhsight-gxr is lhsyncd's, so a TERM
  # to the shell does not reach them. Stop them by name.
  if pidof lhsyncd >/dev/null 2>&1; then
    say "stopping lhsyncd"
    pkill -x lhsyncd 2>/dev/null || true
  fi
  if pidof lhsight-gxr >/dev/null 2>&1; then
    say "stopping lhsight-gxr"
    pkill -x lhsight-gxr 2>/dev/null || true
  fi
  i=0
  while { pidof lhsyncd >/dev/null 2>&1 || pidof lhsight-gxr >/dev/null 2>&1; } && [ "$i" -lt 10 ]; do
    sleep 1
    i=$((i + 1))
  done
  pkill -9 -x lhsyncd 2>/dev/null || true
  pkill -9 -x lhsight-gxr 2>/dev/null || true

  say "removing volatile state"
  rm -rf "$STATE" "$TMP"

  ! pidof lhsyncd >/dev/null 2>&1 && ! pidof lhsight-gxr >/dev/null 2>&1
}
