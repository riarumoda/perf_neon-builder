#!/bin/bash
# a52sxq Linux 6.12 (android16-6.12 GKI, taoyao-based tree): built apart from
# the 5.4 flow. Sourced by build.sh right after the clone (TREE_BUILD in the
# device conf).
#
# The tree builds with plain make (a52sxq_defconfig): Image, modules and the
# yupik-a52sxq device tree. A 6.12 kernel cannot boot on the ROM's 5.4
# vendor_boot (5.4 dtb, no 6.12 modules), so the 5.4 UNICA flasher
# (scripts/external/unica-sm7325.sh) repacks the ROM's own boot and vendor_boot
# from the DUMP repo: the new Image into boot, the new dtb and the first-stage
# modules (the tree's scripts/gen_vendor_boot_modules.py) into vendor_boot.

REPO_ROOT="$PWD"
TC="$REPO_ROOT/toolchain"        # cached by CI under a hash of scripts/gki/toolchain.env
source scripts/gki/toolchain.env

fail() { echo "-- ERROR: $*"; exit 1; }
mkdir -p "$TC/bin"
export PATH="$TC/bin:$PATH"

# The tree pins its own rustc in build.config.constants.
if [ -f "$KERNEL_DIR/build.config.constants" ]; then
    TREE_RUST="$(sed -n 's/^RUSTC_VERSION=//p' "$KERNEL_DIR/build.config.constants")"
    [ "${TREE_RUST%.p*}" = "$RUST_VERSION" ] ||
        echo "-- WARNING: the tree pins rustc $TREE_RUST, scripts/gki/toolchain.env has $RUST_VERSION"
fi

# --- Toolchain (each piece is reused when the CI cache already has it) --------
# Neutron clang: the latest clang-build-catalogue release, kept per release tag
# in toolchain/ (an older one is dropped when a new release comes out).
AUTH_HEADER=()
[ -n "${GITHUB_TOKEN:-}" ] && AUTH_HEADER=(-H "Authorization: Bearer $GITHUB_TOKEN")
NEUTRON_JSON="$(curl -fsSL --retry 5 --retry-all-errors "${AUTH_HEADER[@]}" \
    https://api.github.com/repos/Neutron-Toolchains/clang-build-catalogue/releases/latest)" ||
    fail "could not query the Neutron clang release"
