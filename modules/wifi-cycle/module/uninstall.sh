#!/system/bin/sh
# Runs at the next boot before Android services. The reboot has already stopped
# the daemon and cleared /dev. If the module still owned a disabled Wi-Fi or
# wireless ADB state when it was removed, leave a one-shot boot-completed
# restore, because cmd wifi and settings need the framework. Then remove the
# persistent directory.
OWNED=/data/adb/wifi-cycle/owned.state
RESTORE=/data/adb/boot-completed.d/gxr_wifi_cycle-restore.sh

if [ -f "$OWNED" ]; then
  _adb=$(sed -n 's/^adb_wifi=//p' "$OWNED" 2>/dev/null | head -n 1)
  case "$_adb" in
    0|1) ;;
    *) _adb=0 ;;
  esac
  mkdir -p /data/adb/boot-completed.d 2>/dev/null || true
  cat >"$RESTORE" 2>/dev/null <<'EOF'
#!/system/bin/sh
# One-shot restore left by gxr_wifi_cycle uninstall.
ADB_WAS=0
_i=0
while [ "$_i" -lt 30 ]; do
  _mode=$(cmd wifi status 2>/dev/null | head -n 1 | tr -d '\r')
  case "$_mode" in
    'Wifi is enabled'*) break ;;
  esac
  cmd wifi set-wifi-enabled enabled >/dev/null 2>&1 || true
  sleep 1
  _i=$((_i + 1))
done
if [ "$ADB_WAS" = 1 ]; then
  _j=0
  while [ "$_j" -lt 20 ]; do
    if ip -4 -o addr show dev wlan0 2>/dev/null | grep -q ' inet '; then break; fi
    sleep 1
    _j=$((_j + 1))
  done
  if ip -4 -o addr show dev wlan0 2>/dev/null | grep -q ' inet '; then
    _k=0
    while [ "$_k" -lt 15 ]; do
      _en=$(settings get global adb_wifi_enabled 2>/dev/null | tr -d '\r\n ')
      _tls=$(getprop persist.adb.tls_server.enable 2>/dev/null)
      _port=$(getprop service.adb.tls.port 2>/dev/null)
      if [ "$_en" = 1 ] && [ "$_tls" = 1 ] && [ -n "$_port" ] && [ "$_port" != -1 ] && [ "$_port" != 0 ]; then
        break
      fi
      settings put global adb_wifi_enabled 1 >/dev/null 2>&1 || true
      sleep 1
      _k=$((_k + 1))
    done
  fi
fi
rm -f /data/adb/boot-completed.d/gxr_wifi_cycle-restore.sh
EOF
  if [ "$_adb" = 1 ]; then
    sed -i 's/^ADB_WAS=0$/ADB_WAS=1/' "$RESTORE" 2>/dev/null || true
  fi
  chmod 0755 "$RESTORE" 2>/dev/null || true
fi

rm -rf /data/adb/wifi-cycle
exit 0
