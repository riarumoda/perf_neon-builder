#!/bin/bash
# isaiahscape SM7325 (a52sxq) Linux 6.12 GKI patches (tree build:
# scripts/gki/a52sxq-realboot.sh). The tree's build.sh builds the Image and the
# vendor modules from the same gki_defconfig, pins the release to the ACK base
# (LOCALVERSION=-g<ACK_BASE>, LOCALVERSION_AUTO off) and runs with rustc.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$KERNEL_DIR" || exit 1

# The vendor modules need integer-normalized kCFI tags and extended modversions;
# CONFIG_RUST selects both, but keep them set should rustc ever be missing.
echo "-- Keeping the module ABI of the Rust-enabled build..."
set_config "$FINAL_DEFCONFIG" CONFIG_CFI_ICALL_NORMALIZE_INTEGERS=y CONFIG_EXTENDED_MODVERSIONS=y

# Symbol CRCs come from gendwarfksyms.
grep -q '^CONFIG_GENDWARFKSYMS=y' "$FINAL_DEFCONFIG" || { echo "-- ERROR: gki_defconfig no longer uses gendwarfksyms"; exit 1; }

# realboot's first stage takes stage "kgsl" and checks that the GPU devfreq
# governors load before msm_kgsl. In this tree only stage "kgsl2" carries the
# governors (firststage/stages/kgsl2/load.list), so use kgsl2, with stage dcvs
# right after it as before.
echo "-- realboot: GPU devfreq governors in the first stage (stage kgsl2)..."
RBS="vendor/a52sxq/realboot/build-realboot.sh"
grep -q '^FIRST_STAGES="secure display kgsl video ' "$RBS" &&
    grep -q '^FIRST_STAGES=\${FIRST_STAGES/kgsl /kgsl dcvs }$' "$RBS" ||
    { echo "-- ERROR: $RBS no longer has the expected FIRST_STAGES lines"; exit 1; }
grep -qx 'governor_msm_adreno_tz.ko' vendor/a52sxq/firststage/stages/kgsl2/load.list ||
    { echo "-- ERROR: stage kgsl2 no longer lists governor_msm_adreno_tz.ko"; exit 1; }
sed -i -e 's/^FIRST_STAGES="secure display kgsl video /FIRST_STAGES="secure display kgsl2 video /' \
    -e 's/^FIRST_STAGES=\${FIRST_STAGES\/kgsl \/kgsl dcvs }$/FIRST_STAGES=${FIRST_STAGES\/kgsl2 \/kgsl2 dcvs }/' "$RBS"
grep -n '^FIRST_STAGES=' "$RBS" | sed 's/^/   /'

cd "$REPO_ROOT" || exit 1
