#!/bin/bash
# KernelSU for GKI trees (IS_GKI=true): BakaSU with simonpunk's GKI SUSFS.
# The SUSFS kernel patch carries every inline hook BakaSU checks for, so the
# NonGKI manual hook script is not used here.

# Export KernelSU variables
KSU_SETUP_URI="https://raw.githubusercontent.com/Baka-SU/BakaSU/refs/heads/main/kernel/setup.sh"
KSU_SETUP_BRANCH="main"
SUSFS_BRANCH="${SUSFS_BRANCH:-gki-android16-${KERNEL_VERSION}}"
SUSFS_RAW="https://gitlab.com/simonpunk/susfs4ksu/-/raw/$SUSFS_BRANCH/kernel_patches"
SUSFS_PATCH="$SUSFS_RAW/50_add_susfs_in_$SUSFS_BRANCH.patch"

cd $KERNEL_DIR

# Run KernelSU setup script
echo "-- KernelSU: Running setup script..."
curl -LSs --fail --retry 3 -H "Authorization: Bearer $GITHUB_TOKEN" "$KSU_SETUP_URI" | bash -s "$KSU_SETUP_BRANCH" &> /dev/null || { echo "-- Fatal: KSU setup script failed to download/run!"; exit 1; }

# Apply SUSFS (SUSFS=false in the device conf skips it: KernelSU then keeps its
# default hooks)
if [ "${SUSFS:-true}" = "true" ]; then
echo "-- KernelSU: Applying SUSFS ($SUSFS_BRANCH)..."
for f in fs/susfs.c include/linux/susfs.h include/linux/susfs_def.h; do
    curl -fsSL --retry 3 "$SUSFS_RAW/$f" -o "$f" || { echo "-- Fatal: could not download SUSFS $f"; exit 1; }
done
curl -fsSL --retry 3 "$SUSFS_PATCH" -o susfs.patch || { echo "-- Fatal: could not download $SUSFS_PATCH"; exit 1; }
patch -p1 -N -s --no-backup-if-mismatch < susfs.patch > susfs_patch.log 2>&1 || true
rm -f susfs.patch

# show_smaps_rollup() in ACK 6.12.81 still has the single-pass loop, which the
# patch's sus_map hunks (written for the later per-VMA one) can't match. Skip
# sus_map VMAs where this loop gathers stats instead.
if [ -f fs/proc/task_mmu.c.rej ] && grep -q 'static int show_smaps_rollup' fs/proc/task_mmu.c.rej; then
    echo "-- KernelSU: Adapting SUSFS sus_map to show_smaps_rollup()..."
    python3 - <<'PY' || { echo "-- Fatal: could not adapt show_smaps_rollup()!"; exit 1; }
import re
path = "fs/proc/task_mmu.c"
src = open(path).read()
start = src.index("static int show_smaps_rollup(")
end = src.index("\n}\n", start)
body = src[start:end]
guard = ("{0}#ifdef CONFIG_KSU_SUSFS_SUS_MAP\n"
         "{0}if (!(vma->vm_file && SUSFS_IS_INODE_SUS_MAP(file_inode(vma->vm_file))))\n"
         "{0}#endif\n"
         "{0}{1}")
body, n = re.subn(r"(?m)^(\t+)(smap_gather_stats\(vma, &mss, [a-z_0-9]+\);)$",
                  lambda m: guard.format(m.group(1), m.group(2)), body)
if n == 0:
    raise SystemExit("no smap_gather_stats() call in show_smaps_rollup()")
open(path, "w").write(src[:start] + body + src[end:])
print("   -> guarded %d smap_gather_stats() calls" % n)
PY
    rm -f fs/proc/task_mmu.c.rej
fi
if [ -f kernel/sys.c.rej ] &&
    [ "$(grep -c '^@@' kernel/sys.c.rej)" = "1" ] && grep -q 'newuname' kernel/sys.c.rej &&
    ! grep -q 'susfs_spoof_uname' kernel/sys.c; then
    echo "-- KernelSU: Adapting SUSFS spoof_uname to kernel/sys.c..."
    sed -i 's/^SYSCALL_DEFINE1(newuname,/#ifdef CONFIG_KSU_SUSFS_SPOOF_UNAME\nextern struct static_key_false susfs_is_uname_spoof_buffer_set;\nextern void susfs_spoof_uname(struct new_utsname* tmp);\n#endif\n\n&/' kernel/sys.c
    sed -i '/^SYSCALL_DEFINE1(newuname,/,/^}/ s/^\(\t*\)memcpy(&tmp, utsname(), sizeof(tmp));/&\n#ifdef CONFIG_KSU_SUSFS_SPOOF_UNAME\n\1if (static_branch_likely(\&susfs_is_uname_spoof_buffer_set))\n\1\tsusfs_spoof_uname(\&tmp);\n#endif/' kernel/sys.c
    [ "$(grep -c 'susfs_spoof_uname' kernel/sys.c)" = "2" ] ||
        { echo "-- Fatal: could not adapt newuname() for SUSFS!"; exit 1; }
    rm -f kernel/sys.c.rej
fi
REJECTS="$(find . -name '*.rej' -not -path './out/*')"
if [ -n "$REJECTS" ]; then
    cat susfs_patch.log
    echo "-- Fatal: SUSFS patch did not apply:"
    echo "$REJECTS"
    exit 1
fi
rm -f susfs_patch.log
fi

# Enable KernelSU configs: SUSFS inline hooks are the hook method
echo "-- KernelSU: Enabling configs..."
set_config "$FINAL_DEFCONFIG" CONFIG_KSU=y CONFIG_KSU_MULTI_MANAGER_SUPPORT=y
sed -i -e '/^CONFIG_KSU_TRACEPOINT_HOOK=/d' -e '/^CONFIG_KSU_MANUAL_HOOK=/d' "$FINAL_DEFCONFIG"
if [ "${SUSFS:-true}" = "true" ]; then
echo "-- KernelSU: Enabling SUSFS configs..."
set_config "$FINAL_DEFCONFIG" \
    CONFIG_KSU_SUSFS=y \
    CONFIG_KSU_SUSFS_SUS_PATH=y \
    CONFIG_KSU_SUSFS_SUS_MOUNT=y \
    CONFIG_KSU_SUSFS_SUS_KSTAT=y \
    CONFIG_KSU_SUSFS_SPOOF_UNAME=y \
    CONFIG_KSU_SUSFS_ENABLE_LOG=y \
    CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y \
    CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y \
    CONFIG_KSU_SUSFS_OPEN_REDIRECT=y \
    CONFIG_KSU_SUSFS_SUS_MAP=y
else
    echo "-- KernelSU: SUSFS skipped (SUSFS=false)"
fi

# Apply Lineage Hide after the SUSFS configs are in place
echo "-- KernelSU: Applying Lineage Hide..."
lineage_hide_apply "$PWD"
cd ..