NEUTRON_TAG="$(grep -m 1 -o '"tag_name": *"[^"]*"' <<< "$NEUTRON_JSON" | cut -d '"' -f 4)"
NEUTRON_URL="$(grep -o '"browser_download_url": *"[^"]*\.tar\.zst"' <<< "$NEUTRON_JSON" | head -n 1 | cut -d '"' -f 4)"
[ -n "$NEUTRON_TAG" ] && [ -n "$NEUTRON_URL" ] || fail "could not resolve the Neutron clang download"
CLANG_VERSION="neutron-$NEUTRON_TAG"
if [ -x "$TC/$CLANG_VERSION/bin/clang" ]; then
    echo "-- Using cached Neutron clang $NEUTRON_TAG"
else
    echo "-- Setting up Neutron clang $NEUTRON_TAG..."
    rm -rf "${TC:?}"/neutron-*
    mkdir -p "$TC/$CLANG_VERSION"
    curl -fL --retry 5 --retry-all-errors --retry-delay 5 "${AUTH_HEADER[@]}" -o "$TC/neutron.tar.zst" "$NEUTRON_URL" ||
        fail "could not download $NEUTRON_URL"
    tar --zstd -C "$TC/$CLANG_VERSION" -xf "$TC/neutron.tar.zst" || fail "could not extract Neutron clang"
    rm -f "$TC/neutron.tar.zst"
fi
CLANG_REAL="$TC/$CLANG_VERSION/bin"
"$CLANG_REAL/clang" --version | head -n 1 || fail "clang is not usable"
"$CLANG_REAL/ld.lld" --version > /dev/null || fail "ld.lld is not usable"

# rustc lives in toolchain/ too (own RUSTUP_HOME), so the cache carries it.
export RUSTUP_HOME="$TC/rustup" CARGO_HOME="$TC/cargo"
export PATH="$PATH:$CARGO_HOME/bin"
if ! command -v rustup &> /dev/null; then
    curl -fsSL --retry 5 https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal --default-toolchain none &> /dev/null ||
        fail "could not install rustup"
fi
if rustup which --toolchain "$RUST_VERSION" rustc &> /dev/null; then
    echo "-- Using cached rustc $RUST_VERSION"
else
    echo "-- Setting up rustc $RUST_VERSION..."
    rustup toolchain install "$RUST_VERSION" --profile minimal --component rust-src,rustfmt &> /dev/null ||
        fail "could not install rustc $RUST_VERSION"
fi
rustup default "$RUST_VERSION" &> /dev/null || fail "could not select rustc $RUST_VERSION"
rustup component add --toolchain "$RUST_VERSION" rust-src rustfmt &> /dev/null || fail "could not add rust-src/rustfmt"
[ -f "$(rustup run "$RUST_VERSION" rustc --print sysroot)/lib/rustlib/src/rust/library/core/src/lib.rs" ] ||
    fail "rust-src missing for rustc $RUST_VERSION"
RUSTBIN="$(dirname "$(rustup which --toolchain "$RUST_VERSION" rustc)")"
BINDGEN="$TC/bindgen/bin/bindgen"
if [ "$("$BINDGEN" --version 2>/dev/null)" = "bindgen $BINDGEN_VERSION" ]; then
    echo "-- Using cached bindgen $BINDGEN_VERSION"
else
    echo "-- Building bindgen $BINDGEN_VERSION..."
    cargo "+$RUST_VERSION" install bindgen-cli --version "$BINDGEN_VERSION" --locked --force --root "$TC/bindgen" &> "$TC/bindgen.log" ||
        { tail -n 20 "$TC/bindgen.log"; fail "could not build bindgen $BINDGEN_VERSION"; }
fi
echo "-- Rust: $("$RUSTBIN/rustc" --version), $("$BINDGEN" --version)"

if [ ! -f "$TC/mkdtboimg.py" ]; then
    echo "-- Setting up mkdtboimg..."
    curl -fsSL --retry 8 --retry-all-errors --retry-delay 15 -o "$TC/mkdtboimg.b64" \
        "https://android.googlesource.com/platform/system/libufdt/+/$LIBUFDT_COMMIT/utils/src/mkdtboimg.py?format=TEXT" &&
        base64 -d "$TC/mkdtboimg.b64" > "$TC/mkdtboimg.py" && rm -f "$TC/mkdtboimg.b64" ||
        fail "could not download mkdtboimg"
fi
for t in depmod modinfo python3 pahole cpio; do
    command -v "$t" &> /dev/null || fail "tool $t missing"
done
# Every piece is in place: CI saves toolchain/ only when this marker exists.
: > "$TC/.complete"

export PATH="$RUSTBIN:$(dirname "$BINDGEN"):$CLANG_REAL:$PATH"
# bindgen needs a libclang of the age rustc 1.82 and bindgen 0.69.5 work with
# (newer ones leave kernel structs opaque); Neutron ships none. AOSP clang
# (BINDGEN_CLANG, the tree's own pin) provides it; the kernel's C code is still
# built by Neutron.
LIBCLANG_DIR="$TC/$BINDGEN_CLANG"
if ls "$LIBCLANG_DIR"/lib/libclang*.so* &> /dev/null; then
    echo "-- Using cached $BINDGEN_CLANG libclang"
else
    echo "-- Setting up $BINDGEN_CLANG libclang..."
    rm -rf "${TC:?}/$BINDGEN_CLANG" "${TC:?}/clang-git"
    for ref in $BINDGEN_CLANG_BRANCHES; do
        for attempt in 1 2 3; do
            rm -rf "$TC/clang-git"
            if git clone -q --depth=1 --filter=blob:none --no-checkout --branch "$ref" \
                    https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86 "$TC/clang-git" &&
                git -C "$TC/clang-git" sparse-checkout set --no-cone "/$BINDGEN_CLANG/lib/libclang*" "/$BINDGEN_CLANG/lib/clang/" "/$BINDGEN_CLANG/lib/libc++*" &&
                git -C "$TC/clang-git" checkout -q HEAD &&
                ls "$TC/clang-git/$BINDGEN_CLANG"/lib/libclang*.so* &> /dev/null; then
                mv "$TC/clang-git/$BINDGEN_CLANG" "$LIBCLANG_DIR"
                break 2
            fi
            sleep $((attempt * 5))
        done
    done
    rm -rf "$TC/clang-git"
    ls "$LIBCLANG_DIR"/lib/libclang*.so* &> /dev/null || fail "could not download $BINDGEN_CLANG libclang"
fi
export LIBCLANG_PATH="$LIBCLANG_DIR/lib"
echo "-- libclang: $LIBCLANG_PATH"
CC_ARG="clang"
if command -v ccache &> /dev/null; then
    export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}" CCACHE_MAXSIZE="5G"
    export CCACHE_COMPILERCHECK="string:$CLANG_VERSION" CCACHE_SLOPPINESS=file_macro,locale,time_macros
    ccache -z &> /dev/null || true
    # A one-word CC: Kbuild files that run $(CC) to read its version break on
    # "ccache clang". clang finds its resources from its real path, so the
    # wrapper can live anywhere.
    mkdir -p "$TC/ccache-bin"
    printf '#!/bin/sh\nexec ccache "%s" "$@"\n' "$CLANG_REAL/clang" > "$TC/ccache-bin/clang"
    chmod +x "$TC/ccache-bin/clang"
    CC_ARG="$TC/ccache-bin/clang"
    echo "-- Enabling ccache ($(ccache --version | head -n 1), $CCACHE_DIR, max $CCACHE_MAXSIZE)"
fi

# --- DUMP: the ROM's boot/vendor_boot/dtbo ----------------------------------
if [ -n "${REALBOOT_DUMP_DIR:-}" ]; then
    DUMP_DIR="$(cd "$REALBOOT_DUMP_DIR" && pwd)" || fail "REALBOOT_DUMP_DIR=$REALBOOT_DUMP_DIR not found"
else
    echo "-- Fetching DUMP from $REALBOOT_DUMP_REPO..."
    DUMP_DIR="$REPO_ROOT/realboot-dump"
    rm -rf "$DUMP_DIR"
    GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone -q --depth=1 "https://github.com/${REALBOOT_DUMP_REPO}.git" "$DUMP_DIR" ||
        fail "could not clone $REALBOOT_DUMP_REPO"
fi
for f in boot.img vendor_boot.img; do
    [ -f "$DUMP_DIR/$f" ] || fail "DUMP has no $f"
done
(cd "$DUMP_DIR" && sha256sum boot.img vendor_boot.img | sed 's/^/   /')

# --- Patches and goodies -----------------------------------------------------
export FINAL_DEFCONFIG="arch/arm64/configs/$MAIN_DEFCONFIG"
[ -f "$KERNEL_DIR/$FINAL_DEFCONFIG" ] || fail "no $FINAL_DEFCONFIG in $KERNEL_DIR"
echo "-- Loading device specific patches..."
source scripts/patches.sh
echo "-- Loading goodies..."
source scripts/goodies.sh

# --- Kernel, modules and device trees ---------------------------------------
cd "$KERNEL_DIR" || fail "no $KERNEL_DIR"
MAKE_ARGS=(O=out ARCH=arm64 LLVM=1 LLVM_IAS=1 "CC=$CC_ARG"
    KBUILD_BUILD_USER="$KBUILD_BUILD_USER" KBUILD_BUILD_HOST="$KBUILD_BUILD_HOST")
echo "-- Configuring ($MAIN_DEFCONFIG)..."
make "${MAKE_ARGS[@]}" rustavailable || fail "Rust toolchain not usable by the kernel"
make "${MAKE_ARGS[@]}" "$MAIN_DEFCONFIG" > config.log 2>&1 || { cat config.log; fail "$MAIN_DEFCONFIG failed"; }
scripts/config --file out/.config -d LOCALVERSION_AUTO
RLLVM=$(rustc --version --verbose | sed -n 's/^LLVM version: //p')
CLLVM=$(clang --version | sed -nE '1s/.*clang version ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
if [ "$RLLVM" != "$CLLVM" ]; then
    echo "-- rustc LLVM ($RLLVM) != clang LLVM ($CLLVM): turning off RUST_INLINE_HELPERS"
    scripts/config --file out/.config -d RUST_INLINE_HELPERS
fi
make "${MAKE_ARGS[@]}" olddefconfig >> config.log 2>&1 || { cat config.log; fail "olddefconfig failed"; }
grep -q '^CONFIG_RUST=y' out/.config || fail "CONFIG_RUST is off in out/.config (Rust toolchain not usable)"

echo "-- Building kernel, modules and device trees..."
set -o pipefail
make -j"$(nproc --all)" "${MAKE_ARGS[@]}" headers > /dev/null 2>&1 || fail "make headers failed"
make -j"$(nproc --all)" "${MAKE_ARGS[@]}" Image modules dtbs 2>&1 | tee build.log
BUILD_STATUS=$?
set +o pipefail
cp build.log ../build.log
cp config.log ../config.log 2>/dev/null
cp out/.config ../final.config
if [ "$BUILD_STATUS" -ne 0 ] || [ ! -f out/arch/arm64/boot/Image ]; then
    grep -nE -B2 -A3 'error:|Error [0-9]|undefined symbol' build.log | tail -n 150
    fail "kernel build failed"
fi
command -v ccache &> /dev/null && ccache -s || true

QCOM_DTS="out/arch/arm64/boot/dts/vendor/qcom"
for f in "$A52_DTB" "$A52_DTBO"; do
    [ -s "$QCOM_DTS/$f" ] || fail "no $QCOM_DTS/$f"
done
python3 "$TC/mkdtboimg.py" create out/arch/arm64/boot/dtbo.img "$QCOM_DTS/$A52_DTBO" || fail "could not make dtbo.img"

# --- First-stage modules for vendor_boot -------------------------------------
echo "-- Selecting vendor_boot modules..."
REL="$(cat out/include/config/kernel.release)"
STAGE="$PWD/out/vbmods"
rm -rf "$STAGE"
make "${MAKE_ARGS[@]}" INSTALL_MOD_PATH="$STAGE/modinst" INSTALL_MOD_STRIP=1 modules_install > /dev/null ||
    fail "modules_install failed"
MODLIB="$STAGE/modinst/lib/modules/$REL"
FLAT="$STAGE/flat/lib/modules/$REL"
SEL="$STAGE/sel/lib/modules/$REL"
mkdir -p "$FLAT" "$SEL"
DUPES=$(find "$MODLIB" -name '*.ko' -printf '%f\n' | sort | uniq -d)
[ -z "$DUPES" ] || fail "duplicate .ko basenames: $DUPES"
find "$MODLIB" -name '*.ko' -exec cp -f {} "$FLAT/" \;
depmod -b "$STAGE/flat" "$REL" || fail "depmod failed"
python3 scripts/gen_vendor_boot_modules.py --dir "$FLAT" --out "$SEL" --builtin "$MODLIB/modules.builtin" ||
    fail "gen_vendor_boot_modules.py failed (its REQUIRED_MODULES list is taoyao's)"
cp -f "$MODLIB/modules.builtin" "$MODLIB/modules.builtin.modinfo" "$MODLIB/modules.order" "$SEL/" 2>/dev/null || true
depmod -b "$STAGE/sel" "$REL" || fail "depmod of the vendor_boot set failed"
FIRST_KO="$(ls "$SEL"/*.ko 2>/dev/null | head -n 1)"
[ -n "$FIRST_KO" ] || fail "no modules selected for vendor_boot"
VMAGIC="$(modinfo -F vermagic "$FIRST_KO")"
[ "${VMAGIC%% *}" = "$REL" ] || fail "module vermagic (${VMAGIC%% *}) != kernel.release ($REL)"
echo "   -> $(ls "$SEL"/*.ko | wc -l) modules, $REL"

echo "-- Exporting build versions..."
KSU_NAME=$(grep -m 1 -e "-- BakaSU version name:" build.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
KSU_CODE=$(grep -m 1 -e "-- BakaSU version code:" build.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
SUSFS_VER=$(grep -m 1 -e "-- SUSFS_VERSION:" build.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
BBG_VER=$(grep -m 1 -e "-- BBG version:" build.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
NOMOUNT_VER=$(grep -m 1 "NOMOUNT_BASE_VERSION" fs/nomount/nomount.h 2>/dev/null | awk -F'"' '{print $2}' | tr -d '[:space:]')
cd "$REPO_ROOT" || exit 1
{
    echo "KSU_NAME=${KSU_NAME:-N/A}"
    echo "KSU_CODE=${KSU_CODE:-N/A}"
    echo "SUSFS_VER=${SUSFS_VER:-N/A}"
    echo "BBG_VER=${BBG_VER:-N/A}"
    echo "NOMOUNT_VER=${NOMOUNT_VER:-N/A}"
} >> release_info.txt

# --- Flashable zip: the 5.4 UNICA flasher, plus vendor_boot ------------------
UNICA_BOOT_IMAGE="$DUMP_DIR/boot.img"
UNICA_DTBO_IMAGE="out/arch/arm64/boot/dtbo.img"
UNICA_VENDOR_BOOT_IMAGE="$DUMP_DIR/vendor_boot.img"
UNICA_VENDOR_DTB="$PWD/$KERNEL_DIR/$QCOM_DTS/$A52_DTB"
UNICA_VENDOR_MODULES="$SEL"
source scripts/external/unica-sm7325.sh
echo "-- Done: $ZIPNAME"
true
