#!/system/bin/sh
# Event-driven worker for gxr_headtracking_auto.
#
# One filtered logcat reader feeds a FIFO. The main loop reads that FIFO and
# reconciles only when an activity event mentions one of the configured apps.
# A slow ticker is the safety net. There is no polling fallback.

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
say "supervisor start pid $$; APPS=$APPS TICK=$TICK"
_fw=$(firmware)
if [ -n "$_fw" ] && [ "$_fw" != "$TESTED_FIRMWARE" ]; then
  say "note: firmware $_fw is untested; this build was validated on $TESTED_FIRMWARE"
fi

rm -f "$FIFO" 2>/dev/null || true
if ! mkfifo "$FIFO" 2>/dev/null; then
  say "mkfifo $FIFO failed; exiting"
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
    am_proc_start am_proc_died wm_set_resumed_activity wm_on_resume_called \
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
    say "config reloaded: APPS=$APPS TICK=$TICK"
  fi
}

trim_log() {
  _size=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
  if [ "$_size" -gt 131072 ]; then
    : >"$LOG"
  fi
  return 0
}

reconcile() {
  _why=$1

  if owned_read; then
    if ! matches_apps "$OWN_PKG"; then
      say "owned app $OWN_PKG is no longer in the app list; restoring"
      restore_owned
      return
    fi
    if [ "$_why" = exit ]; then
      # A finish/task-removed event can be an internal activity transition
      # (for example Settings redirecting to its dashboard). Give the window
      # manager a moment, then restore only if no configured app is still in
      # the foreground.
      sleep 1
      _fg=$(foreground_target 2>/dev/null || true)
      if [ -n "$_fg" ]; then
        if [ "$_fg" != "$OWN_PKG" ]; then
          _new_orig=$OWN_ORIG
          _new_ov=$OWN_OVERRIDE
          if owned_write "$_fg" "$_new_orig" "$_new_ov"; then
            say "exit event: $_fg is still foreground; tracking it instead of $OWN_PKG"
          fi
        else
          say "exit event for a target but $_fg is still foreground; keeping fallback"
        fi
        return
      fi
      restore_owned
      return
    fi
    _cur=$(pointer_get || printf '')
    if [ -z "$_cur" ]; then
      say "cannot read input_pointer while owned; leaving state"
      return
    fi
    if [ "$_cur" != "$FALLBACK_POINTER" ]; then
      if [ "$_why" = startup ]; then
        if [ "$OWN_OVERRIDE" = 1 ]; then
          say "startup: pointer $_cur is a user override; not reapplying"
          return
        fi
        _fg=$(foreground_target 2>/dev/null || true)
        if [ -n "$_fg" ]; then
          _keep=$OWN_ORIG
          say "startup: pointer $_cur but $_fg is foreground; reapplying fallback"
          owned_clear
          apply_fallback "$_fg" "$_keep"
        else
          say "startup: pointer $_cur and no target foreground; dropping ownership"
          owned_clear
        fi
      else
        say "pointer changed outside the module to $_cur; leaving it for this app session"
        owned_mark_override
      fi
      return
    fi
    if ! process_alive "$OWN_PKG"; then
      _fg=$(foreground_target 2>/dev/null || true)
      if [ -n "$_fg" ]; then
        _new_orig=$OWN_ORIG
        _new_ov=$OWN_OVERRIDE
        if owned_write "$_fg" "$_new_orig" "$_new_ov"; then
          say "owned app $OWN_PKG is gone; tracking $_fg instead"
        fi
        return
      fi
      say "owned app $OWN_PKG is no longer running; restoring"
      restore_owned
      return
    fi
    return
  fi

  [ "$_why" = exit ] && return
  if [ "$_why" = startup ] || [ "$_why" = enter ]; then
    _fg=$(foreground_target 2>/dev/null || true)
    [ -n "$_fg" ] && apply_fallback "$_fg"
    return
  fi
  if target_running; then
    _fg=$(foreground_target 2>/dev/null || true)
    if [ -n "$_fg" ]; then
      apply_fallback "$_fg"
    fi
  fi
}

handle_event() {
  _line=$1
  case "$_line" in
    *wm_finish_activity*|*wm_task_removed*|*am_proc_died*)
      line_matches_target "$_line" && reconcile exit
      ;;
    *am_proc_start*|*wm_set_resumed_activity*|*wm_on_resume_called*|*wm_on_top_resumed_gained_called*)
      line_matches_target "$_line" && reconcile enter
      ;;
  esac
}

# On a cold boot root is available before the settings provider. Wait for the
# platform and for input_pointer to be readable before the first state check.
_i=0
while [ "$_i" -lt 120 ]; do
  [ "$(getprop sys.boot_completed 2>/dev/null)" = 1 ] && break
  sleep 1
  _i=$((_i + 1))
done
_i=0
while [ "$_i" -lt 60 ]; do
  pointer_get >/dev/null 2>&1 && break
  sleep 1
  _i=$((_i + 1))
done

reconcile startup

start_logcat
start_ticker

while IFS= read -r _line <&3; do
  case "$_line" in
    quit) cleanup ;;
    tick)
      check_conf
      trim_log
      reconcile tick
      ;;
    *) handle_event "$_line" ;;
  esac
  if [ -n "$LOGCAT_PID" ] && ! kill -0 "$LOGCAT_PID" 2>/dev/null; then
    say "logcat reader died; restarting"
    start_logcat
  fi
  if [ -n "$TICK_PID" ] && ! kill -0 "$TICK_PID" 2>/dev/null; then
    say "ticker died; restarting"
    start_ticker
  fi
done

cleanup
