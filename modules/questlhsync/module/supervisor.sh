#!/system/bin/sh
# The boot worker: waits for Android, keeps lhsyncd running while the module is
# enabled, and removes the volatile state when it is disabled or removed.
# Started detached by auto.sh; service.sh returns as soon as it is up.
set -u
MODDIR=${0%/*}
[ -d "$MODDIR" ] || MODDIR=.
. "$MODDIR/common.sh"

mkdir -p "$STATE" 2>/dev/null || true
printf '%s\n' "$$" >"$PIDFILE" 2>/dev/null || true
rm -rf "$LOCK" 2>/dev/null || true

cleanup() {
  # lhsyncd stops its reader on a clean exit, but a killed daemon may not have.
  pkill -x lhsight-gxr 2>/dev/null || true
  pkill -x lhsyncd 2>/dev/null || true
  rm -rf "$STATE" "$TMP"
}
trap 'cleanup; exit 1' INT TERM

[ -f "$MODDIR/disable" ] && { cleanup; exit 0; }
[ -f "$MODDIR/remove" ] && { cleanup; exit 0; }

# Enabling can happen before Android finishes booting; the worker waits rather
# than failing, and watches the markers while it waits.
while [ "$(getprop sys.boot_completed 2>/dev/null)" != 1 ]; do
  [ -f "$MODDIR/disable" ] && { cleanup; exit 0; }
  [ -f "$MODDIR/remove" ] && { cleanup; exit 0; }
  sleep 2
done

mkdir -p "$STATE" "$TMP" 2>/dev/null || true
chmod 0755 "$STATE" "$TMP" 2>/dev/null || true
say "supervisor up (pid $$), module $(module_version), firmware $(firmware)"

# One lhsyncd at a time, including one left by an older installed module.
if pidof lhsyncd >/dev/null 2>&1; then
  say "stopping a stale lhsyncd"
  pkill -x lhsyncd 2>/dev/null || true
  i=0
  while pidof lhsyncd >/dev/null 2>&1 && [ "$i" -lt 10 ]; do
    sleep 1
    i=$((i + 1))
  done
fi

backoff=5

while [ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ]; do
  # Action reads the log, so keep one rotation; rotate between daemon runs, not
  # while lhsyncd still has the file open.
  if [ -f "$LOG" ] && [ "$(wc -c <"$LOG" 2>/dev/null || echo 0)" -gt 262144 ]; then
    mv -f "$LOG" "$LOG.old" 2>/dev/null || true
  fi

  started=$(date +%s)
  "$MODDIR/bin/lhsyncd" "$MODDIR" >>"$LOG" 2>&1 &
  dpid=$!

  # Watch the markers while the daemon runs: disabling the module, or the
  # installer calling action.sh off, must stop it without waiting for a reboot.
  while [ -d "/proc/$dpid" ]; do
    if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; then
      kill "$dpid" 2>/dev/null || true
      break
    fi
    sleep 1
  done
  wait "$dpid" 2>/dev/null
  rc=$?

  [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && break
  # 3 is lhsyncd's "another instance holds the ports": back off rather than
  # respawning into the same conflict every five seconds. Other early exits
  # back off exponentially, so a broken reader or a changed QVR ABI cannot
  # spin the daemon and fill the log every five seconds.
  if [ "$rc" = 3 ]; then
    say "another lhsyncd holds the ports; retrying in 30 s"
    sleep 30
    continue
  fi
  ran=$(( $(date +%s) - started ))
  if [ "$rc" != 0 ] || [ "$ran" -lt 10 ]; then
    say "lhsyncd exited ($rc) after ${ran}s; retrying in ${backoff}s"
    sleep "$backoff"
    [ "$backoff" -lt 60 ] && backoff=$((backoff * 2))
    continue
  fi
  backoff=5
  sleep 5
done

say "supervisor down, removing volatile state"
cleanup
exit 0
