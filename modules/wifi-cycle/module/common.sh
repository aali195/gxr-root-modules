#!/system/bin/sh
# Shared paths and helpers for gxr_wifi_cycle. Sourced by the lifecycle
# scripts, never executed directly. The caller sets MODDIR before sourcing.

# The app list is a set of shell globs. Disable pathname expansion so a pattern
# such as dev.chronolink.client* can never expand into file names.
set -f

# Resolve a relative invocation to an absolute module directory. The Manager
# uses an absolute path, but a CLI call from the module directory must not leave
# a supervisor whose cmdline is ./supervisor.sh and cannot be found again.
[ -n "$MODDIR" ] || MODDIR=.
case "$MODDIR" in
  /*) ;;
  *) MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=. ;;
esac

ID=gxr_wifi_cycle
# Match this module's supervisor in the installed directory, a staging copy, or
# the caller's own directory. The installed and staging paths end in the module
# id, so one pattern covers both and still cannot match another module.
case "$MODDIR" in
  */"$ID") SUP_PAT="/$ID/supervisor.sh" ;;
  *) SUP_PAT="$MODDIR/supervisor.sh" ;;
esac
# Volatile state: pid, lock, live log, event FIFO and per-app sessions. /dev is
# tmpfs, so a cold boot clears all of it and a stale guard cannot survive.
STATE=${STATE:-/dev/.wifi-cycle}
LOG=$STATE/service.log
PIDFILE=$STATE/service.pid
LOCK=$STATE/start.lock
FIFO=$STATE/events
# Persistent state: config and the Wi-Fi ownership marker. The marker survives
# a reboot because a cycle left disabled must be restored after the framework
# is available again.
DATA=${DATA:-/data/adb/wifi-cycle}
CONF=$DATA/config.conf
OWNED=$DATA/owned.state

DEFAULT_APPS="dev.chronolink.client*"
DEFAULT_OFF_SECONDS=3
MIN_OFF_SECONDS=1
MAX_OFF_SECONDS=15
DEFAULT_TICK=60
MIN_TICK=15
MAX_TICK=300
DEFAULT_RESTORE_ADB=1
TESTED_FIRMWARE=I610UEU2AZF3

# Filled by owned_read.
OWNED_SINCE=
OWNED_ADB=0

# Send one line to the supervisor without blocking when the FIFO has no reader.
# A plain write would wait forever on a stale FIFO left by a killed worker.
fifo_send() {
  [ -p "$FIFO" ] || return 1
  ( exec 8<>"$FIFO" 2>/dev/null && printf '%s\n' "$1" >&8 2>/dev/null )
}

module_version() {
  sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1
}

say() {
  [ -d "$STATE" ] || return 0
  printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >>"$LOG" 2>/dev/null || true
}

model() { getprop ro.product.model 2>/dev/null; }
firmware() { getprop ro.build.version.incremental 2>/dev/null; }

load_conf() {
  APPS=$DEFAULT_APPS
  OFF_SECONDS=$DEFAULT_OFF_SECONDS
  TICK=$DEFAULT_TICK
  RESTORE_ADB=$DEFAULT_RESTORE_ADB
  [ -f "$CONF" ] || return 0
  _cr=$(printf '\r')
  while IFS='=' read -r _k _v; do
    # A config edited on a PC may have CRLF endings. Drop a trailing CR so a
    # pattern such as dev.chronolink.client* keeps matching.
    case "$_v" in
      *"$_cr") _v=${_v%?} ;;
    esac
    case "$_k" in
      APPS)
        _v=${_v#\"}
        _v=${_v%\"}
        APPS=$_v
        ;;
      OFF_SECONDS)
        case "$_v" in
          ''|*[!0-9]*) ;;
          *) OFF_SECONDS=$_v ;;
        esac
        ;;
      TICK)
        case "$_v" in
          ''|*[!0-9]*) ;;
          *) TICK=$_v ;;
        esac
        ;;
      RESTORE_ADB)
        case "$_v" in
          0|1) RESTORE_ADB=$_v ;;
        esac
        ;;
    esac
  done <"$CONF"
  if [ "$OFF_SECONDS" -lt "$MIN_OFF_SECONDS" ]; then OFF_SECONDS=$MIN_OFF_SECONDS; fi
  if [ "$OFF_SECONDS" -gt "$MAX_OFF_SECONDS" ]; then OFF_SECONDS=$MAX_OFF_SECONDS; fi
  if [ "$TICK" -lt "$MIN_TICK" ]; then TICK=$MIN_TICK; fi
  if [ "$TICK" -gt "$MAX_TICK" ]; then TICK=$MAX_TICK; fi
  _clean=
  for _pat in $APPS; do
    case "$_pat" in
      [A-Za-z]*) ;;
      *) continue ;;
    esac
    case "$_pat" in
      *[!A-Za-z0-9._*-]*) continue ;;
    esac
    _clean="$_clean $_pat"
  done
  APPS=${_clean# }
  [ -z "$APPS" ] && APPS=$DEFAULT_APPS
  return 0
}

