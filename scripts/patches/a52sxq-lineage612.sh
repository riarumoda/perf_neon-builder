#!/bin/bash
# isaiahscape SM7325 (a52sxq) Linux 6.12 GKI patches, taoyao-based tree (tree
# build: scripts/gki/a52sxq-612.sh). The tree's a52sxq_defconfig already has
# Rust, EROFS and LOCALVERSION_AUTO off; nothing to patch for now.

cd "$KERNEL_DIR" || exit 1
grep -q '^CONFIG_EROFS_FS=y' "$FINAL_DEFCONFIG" ||
    echo "-- WARNING: $FINAL_DEFCONFIG no longer builds EROFS in (erofs ROMs need it)"
cd - > /dev/null || exit 1
