#!/bin/bash
# a52sxq Linux 6.12 for EROFS ROMs: the lineage612 patches, plus erofs entries
# for vendor, product and odm in the vendor_boot first-stage fstab.
#
# realboot keeps the DUMP ROM's first_stage_ramdisk/fstab.qcom. That fstab
# lists system as ext4, f2fs and erofs, but vendor, product and odm as ext4
# only, so first-stage mount fails on a ROM whose vendor/product/odm are
# erofs. The kernel has EROFS built in (gki_defconfig: CONFIG_EROFS_FS=y).
# Each partition keeps its ext4 entry first and gets an erofs entry right
# after it, which first-stage mount tries when ext4 does not mount (as for
# system).

source scripts/patches/a52sxq-lineage612.sh

cd "$KERNEL_DIR" || exit 1
echo "-- realboot: erofs entries for vendor, product and odm in the first-stage fstab..."
RBS="vendor/a52sxq/realboot/build-realboot.sh"
python3 -I - "$RBS" <<'PY' || { echo "-- ERROR: could not add the erofs fstab step to $RBS"; exit 1; }
import sys
p = sys.argv[1]
s = open(p).read()

# Before the vendor ramdisk cpio is made: write our fstab.qcom into $VR. Our
# cpio comes after the ROM's in the vendor ramdisk, so it replaces the ROM's
# file (as CACHE_FSM=1 does). Starts from $VR's copy when CACHE_FSM made one.
anchor = 'if [ "$KSU" = 1 ]; then install -m 0755 "$KSUD/ksuinit" "$VR/ksuinit";'
step = r'''# perf_neon-builder lineage612-erofs: erofs entries after the ext4 ones for the logical partitions
mkdir -p "$VR/first_stage_ramdisk"
EROFS_SRC="$W/rom-vr/first_stage_ramdisk/fstab.qcom"
[ -f "$VR/first_stage_ramdisk/fstab.qcom" ] && EROFS_SRC="$VR/first_stage_ramdisk/fstab.qcom"
python3 -I - "$EROFS_SRC" "$W/fstab-erofs.qcom" <<'EROFSPY' >> "$R" || fail "erofs fstab edit failed"
import sys
lines = open(sys.argv[1]).read().split('\n')
def entry(l):
    f = l.split()
    if l.lstrip().startswith('#') or len(f) < 5 or 'logical' not in f[4].split(','): return None
    return f
have = {(f[1], f[2]) for f in map(entry, lines) if f}
out, added = [], []
for l in lines:
    out.append(l)
    f = entry(l)
    if f and f[2] == 'ext4' and (f[1], 'erofs') not in have:
        out.append('\t'.join([f[0], f[1], 'erofs', 'ro', f[4]]))
        have.add((f[1], 'erofs')); added.append(f[1])
for m in ('/system', '/vendor', '/product', '/odm'):
    assert (m, 'erofs') in have, 'no erofs entry for ' + m
open(sys.argv[2], 'w').write('\n'.join(out))
print('EROFS: first-stage fstab gets erofs entries for ' + (' '.join(added) or 'nothing (ROM fstab has them)'))
EROFSPY
install -m 0644 "$W/fstab-erofs.qcom" "$VR/first_stage_ramdisk/fstab.qcom"
'''
assert s.count(anchor) == 1, 'KSU install line not found once'
s = s.replace(anchor, step + anchor)

# Read-back: the fstab the kernel ends up with (later cpio entries win, in
# cpiox.py as in the kernel) has the erofs entries.
check = '[ -f "$W/chk-vr/first_stage_ramdisk/fstab.qcom" ] && [ -f "$W/chk-vr/force_debuggable" ] || fail "vendor ramdisk read-back incomplete"\n'
readback = r'''for m in /system /vendor /product /odm; do awk -v m="$m" '$1 !~ /^#/ && $2 == m && $3 == "erofs" && $5 ~ /logical/ {ok=1} END {exit !ok}' "$W/chk-vr/first_stage_ramdisk/fstab.qcom" || fail "vendor ramdisk read-back: no erofs entry for $m"; done
say "EROFS: read-back fstab has erofs entries for /system /vendor /product /odm"
'''
assert s.count(check) == 1, 'read-back fstab check not found once'
s = s.replace(check, check + readback)
open(p, 'w').write(s)
PY
grep -n 'EROFS' "$RBS" | sed 's/^/   /'
cd "$REPO_ROOT" || exit 1