matches_apps() {
  _pkg=$1
  for _pat in $APPS; do
    case "$_pkg" in $_pat) return 0 ;; esac
  done
  return 1
}

line_matches_target() {
  _line=$1
  for _pat in $APPS; do
    case "$_line" in *$_pat*) return 0 ;; esac
  done
  return 1
}

# Match a concrete package in the event formats used by Android 14. Exact
# boundaries avoid clearing another package whose name starts the same way.
line_mentions_package() {
  _line=$1
  _pkg=$2
  case "$_line" in
    *",$_pkg,"*|*",$_pkg/"*|*" u"[0-9]*" $_pkg/"*|*":$_pkg}"*) return 0 ;;
  esac
  return 1
}

# True when a close event names at least one package that has a session.
session_in_line() {
  for _pkg in $(session_list); do
    if line_mentions_package "$1" "$_pkg"; then
      return 0
    fi
  done
  return 1
}

# Prints the package of every top-resumed or focused activity. On this build an
# immersive app appears as topResumedActivity=. The home environment appears as
# topResumedActivity= plus ResumedActivity:/mFocusedApp=. Some home states also
# show the SystemUI visibility barrier alongside the home activity.
foreground_packages() {
  dumpsys activity activities 2>/dev/null \
    | grep -E '(topResumedActivity=|ResumedActivity: |mFocusedApp=)ActivityRecord[{]' \
    | sed -n 's/.*ActivityRecord{[^ ]* u[0-9][0-9]* \([^ /}]*\)\/.*/\1/p' \
    | sort -u
}

foreground_targets() {
  _found=0
  for _pkg in $(foreground_packages); do
    if matches_apps "$_pkg"; then
      printf '%s\n' "$_pkg"
      _found=1
    fi
  done
  [ "$_found" = 1 ]
}

foreground_target() {
  for _pkg in $(foreground_packages); do
    if matches_apps "$_pkg"; then
      printf '%s\n' "$_pkg"
      return 0
    fi
  done
  return 1
}

# Session files are one empty-ish marker per package under the volatile state
# directory. A session survives backgrounding and ends only when the app closes.
session_path() {
  case "$1" in
    [A-Za-z]*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *[!A-Za-z0-9._-]*) return 1 ;;
  esac
  printf '%s/session.%s\n' "$STATE" "$1"
}

session_write() {
  [ -d "$STATE" ] || return 1
  _path=$(session_path "$1") || return 1
  # Keep the temporary name out of the session.* glob so a crashed write can
  # never appear as an active session.
  _tmp=$STATE/.session.$1.tmp
  printf 'pkg=%s\n' "$1" >"$_tmp" 2>/dev/null || return 1
  mv -f "$_tmp" "$_path" 2>/dev/null || {
    rm -f "$_tmp" 2>/dev/null
    return 1
  }
  return 0
}

session_exists() {
  _path=$(session_path "$1") || return 1
  [ -f "$_path" ]
}

session_clear() {
  _path=$(session_path "$1") || return 1
  rm -f "$_path" 2>/dev/null || return 1
  return 0
}

session_list() {
  [ -d "$STATE" ] || return 0
  set +f
  for _f in "$STATE"/session.*; do
    [ -f "$_f" ] || continue
    printf '%s\n' "${_f##*/session.}"
  done
  set -f
  return 0
}

prune_sessions() {
  for _pkg in $(session_list); do
    if ! matches_apps "$_pkg"; then
      session_clear "$_pkg" || true
      say "session dropped for $_pkg. App is no longer in the list"
    fi
  done
}

