#!/bin/bash
# isaiahscape SM7325 (a52sxq) Linux 6.12 GKI patches, taoyao-based tree (tree
# build: scripts/gki/a52sxq-612.sh). The tree's a52sxq_defconfig already has
# Rust, EROFS and LOCALVERSION_AUTO off; nothing to patch for now.

cd "$KERNEL_DIR" || exit 1
# bindgen runs on AOSP r536225 libclang (scripts/gki/toolchain.env), older than
# the Neutron clang that builds the kernel: let it ignore the warning options it
# does not know (-Wunknown-warning-option is an error under -Werror).
echo "-- bindgen: ignoring warning options libclang does not know..."
grep -q "^bindgen_extra_c_flags = -w --target=" rust/Makefile ||
    { echo "-- ERROR: rust/Makefile has no bindgen_extra_c_flags line"; exit 1; }
sed -i "s/^bindgen_extra_c_flags = -w --target=/bindgen_extra_c_flags = -w -Wno-unknown-warning-option --target=/" rust/Makefile

grep -q '^CONFIG_EROFS_FS=y' "$FINAL_DEFCONFIG" ||
    echo "-- WARNING: $FINAL_DEFCONFIG no longer builds EROFS in (erofs ROMs need it)"
cd - > /dev/null || exit 1
