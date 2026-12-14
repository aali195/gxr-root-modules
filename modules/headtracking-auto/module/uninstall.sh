#!/system/bin/sh
# Runs at the next boot before Android services. The reboot has already stopped
# the daemon and cleared /dev. If the module still owned the fallback when it
# was removed, leave a one-shot boot-completed restore, because settings writes
# need the framework. Then remove the persistent directory.
OWNED=/data/adb/headtracking-auto/owned.state
RESTORE=/data/adb/boot-completed.d/gxr_headtracking_auto-restore.sh

if [ -f "$OWNED" ]; then
  _orig=$(sed -n 's/^orig_pointer=//p' "$OWNED" 2>/dev/null | head -n 1)
  _ov=$(sed -n 's/^user_override=//p' "$OWNED" 2>/dev/null | head -n 1)
  case "$_orig" in
    0|[1-9]|10|11) ;;
    *) _orig= ;;
  esac
  if [ -n "$_orig" ] && [ "$_ov" != 1 ] && [ "$_orig" != 7 ]; then
    mkdir -p /data/adb/boot-completed.d 2>/dev/null || true
    cat >"$RESTORE" 2>/dev/null <<EOF
#!/system/bin/sh
# One-shot restore left by gxr_headtracking_auto uninstall.
_orig=$_orig
_i=0
while [ "\$_i" -lt 30 ]; do
  _cur=\$(settings --user 0 get system input_pointer 2>/dev/null | tr -d '\r\n ')
  case "\$_cur" in
    ''|null|NULL) ;;
    *)
      [ "\$_cur" = 7 ] && settings --user 0 put system input_pointer "\$_orig" >/dev/null 2>&1
      break
      ;;
  esac
  sleep 1
  _i=\$((_i + 1))
done
rm -f /data/adb/boot-completed.d/gxr_headtracking_auto-restore.sh
EOF
    chmod 0755 "$RESTORE" 2>/dev/null || true
  fi
fi

rm -rf /data/adb/headtracking-auto
exit 0