# Wi-Fi state. cmd wifi status reports the framework state. The global setting
# is persisted by WifiManager and is checked alongside it before and after a
# cycle so a command that returns early cannot hide a still-disabled radio.
wifi_setting() {
  settings get global wifi_on 2>/dev/null | tr -d '\r\n '
}

wifi_mode() {
  _w=$(cmd wifi status 2>/dev/null | head -n 1 | tr -d '\r')
  case "$_w" in
    'Wifi is enabled'*) printf 'enabled\n' ;;
    'Wifi is disabled'*) printf 'disabled\n' ;;
    *) printf 'unknown\n' ;;
  esac
}

wifi_ready() {
  [ "$(wifi_mode)" = enabled ] && [ "$(wifi_setting)" = 1 ]
}

wifi_network_ready() {
  ip -4 -o addr show dev wlan0 2>/dev/null | grep -q ' inet '
}

# Android's wireless debugging toggle. AdbService watches the global setting
# and restarts adbd's TLS server when the value changes.
adb_wifi_setting() {
  settings get global adb_wifi_enabled 2>/dev/null | tr -d '\r\n '
}

adb_wifi_enabled() {
  [ "$(adb_wifi_setting)" = 1 ]
}

adb_wifi_ready() {
  [ "$(adb_wifi_setting)" = 1 ] || return 1
  [ "$(getprop persist.adb.tls_server.enable 2>/dev/null)" = 1 ] || return 1
  [ "$(getprop init.svc.adbd 2>/dev/null)" = running ] || return 1
  case "$(getprop service.adb.tls.port 2>/dev/null)" in
    ''|-1|0) return 1 ;;
  esac
  return 0
}

owned_read() {
  OWNED_SINCE=
  OWNED_ADB=0
  [ -f "$OWNED" ] || return 1
  while IFS='=' read -r _k _v; do
    case "$_k" in
      since) OWNED_SINCE=$_v ;;
      adb_wifi)
        case "$_v" in
          0|1) OWNED_ADB=$_v ;;
        esac
        ;;
    esac
  done <"$OWNED"
  return 0
}

owned_write() {
  _adb=${1:-0}
  case "$_adb" in
    0|1) ;;
    *) _adb=0 ;;
  esac
  [ -d "$DATA" ] || mkdir -p "$DATA" 2>/dev/null || return 1
  _tmp=$OWNED.tmp
  {
    printf 'was=enabled\n'
    printf 'since=%s\n' "$(date +%s)"
    printf 'adb_wifi=%s\n' "$_adb"
  } >"$_tmp" 2>/dev/null || return 1
  mv -f "$_tmp" "$OWNED" 2>/dev/null || {
    rm -f "$_tmp" 2>/dev/null
    return 1
  }
  return 0
}

owned_clear() {
  rm -f "$OWNED" 2>/dev/null || true
}

# Re-enable wireless debugging only when it was enabled before the cycle.
# Wait for Wi-Fi to reconnect first so Android can verify the trusted network
# and start adbd's TLS listener after the global setting changes.
restore_adb_wifi() {
  _i=0
  while [ "$_i" -lt 20 ]; do
    if wifi_network_ready; then break; fi
    sleep 1
    _i=$((_i + 1))
  done
  if ! wifi_network_ready; then
    say "network is not ready. Wireless ADB restore pending"
    return 1
  fi
  _i=0
  while [ "$_i" -lt 15 ]; do
    if adb_wifi_ready; then
      say "wireless ADB enabled (verified)"
      return 0
    fi
    if [ "$_i" -eq 0 ] || [ $((_i % 5)) -eq 0 ]; then
      if [ "$(adb_wifi_setting)" = 1 ]; then
        settings put global adb_wifi_enabled 0 >/dev/null 2>&1 || true
        sleep 0.5
      fi
      settings put global adb_wifi_enabled 1 >/dev/null 2>&1 || true
    fi
    sleep 1
    _i=$((_i + 1))
  done
  if adb_wifi_ready; then
    say "wireless ADB enabled (verified)"
    return 0
  fi
  say "wireless ADB did not verify enabled"
  return 1
}

