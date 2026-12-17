#!/system/bin/sh
# Shared paths and helpers for gxr_headtracking_auto. Sourced by the lifecycle
# scripts, never executed directly. The caller sets MODDIR before sourcing.

# The app list is a set of shell globs. Disable pathname expansion so a pattern
# such as dev.chronolink.client* or a stray * can never expand into file names.
set -f

# Resolve a relative invocation to an absolute module directory. The Manager
# uses an absolute path, but a CLI call from the module directory must not leave
# a supervisor whose cmdline is ./supervisor.sh and cannot be found again.
[ -n "$MODDIR" ] || MODDIR=.
case "$MODDIR" in
  /*) ;;
  *) MODDIR=$(cd "$MODDIR" 2>/dev/null && pwd) || MODDIR=. ;;
esac

ID=gxr_headtracking_auto
# Match this module's supervisor in the installed directory, a staging copy, or
# the caller's own directory. The installed and staging paths end in the module
# id, so one pattern covers both and still cannot match another module.
case "$MODDIR" in
  */"$ID") SUP_PAT="/$ID/supervisor.sh" ;;
  *) SUP_PAT="$MODDIR/supervisor.sh" ;;
esac
# Volatile state: pid, lock, live log and the event FIFO. /dev is tmpfs, so a
# cold boot clears all of it and a stale guard cannot survive.
STATE=${STATE:-/dev/.headtracking-auto}
LOG=$STATE/service.log
PIDFILE=$STATE/service.pid
LOCK=$STATE/start.lock
FIFO=$STATE/events
# Persistent state: config and the ownership marker.
DATA=${DATA:-/data/adb/headtracking-auto}
CONF=$DATA/config.conf
OWNED=$DATA/owned.state

FALLBACK_POINTER=7
DEFAULT_TICK=30
MAX_TICK=300
TESTED_FIRMWARE=I610UEU2AZF3
DEFAULT_APPS="dev.chronolink.client*"

# Filled by owned_read.
OWN_PKG=
OWN_ORIG=
OWN_OVERRIDE=0
OWN_SINCE=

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
  TICK=$DEFAULT_TICK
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
      TICK)
        case "$_v" in
          ''|*[!0-9]*) ;;
          *) TICK=$_v ;;
        esac
        ;;
    esac
  done <"$CONF"
  [ "$TICK" -lt 5 ] 2>/dev/null && TICK=5
  [ "$TICK" -gt "$MAX_TICK" ] 2>/dev/null && TICK=$MAX_TICK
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

target_running() {
  for _pat in $APPS; do
    # Strip a trailing * first, then truncate at the first remaining wildcard.
    # pgrep matches the full command line, not just the process name, so a
    # prefix glob such as com.example.* still finds com.example.app.
    _lit=${_pat%'*'}
    while :; do
      case "$_lit" in
        *'*'*) _lit=${_lit%%'*'*} ;;
        *'?'*) _lit=${_lit%%'?'*} ;;
        *'['*) _lit=${_lit%%'['*} ;;
        *) break ;;
      esac
    done
    [ -n "$_lit" ] || continue
    pgrep -f "$_lit" >/dev/null 2>&1 && return 0
  done
  return 1
}

process_alive() {
  _want=$1
  [ -n "$_want" ] || return 1
  [ -n "$(pidof "$_want" 2>/dev/null)" ]
}

# Prints the package of every top-resumed or focused activity. On this build an
# immersive app appears as topResumedActivity=. The home environment appears as
# topResumedActivity= plus ResumedActivity:/mFocusedApp=.
foreground_packages() {
  dumpsys activity activities 2>/dev/null \
    | grep -E '(topResumedActivity=|ResumedActivity: |mFocusedApp=)ActivityRecord[{]' \
    | sed -n 's/.*ActivityRecord{[^ ]* u[0-9][0-9]* \([^ /}]*\)\/.*/\1/p' \
    | sort -u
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

pointer_get() {
  _v=$(settings --user 0 get system input_pointer 2>/dev/null | tr -d '\r\n ')
  case "$_v" in ''|null|NULL) return 1 ;; esac
  case "$_v" in *[!0-9]*) return 1 ;; esac
  printf '%s\n' "$_v"
}

pointer_put() {
  settings --user 0 put system input_pointer "$1" >/dev/null 2>&1
}

