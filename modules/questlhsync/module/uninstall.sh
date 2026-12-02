#!/system/bin/sh
# Runs at the next boot before Android services; a reboot has already stopped
# the supervisor. Remove the runtime state that needs no framework support.
pkill -x lhsyncd 2>/dev/null
pkill -x lhsight-gxr 2>/dev/null
rm -rf /dev/.questlhsync /data/local/tmp/questlhsync
exit 0