# Re-enable Wi-Fi only when the module disabled it. Clear the ownership marker
# only after Wi-Fi and any optional wireless ADB restore both verify.
restore_owned() {
  owned_read || return 0
  say "restoring Wi-Fi enabled"
  _i=0
  while [ "$_i" -lt 15 ]; do
    if wifi_ready; then break; fi
    if [ "$_i" -eq 0 ] || [ $((_i % 3)) -eq 0 ]; then
      cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
    fi
    sleep 1
    _i=$((_i + 1))
  done
  if ! wifi_ready; then
    say "Wi-Fi did not verify enabled. Keeping ownership marker"
    return 1
  fi
  say "Wi-Fi enabled (verified)"
  if [ "$OWNED_ADB" = 1 ]; then
    if ! restore_adb_wifi; then
      say "wireless ADB restore pending. Keeping ownership marker"
      return 1
    fi
  fi
  owned_clear
  return 0
}

cycle_wifi() {
  _why=$1
  if owned_read; then
    say "pending Wi-Fi restore before cycle ($_why)"
    if ! restore_owned; then
      say "cannot start cycle while restore is pending"
      return 1
    fi
  fi
  if [ "$(wifi_mode)" != enabled ]; then
    say "Wi-Fi is not enabled. Skipping cycle ($_why)"
    return 0
  fi
  _adb=0
  if [ "$RESTORE_ADB" = 1 ] && adb_wifi_enabled; then
    _adb=1
  fi
  if ! owned_write "$_adb"; then
    say "cannot write ownership marker. Not cycling"
    return 1
  fi
  say "cycling Wi-Fi off for ${OFF_SECONDS}s ($_why)"
  if ! cmd wifi set-wifi-enabled disabled >/dev/null 2>&1; then
    say "Wi-Fi disable command failed. Ensuring enabled"
    restore_owned || true
    return 1
  fi
  sleep "$OFF_SECONDS"
  if restore_owned; then
    say "Wi-Fi cycle complete ($_why)"
    return 0
  fi
  return 1
}

# Print a process command line without letting a reused pid that is mid-exec
# block the caller on /proc/<pid>/cmdline. A normal read is immediate.
cmdline_of() {
  timeout 1 tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null
}

supervisor_pid() {
  [ -f "$PIDFILE" ] || return 0
  _p=$(cat "$PIDFILE" 2>/dev/null || true)
  case "$_p" in ''|*[!0-9]*) return 0 ;; esac
  [ -r "/proc/$_p/cmdline" ] || return 0
  _c=$(cmdline_of "$_p")
  # Accept this module's installed, staging, or caller directory. Another
  # module's supervisor does not match.
  case "$_c" in
    *"$SUP_PAT"*) printf '%s\n' "$_p" ;;
  esac
}

# True if a supervisor for this module is running, with or without a pid file.
# Used where "nothing of ours is left" must be proven, not assumed.
supervisor_alive() {
  [ -n "$(supervisor_pid)" ] && return 0
  pgrep -f "$SUP_PAT" >/dev/null 2>&1
}

kill_verified() {
  _pid=$1
  _kind=$2
  case "$_pid" in ''|*[!0-9]*) return 0 ;; esac
  [ -r "/proc/$_pid/cmdline" ] || return 0
  _cmd=$(cmdline_of "$_pid")
  case "$_kind" in
    logcat)
      case "$_cmd" in
        *logcat*-b*events*am_proc_died*wm_task_removed*) kill -9 "$_pid" 2>/dev/null || true ;;
      esac
      ;;
    ticker)
      case "$_cmd" in
        *"$SUP_PAT"*) kill -9 "$_pid" 2>/dev/null || true ;;
      esac
      ;;
    sleep)
      case "$_cmd" in
        sleep*) kill -9 "$_pid" 2>/dev/null || true ;;
      esac
      ;;
  esac
  return 0
}

