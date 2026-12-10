#!/bin/bash
# Writes the update-binary of the a52sxq 6.12 flasher to $1.
# Flashes boot, vendor_boot and dtbo, after backing all three up to internal
# storage: the 5.4 kernel zips do not write vendor_boot, so the backup (or the
# ROM's own vendor_boot.img) is the way back to 5.4.
cat <<'EOF' > "$1"
#!/sbin/sh
# Based on the Frax3r/UN1CA generic kernel installer (osm0sis' EDIFY replacement)
OUTFD=/proc/self/fd/$2;
ZIPFILE="$3";
TMPDIR="/tmp/neon612";
BYNAME="/dev/block/bootdevice/by-name";
ui_print() {
  while [ "$1" ]; do
    echo -e "ui_print $1
      ui_print" >> $OUTFD;
    shift;
  done;
}
set_progress() { echo "set_progress $1" >> $OUTFD; }
abort() { ui_print "$1"; rm -rf "$TMPDIR"; exit 1; }
ui_print " ";
ui_print "********************************************";
ui_print "     Perf Neon a52sxq 6.12 GKI Installer    ";
ui_print "********************************************";
ui_print " ";
set_progress 0;
getprop ro.boot.bootloader | grep -q "A528" || abort "- This is not an A528 (a52sxq), aborting...";
for p in boot vendor_boot dtbo; do
  [ -e "$BYNAME/$p" ] || abort "- $BYNAME/$p not found, aborting...";
done;

ui_print "- Extracting images";
rm -rf "$TMPDIR";
mkdir -p "$TMPDIR";
unzip -o "$ZIPFILE" "images/*" -d "$TMPDIR" > /dev/null || abort "- Could not extract the images, aborting...";
for p in boot vendor_boot dtbo; do
  img="$TMPDIR/images/$p.img";
  [ -s "$img" ] || abort "- images/$p.img is missing, aborting...";
  part_size=$(blockdev --getsize64 "$BYNAME/$p" 2>/dev/null);
  img_size=$(wc -c < "$img");
  [ -n "$part_size" ] && [ "$img_size" -le "$part_size" ] || abort "- $p.img ($img_size) does not fit $p ($part_size), aborting...";
done;
set_progress 20;

# Back up the current images first; nothing is written without a full,
# verified backup on the decrypted userdata (never TWRP's own ramdisk /data).
grep -q " /data " /proc/mounts || abort "- /data is not mounted (decrypt it in TWRP first), aborting...";
[ -d /data/media/0 ] || abort "- /data/media/0 not found (is /data decrypted?), aborting...";
[ "$(stat -c %d /data/media/0)" != "$(stat -c %d /)" ] || abort "- /data/media/0 is not on userdata, aborting...";
BACKUP="/data/media/0/neon-backup/$(date +%Y%m%d-%H%M%S)";
mkdir -p "$BACKUP" || abort "- Cannot write to internal storage (is /data decrypted?), aborting...";
ui_print "- Backing up boot, vendor_boot and dtbo to";
ui_print "  Internal storage/${BACKUP#/data/media/0/}";
for p in boot vendor_boot dtbo; do
  dd if="$BYNAME/$p" of="$BACKUP/$p.img" bs=1048576 2> /dev/null || abort "- Backup of $p failed, nothing was flashed.";
done;
sync;
# Every backup must equal its partition byte for byte before anything is written.
ui_print "- Verifying the backup";
: > "$BACKUP/SHA256SUMS";
for p in boot vendor_boot dtbo; do
  part_sum=$(sha256sum "$BYNAME/$p" | cut -d " " -f 1);
  file_sum=$(sha256sum "$BACKUP/$p.img" | cut -d " " -f 1);
  [ -n "$part_sum" ] && [ "$part_sum" = "$file_sum" ] || abort "- Backup of $p does not match the partition, nothing was flashed.";
  echo "$file_sum  $p.img" >> "$BACKUP/SHA256SUMS";
done;
chown -R 1023:1023 "/data/media/0/neon-backup" 2> /dev/null;
sync;
[ -s "$BACKUP/boot.img" ] && [ -s "$BACKUP/vendor_boot.img" ] && [ -s "$BACKUP/dtbo.img" ] ||
  abort "- Backup files are gone after sync, nothing was flashed.";
ui_print "  backup verified (sha256 = partitions)";
set_progress 40;

# The 5.4 eBPF module (neon_bpf_kver) would delete the kver override this
# vendor_boot sets for 6.12, so drop it.
if [ -d /data/adb/modules/neon_bpf_kver ]; then
  ui_print "- Removing the old neon_bpf_kver KernelSU module";
  rm -rf /data/adb/modules/neon_bpf_kver;
fi;

progress=40;
for p in boot vendor_boot dtbo; do
  ui_print "- Flashing $p.img...";
  dd if="$TMPDIR/images/$p.img" of="$BYNAME/$p" 2> /dev/null || abort "- Writing $p failed! Restore boot, vendor_boot and dtbo from the backup.";
  progress=$((progress + 20));
  set_progress "$(echo "$progress" | awk '{print $1/100}')";
done;
rm -rf "$TMPDIR";
set_progress 100;
ui_print " ";
ui_print "********************************************";
ui_print " Flashing completed.";
ui_print " Way back: flash boot, vendor_boot and dtbo";
ui_print " from the backup (TWRP: Install > Image),";
ui_print " or the ROM's own images, then a 5.4 kernel.";
ui_print "********************************************";
ui_print " ";
EOF
chmod +x "$1"
