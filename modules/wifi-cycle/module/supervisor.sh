#!/system/bin/sh
# Event-driven worker for gxr_wifi_cycle.
#
# One filtered logcat reader feeds a FIFO. The main loop reads that FIFO and
# acts only when an activity event mentions one of the configured apps.
# A slow ticker checks worker health, trims the log and retries any pending
# Wi-Fi restore.

MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"

# A relative invocation leaves a cmdline such as ./supervisor.sh that start and
# stop cannot find again. Re-exec by absolute path before taking the pid file.
case "$MODDIR" in
  /*)
    case "$0" in
      /*) ;;
      *) exec sh "$MODDIR/supervisor.sh" "$@" ;;
    esac
    ;;
  *)
    echo "cannot resolve the module directory" >&2
    exit 1
    ;;
esac

mkdir -p "$STATE" 2>/dev/null || exit 1
chmod 0755 "$STATE" 2>/dev/null || true
printf '%s\n' $$ >"$PIDFILE" 2>/dev/null || exit 1
rm -rf "$LOCK" 2>/dev/null || true
load_conf
say "supervisor start pid $$ APPS=$APPS OFF_SECONDS=$OFF_SECONDS TICK=$TICK"
_fw=$(firmware)
if [ -n "$_fw" ] && [ "$_fw" != "$TESTED_FIRMWARE" ]; then
  say "note: firmware $_fw is untested. This build was validated on $TESTED_FIRMWARE"
fi

rm -f "$FIFO" 2>/dev/null || true
if ! mkfifo "$FIFO" 2>/dev/null; then
  say "mkfifo $FIFO failed. Exiting"
  rm -f "$PIDFILE"
  rm -rf "$STATE"
  exit 1
fi
chmod 0600 "$FIFO" 2>/dev/null || true

LOGCAT_PID=
TICK_PID=
SUPERVISOR_PID=$$
CONF_M=$(stat -c '%Y.%s' "$CONF" 2>/dev/null || true)

start_logcat() {
  logcat -b events -v brief -T 1 -s \
    am_proc_died wm_set_resumed_activity wm_on_resume_called \
    wm_on_top_resumed_gained_called wm_finish_activity wm_task_removed \
    >"$FIFO" 2>/dev/null &
  LOGCAT_PID=$!
  printf '%s\n' "$LOGCAT_PID" >"$STATE/logcat.pid" 2>/dev/null || true
}

start_ticker() {
  (
    while :; do
      # Track the sleep child so cleanup can stop it before the next tick.
      sleep "$TICK" &
      _sleep=$!
      printf '%s\n' "$_sleep" >"$STATE/tick-sleep.pid" 2>/dev/null || true
      wait "$_sleep" 2>/dev/null || true
      kill -0 "$SUPERVISOR_PID" 2>/dev/null || exit 0
      printf 'tick\n' >"$FIFO" 2>/dev/null
    done
  ) &
  TICK_PID=$!
  printf '%s\n' "$TICK_PID" >"$STATE/tick.pid" 2>/dev/null || true
}

cleanup() {
  say "supervisor stopping"
  restore_owned || true
  # Verify identity before signalling. cmdline_of is bounded, so a reused pid
  # cannot stall the exit.
  [ -n "$LOGCAT_PID" ] && kill_verified "$LOGCAT_PID" logcat
  [ -n "$TICK_PID" ] && kill_verified "$TICK_PID" ticker
  _tsp=$(cat "$STATE/tick-sleep.pid" 2>/dev/null || true)
  [ -n "$_tsp" ] && kill_verified "$_tsp" sleep
  exec 3<&- 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
  rm -f "$FIFO" "$PIDFILE" "$STATE/logcat.pid" "$STATE/tick.pid" "$STATE/tick-sleep.pid" 2>/dev/null || true
  [ -e "$OWNED" ] || rm -rf "$STATE" 2>/dev/null || true
  exit 0
}
trap cleanup TERM INT HUP

# fd 9 keeps a writer open so a quiet FIFO never returns EOF to the read fd.
# fd 3 is the line reader. Opening fd 9 read-write does not block.
exec 9<>"$FIFO" 2>/dev/null || {
  say "cannot open $FIFO for write"
  rm -f "$PIDFILE"
  rm -rf "$STATE"
  exit 1
}
exec 3<"$FIFO" 2>/dev/null || {
  say "cannot open $FIFO for read"
  rm -f "$PIDFILE"
  rm -rf "$STATE"
  exit 1
}

check_conf() {
  _m=$(stat -c '%Y.%s' "$CONF" 2>/dev/null || true)
  if [ "$_m" != "$CONF_M" ]; then
    CONF_M=$_m
    load_conf
    prune_sessions
    say "config reloaded: APPS=$APPS OFF_SECONDS=$OFF_SECONDS TICK=$TICK"
  fi
}

trim_log() {
  _size=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
  if [ "$_size" -gt 131072 ]; then
    : >"$LOG"
  fi
  return 0
}

reconcile_startup() {
  if owned_read; then
    say "pending Wi-Fi restore marker found at startup"
    restore_owned || say "startup Wi-Fi restore is still pending"
  fi
  # Session files are volatile. Start each daemon run with the current
  # foreground as the only active session so a stale marker from a killed
  # worker cannot hide a later launch.
  for _pkg in $(session_list); do
    session_clear "$_pkg" || true
  done
  for _pkg in $(foreground_targets 2>/dev/null || true); do
    if session_write "$_pkg"; then
      say "startup: $_pkg is already foreground. Session recorded without cycling"
    fi
  done
}

reconcile_enter() {
  _fg=$(foreground_target 2>/dev/null || true)
  if [ -z "$_fg" ]; then
    return 0
  fi
  if session_exists "$_fg"; then
    return 0
  fi
  if session_write "$_fg"; then
    say "app foreground: $_fg. Session start"
  else
    say "cannot write session state for $_fg. Not cycling"
    return 1
  fi
  cycle_wifi "app $_fg" || true
  return 0
}

reconcile_exit() {
  _evt=$1
  # A finish event can be an internal activity transition. Give the window
  # manager a moment, then keep the session if that package is still foreground.
  sleep 1
  _fgs=$(foreground_targets 2>/dev/null || true)
  for _pkg in $(session_list); do
    if ! line_mentions_package "$_evt" "$_pkg"; then
      continue
    fi
    _keep=0
    for _g in $_fgs; do
      if [ "$_g" = "$_pkg" ]; then
        _keep=1
        break
      fi
    done
    if [ "$_keep" = 0 ]; then
      session_clear "$_pkg" || true
      say "session ended for $_pkg"
    fi
  done
}

handle_event() {
  _line=$1
  case "$_line" in
    *wm_finish_activity*|*wm_task_removed*|*am_proc_died*)
      if line_matches_target "$_line" && session_in_line "$_line"; then
        reconcile_exit "$_line"
      fi
      ;;
    *wm_set_resumed_activity*|*wm_on_resume_called*|*wm_on_top_resumed_gained_called*)
      line_matches_target "$_line" && reconcile_enter
      ;;
  esac
}

# On a cold boot root is available before the platform and the Wi-Fi service.
# Wait for boot completion and a usable wifi command before the first check.
_i=0
while [ "$_i" -lt 120 ]; do
  [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] && break
  sleep 1
  _i=$((_i + 1))
done
_i=0
while [ "$_i" -lt 60 ]; do
  [ "$(wifi_mode)" != unknown ] && break
  sleep 1
  _i=$((_i + 1))
done

reconcile_startup
start_logcat
start_ticker

while IFS= read -r _line <&3; do
  if [ -f "$MODDIR/disable" ]; then
    say "disable marker found. Stopping"
    cleanup
  fi
  case "$_line" in
    quit) cleanup ;;
    tick)
      check_conf
      trim_log
      if owned_read; then
        restore_owned || true
      fi
      ;;
    reload)
      load_conf
      CONF_M=$(stat -c '%Y.%s' "$CONF" 2>/dev/null || true)
      prune_sessions
      trim_log
      say "config reloaded: APPS=$APPS OFF_SECONDS=$OFF_SECONDS TICK=$TICK"
      ;;
    cycle)
      cycle_wifi "manual" || true
      ;;
    *) handle_event "$_line" ;;
  esac
  if [ -n "$LOGCAT_PID" ] && ! kill -0 "$LOGCAT_PID" 2>/dev/null; then
    say "logcat reader died. Restarting"
    start_logcat
  fi
  if [ -n "$TICK_PID" ] && ! kill -0 "$TICK_PID" 2>/dev/null; then
    say "ticker died. Restarting"
    start_ticker
  fi
done

cleanup