start_worker() {
  _model=$(model)
  case "$_model" in
    SM-I610*) ;;
    '')
      # A late-load service can race the product properties. Do not disable the
      # module for an empty read. The next service or Action retries.
      say "cannot read product model. Not starting"
      echo "cannot read product model. Not starting" >&2
      return 1
      ;;
    *)
      say "unsupported product model: $_model"
      echo "unsupported product model: $_model" >&2
      : >"$MODDIR/disable" 2>/dev/null || true
      return 1
      ;;
  esac
  mkdir -p "$DATA" 2>/dev/null || return 1
  if [ ! -f "$CONF" ]; then
    cp "$MODDIR/config.default.conf" "$CONF" 2>/dev/null || return 1
    chmod 0644 "$CONF" 2>/dev/null || true
  fi
  mkdir -p "$STATE" 2>/dev/null || return 1
  _p=$(supervisor_pid)
  [ -n "$_p" ] && return 0
  if ! mkdir "$LOCK" 2>/dev/null; then
    _i=0
    while [ "$_i" -lt 10 ]; do
      _p=$(supervisor_pid)
      [ -n "$_p" ] && return 0
      sleep 0.5
      _i=$((_i + 1))
    done
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || return 0
  fi
  # Re-check under the start lock. Another start may have won the race.
  _p=$(supervisor_pid)
  if [ -n "$_p" ]; then
    rm -rf "$LOCK"
    return 0
  fi
  # Recover a supervisor or ticker left behind when a pid file was lost. Wake
  # it with quit and wait. Its cleanup removes the FIFO and pid file and must
  # finish before a replacement starts.
  if supervisor_alive; then
    fifo_send quit || true
    _i=0
    while supervisor_alive && [ "$_i" -lt 15 ]; do
      sleep 0.2
      _i=$((_i + 1))
    done
    if supervisor_alive; then
      pkill -f "$SUP_PAT" 2>/dev/null || true
      _i=0
      while supervisor_alive && [ "$_i" -lt 30 ]; do
        sleep 0.5
        _i=$((_i + 1))
      done
    fi
    if supervisor_alive; then
      pkill -9 -f "$SUP_PAT" 2>/dev/null || true
      sleep 0.5
    fi
  fi
  setsid sh "$MODDIR/supervisor.sh" </dev/null >/dev/null 2>&1 &
  return 0
}

stop_worker() {
  _p=$(supervisor_pid)
  if [ -n "$_p" ]; then
    say "stopping supervisor (pid $_p)"
  fi
  # A line in the FIFO wakes the main loop immediately. TERM alone waits for a
  # blocking read to return, which can take up to one tick.
  fifo_send quit || true
  if [ -n "$_p" ]; then
    # Give the graceful path a few seconds. Only then signal, so a normal stop
    # does not run cleanup twice.
    _i=0
    while [ -d "/proc/$_p" ] && [ "$_i" -lt 15 ]; do
      sleep 0.2
      _i=$((_i + 1))
    done
    if [ -d "/proc/$_p" ]; then
      kill -TERM "$_p" 2>/dev/null || true
      _i=0
      while [ -d "/proc/$_p" ] && [ "$_i" -lt 30 ]; do
        sleep 0.5
        _i=$((_i + 1))
      done
      [ -d "/proc/$_p" ] && kill -KILL "$_p" 2>/dev/null || true
    fi
  fi
  for _f in "$STATE/logcat.pid" "$STATE/tick.pid" "$STATE/tick-sleep.pid"; do
    [ -f "$_f" ] || continue
    _q=$(cat "$_f" 2>/dev/null || true)
    case "$_f" in
      */logcat.pid) kill_verified "$_q" logcat ;;
      */tick.pid) kill_verified "$_q" ticker ;;
      */tick-sleep.pid) kill_verified "$_q" sleep ;;
    esac
  done
  pkill -f "$SUP_PAT" 2>/dev/null || true
  # Remove any leftover supervisor or ticker and wait for it to disappear
  # before proving stock.
  _i=0
  while supervisor_alive && [ "$_i" -lt 30 ]; do
    sleep 0.5
    _i=$((_i + 1))
  done
  if supervisor_alive; then
    pkill -9 -f "$SUP_PAT" 2>/dev/null || true
    sleep 0.5
  fi
  restore_owned || true
  rm -f "$PIDFILE" 2>/dev/null || true
  rm -rf "$LOCK" 2>/dev/null || true
  # Keep the log when the restore did not verify, so the next status or off can
  # show why. A clean stop removes the volatile directory.
  [ -e "$OWNED" ] || rm -rf "$STATE" 2>/dev/null || true
  ! supervisor_alive && [ ! -e "$OWNED" ]
}

is_stock() {
  ! supervisor_alive &&
    [ ! -e "$OWNED" ] &&
    [ ! -e "$STATE" ]
}
