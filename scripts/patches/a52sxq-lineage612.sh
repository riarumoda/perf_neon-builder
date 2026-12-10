#!/bin/bash
# isaiahscape SM7325 (a52sxq) Linux 6.12 GKI patches
# Only the GKI Image is built. The ROM's vendor_boot/vendor_dlkm modules were
# built by the tree's own build.sh, so the Image has to keep their vermagic,
# symbol CRCs and CFI tags: nothing here forces drivers built-in or turns on LTO.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$KERNEL_DIR" || exit 1

# vermagic: the tree's build.sh pins the release to the ACK base
# (LOCALVERSION=-g<ACK_BASE>, LOCALVERSION_AUTO off), e.g. 6.12.81-4k-g8a69376da734.
echo "-- Pinning kernel release to the ACK base..."
ACK_BASE="$(sed -n 's/^ACK_BASE=\${ACK_BASE:-\([0-9a-f]\{7,40\}\)}$/\1/p' build.sh)"
[ -n "$ACK_BASE" ] || { echo "-- ERROR: could not read ACK_BASE from the tree's build.sh"; exit 1; }
MAKE_ARGS+=(LOCALVERSION="-g$ACK_BASE")
sed -i -e '/^CONFIG_LOCALVERSION_AUTO=/d' -e '/^# CONFIG_LOCALVERSION_AUTO is not set$/d' "$FINAL_DEFCONFIG"
echo "# CONFIG_LOCALVERSION_AUTO is not set" >> "$FINAL_DEFCONFIG"
echo "   -> release suffix: $(sed -n 's/^CONFIG_LOCALVERSION="\(.*\)"$/\1/p' "$FINAL_DEFCONFIG")-g$ACK_BASE"

# The tree's build runs with rustc, so CONFIG_RUST=y there. Neutron ships no
# rustc, which drops CONFIG_RUST and with it two options it selects that the
# vendor modules depend on: integer-normalized kCFI tags (otherwise every
# indirect call into a vendor module fails CFI) and extended modversions.
echo "-- Keeping the module ABI of the Rust-enabled build..."
set_config "$FINAL_DEFCONFIG" CONFIG_CFI_ICALL_NORMALIZE_INTEGERS=y CONFIG_EXTENDED_MODVERSIONS=y

# Symbol CRCs come from gendwarfksyms, which needs DEBUG_INFO and no LTO.
grep -q '^CONFIG_GENDWARFKSYMS=y' "$FINAL_DEFCONFIG" || { echo "-- ERROR: gki_defconfig no longer uses gendwarfksyms"; exit 1; }

cd "$REPO_ROOT" || exit 1
