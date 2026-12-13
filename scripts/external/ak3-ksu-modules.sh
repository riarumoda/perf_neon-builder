
# Install the KernelSU modules shipped in ksu_modules/ (perf_neon AK3_KSU_MODULES).
# Needs a writable /data/adb: fine from the KernelSU manager or a recovery that
# decrypts /data; otherwise ask for a re-flash from the manager after boot.
if [ -d "$AKHOME/ksu_modules" ]; then
  mkdir -p /data/adb/modules 2>/dev/null;
  if touch /data/adb/modules/.neon_write_test 2>/dev/null; then
    rm -f /data/adb/modules/.neon_write_test;
    for mod in "$AKHOME"/ksu_modules/*/; do
      mod_id=$(basename "$mod");
      ui_print "- Installing KernelSU module: $mod_id";
      rm -rf "/data/adb/modules/$mod_id";
      mkdir -p "/data/adb/modules/$mod_id";
      cp -rf "$mod". "/data/adb/modules/$mod_id/";
      chmod 0755 "/data/adb/modules/$mod_id"/*.sh;
      chcon -R u:object_r:adb_data_file:s0 "/data/adb/modules/$mod_id" 2>/dev/null;
    done;
  else
    ui_print "- /data/adb is not writable here, KernelSU modules not installed.";
    ui_print "- After booting, flash this zip again from the KernelSU manager.";
  fi;
fi;