pointer_label() {
  case "$1" in
    0) printf 'unknown' ;;
    1) printf 'hand aiming' ;;
    5) printf 'eye aiming' ;;
    6) printf 'hand + eye aiming' ;;
    7) printf 'HMD fallback' ;;
    *) printf 'pointer %s' "$1" ;;
  esac
}

owned_read() {
  OWN_PKG=
  OWN_ORIG=
  OWN_OVERRIDE=0
  OWN_SINCE=
  [ -f "$OWNED" ] || return 1
  while IFS='=' read -r _k _v; do
    case "$_k" in
      pkg) OWN_PKG=$_v ;;
      orig_pointer) OWN_ORIG=$_v ;;
      user_override) OWN_OVERRIDE=$_v ;;
      since) OWN_SINCE=$_v ;;
    esac
  done <"$OWNED"
  return 0
}

owned_write() {
  _pkg=$1
  _orig=$2
  _ov=${3:-0}
  [ -d "$DATA" ] || mkdir -p "$DATA" 2>/dev/null || return 1
  _tmp=$OWNED.tmp
  {
    printf 'pkg=%s\n' "$_pkg"
    printf 'orig_pointer=%s\n' "$_orig"
    printf 'user_override=%s\n' "$_ov"
    printf 'since=%s\n' "$(date +%s)"
  } >"$_tmp" 2>/dev/null || return 1
  mv -f "$_tmp" "$OWNED" 2>/dev/null || {
    rm -f "$_tmp" 2>/dev/null
    return 1
  }
  return 0
}

owned_mark_override() {
  [ -n "$OWN_PKG" ] || return 1
  [ -n "$OWN_ORIG" ] || return 1
  owned_write "$OWN_PKG" "$OWN_ORIG" 1
}

owned_clear() {
  rm -f "$OWNED" 2>/dev/null || true
}

apply_fallback() {
  _pkg=$1
  _orig=${2:-}
  if [ -z "$_orig" ]; then
    _orig=$(pointer_get) || {
      say "cannot read input_pointer; not applying"
      return 1
    }
  fi
  if [ "$_orig" = "$FALLBACK_POINTER" ]; then
    say "already HMD fallback; not taking ownership"
    return 0
  fi
  case "$_orig" in
    0|[1-9]|10|11) ;;
    *)
      say "unexpected input_pointer=$_orig; not applying"
      return 1
      ;;
  esac
  owned_write "$_pkg" "$_orig" 0 || {
    say "cannot write ownership state; not applying"
    return 1
  }
  if ! pointer_put "$FALLBACK_POINTER"; then
    say "input_pointer write failed; not applying"
    owned_clear
    return 1
  fi
  _now=$(pointer_get || printf '?')
  if [ "$_now" = "$FALLBACK_POINTER" ]; then
    say "applied HMD fallback for $_pkg (input_pointer $_orig -> $FALLBACK_POINTER)"
  else
    say "wrote input_pointer=$FALLBACK_POINTER for $_pkg; readback $_now"
  fi
  return 0
}

restore_owned() {
  owned_read || return 0
  if [ "$OWN_OVERRIDE" = 1 ]; then
    say "input_pointer changed outside the module; leaving it as is"
    owned_clear
    return 0
  fi
  case "$OWN_ORIG" in
    0|[1-9]|10|11) ;;
    *)
      say "ownership marker has invalid original pointer '$OWN_ORIG'; keeping it"
      return 1
      ;;
  esac
  _cur=$(pointer_get) || {
    say "cannot read input_pointer; keeping ownership for retry"
    return 1
  }
  if [ "$_cur" != "$FALLBACK_POINTER" ]; then
    say "input_pointer is $_cur, not fallback; leaving it as is"
    owned_clear
    return 0
  fi
  if ! pointer_put "$OWN_ORIG"; then
    say "restore write failed for input_pointer=$OWN_ORIG"
    return 1
  fi
  _now=$(pointer_get || printf '?')
  if [ "$_now" = "$OWN_ORIG" ]; then
    say "restored input_pointer $OWN_ORIG (readback $_now)"
    owned_clear
    return 0
  fi
  say "restore readback $_now != $OWN_ORIG; keeping ownership for retry"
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
        *logcat*-b*events*am_proc_start*wm_task_removed*) kill -9 "$_pid" 2>/dev/null || true ;;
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
      say "cannot read product model; not starting"
      echo "cannot read product model; not starting" >&2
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
