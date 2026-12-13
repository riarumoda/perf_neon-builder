#!/bin/bash
# Thx to YUPIK/utkusthr/Frax3r/salvo from unica/osm0sis
# Lil bit modded by riarumoda
cat <<'EOF' > "output/META-INF/com/google/android/update-binary"
#!/sbin/sh
# Shell Script EDIFY Replacement: Recovery Flashable Zip
# osm0sis @ XDAdevelopers
# salvogiangri @ XDAdevelopers
# Frax3r @ XDAdevelopers
OUTFD=/proc/self/fd/$2;
ZIPFILE="$3";
TMPDIR="/tmp/kernelimages";
package_extract_dir() {
  local entry outfile;
  for entry in $(unzip -l "$ZIPFILE" 2>/dev/null | tail -n+4 | grep -v '/$' | grep -o " $1.*$" | cut -c2-); do
    outfile="$(echo "$entry" | sed "s|${1}|${2}|")";
    mkdir -p "$(dirname "$outfile")";
    unzip -o "$ZIPFILE" "$entry" -p > "$outfile";
  done;
}
ui_print() {
  while [ "$1" ]; do
    echo -e "ui_print $1
      ui_print" >> $OUTFD;
    shift;
  done;
}
write_raw_image() { dd if="$1" of="$2"; }
set_progress() { echo "set_progress $1" >> $OUTFD; }
ui_print " ";
ui_print "********************************************";
ui_print "          Generic Kernel Installer          ";
ui_print "                          by Frax3r         ";
ui_print "********************************************";
ui_print "Borrowed for Perf Neon Builder by Riaru Moda";
ui_print " ";
set_progress 0
if ! getprop ro.boot.bootloader | grep -qE "A736|A528|M526"; then
  ui_print "- Device is not supported, aborting...";
  exit 1;
fi
abort() {
  ui_print "$1";
  rm -rf "$TMPDIR";
  exit 1;
}
BLOCK=/dev/block/bootdevice/by-name;
ui_print "- Extracting images";
rm -rf $TMPDIR;
mkdir -p $TMPDIR;
package_extract_dir "images" "$TMPDIR/";
package_extract_dir "repack" "$TMPDIR/repack/";
set_progress 20;
if [ -d "$TMPDIR/repack" ]; then
  # The 6.12 zips: repack the boot and vendor_boot already on the phone, so
  # the ROM keeps its own ramdisks, fstab and boot header (OS version, patch
  # level) whatever Android version it is.
  REPACK="$TMPDIR/repack";
  MB="$REPACK/magiskboot";
  chmod 0755 "$MB";
  [ -s "$REPACK/kernel" ] || abort "- The zip is incomplete, aborting...";
  if [ -s "$REPACK/dtb" ]; then
    [ -f "$REPACK/modules/modules.load" ] || abort "- The zip is incomplete, aborting...";
  fi;
  ui_print "- Repacking boot with the new kernel...";
  mkdir -p "$REPACK/boot";
  cd "$REPACK/boot" || abort "- Could not enter $REPACK/boot, aborting...";
  dd if=$BLOCK/boot of=boot.img 2>/dev/null || abort "- Could not read boot, aborting...";
  "$MB" unpack boot.img > /dev/null 2>&1 || abort "- Could not unpack boot, aborting...";
  [ -f kernel ] || abort "- boot has no kernel, aborting...";
  cp -f "$REPACK/kernel" kernel;
  "$MB" repack boot.img new-boot.img > /dev/null 2>&1 || abort "- Could not repack boot, aborting...";
  set_progress 35;
  cd /;
  mv "$REPACK/boot/new-boot.img" "$TMPDIR/boot.img";
  if [ -s "$REPACK/dtb" ]; then
  ui_print "- Repacking vendor_boot with the new dtb and modules...";
  mkdir -p "$REPACK/vendor_boot";
  cd "$REPACK/vendor_boot" || abort "- Could not enter $REPACK/vendor_boot, aborting...";
  dd if=$BLOCK/vendor_boot of=vendor_boot.img 2>/dev/null || abort "- Could not read vendor_boot, aborting...";
  "$MB" unpack vendor_boot.img > /dev/null 2>&1;
  [ $? -eq 3 ] || abort "- Could not unpack vendor_boot, aborting...";
  [ -f ramdisk.cpio ] || abort "- vendor_boot has no ramdisk, aborting...";
  cp -f "$REPACK/dtb" dtb;
  "$MB" cpio ramdisk.cpio "rm -r lib/modules" > /dev/null 2>&1;
  add_modules() {
    set -- "mkdir 0755 lib" "mkdir 0755 lib/modules";
    for f in "$REPACK"/modules/*; do
      [ -f "$f" ] && set -- "$@" "add 0644 lib/modules/${f##*/} $f";
    done;
    "$MB" cpio ramdisk.cpio "$@" > /dev/null 2>&1;
  }
  add_modules || abort "- Could not add the modules to vendor_boot, aborting...";
  if [ -f "$REPACK/fstab-erofs" ]; then
    ui_print "- Adding erofs entries for vendor, product and odm to the first-stage fstab...";
    "$MB" cpio ramdisk.cpio "extract first_stage_ramdisk/fstab.qcom fstab.qcom" > /dev/null 2>&1;
    [ -s fstab.qcom ] || abort "- vendor_boot has no first_stage_ramdisk/fstab.qcom, aborting...";
    set -f;
    seen=" ";
    while IFS= read -r line || [ -n "$line" ]; do
      echo "$line";
      set -- $line;
      case "$2" in
        /vendor|/product|/odm)
          if [ "$3" = "ext4" ] && [ "${seen#* $2 }" = "$seen" ]; then
            seen="$seen$2 ";
            mnt_src="$1"; mnt_dst="$2";
            shift 4;
            echo "$mnt_src $mnt_dst erofs ro $*";
          fi;;
      esac;
    done < fstab.qcom > fstab.erofs;
    set +f;
    grep -q ' erofs ' fstab.erofs || abort "- No ext4 vendor, product or odm entries in fstab.qcom, aborting...";
    "$MB" cpio ramdisk.cpio "add 0640 first_stage_ramdisk/fstab.qcom fstab.erofs" > /dev/null 2>&1 ||
      abort "- Could not update the first-stage fstab, aborting...";
  fi;
  "$MB" repack vendor_boot.img new-vendor_boot.img > /dev/null 2>&1 || abort "- Could not repack vendor_boot, aborting...";
  cd /;
  mv "$REPACK/vendor_boot/new-vendor_boot.img" "$TMPDIR/vendor_boot.img";
  fi;
fi;
set_progress 50;
ui_print "- Flashing boot.img...";
write_raw_image "$TMPDIR/boot.img" "$BLOCK/boot";
set_progress 60;
ui_print "- Flashing dtbo.img...";
write_raw_image "$TMPDIR/dtbo.img" "$BLOCK/dtbo";
set_progress 70;
if [ -f "$TMPDIR/vendor_boot.img" ]; then
  ui_print "- Flashing vendor_boot.img...";
  write_raw_image "$TMPDIR/vendor_boot.img" "$BLOCK/vendor_boot";
fi;
set_progress 80;
ui_print "- Cleaning up...";
rm -rf "$TMPDIR";
set_progress 100;
ui_print " ";
ui_print "********************************************";
ui_print " Flashing completed.                        ";
ui_print "     Make sure to check the UN1CA project.  ";
ui_print "********************************************";
ui_print "Also check out Perf Neon Builder too!";
ui_print " ";
EOF