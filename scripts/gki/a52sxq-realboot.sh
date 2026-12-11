#!/bin/bash
# a52sxq Linux 6.12 (GKI + Qualcomm KERNEL.PLATFORM.5.0 BSP): built apart from the
# 5.4 flow. Sourced by build.sh right after the clone (TREE_BUILD in the device conf).
#
# The phone's 5.4 vendor_boot has no vendor modules and the 5.4 device tree, so a
# 6.12 kernel alone cannot boot. The tree's own build.sh builds the GKI Image, every
# vendor module and the a52sxq device trees; its realboot step then makes boot.img,
# vendor_boot.img (first-stage modules + merged board dtb) and dtbo.img from the
# ROM's own images (DUMP). Those three images are what the zip flashes.

REPO_ROOT="$PWD"
TC="$REPO_ROOT/toolchain"        # cached by CI under a hash of scripts/gki/toolchain.env
AOSP="https://android.googlesource.com"
source scripts/gki/toolchain.env

fail() { echo "-- ERROR: $*"; exit 1; }
mkdir -p "$TC/bin"
export PATH="$TC/bin:$PATH"

# --- Toolchain (each piece is reused when the CI cache already has it) --------
if [ -x "$TC/$CLANG_VERSION/bin/clang" ]; then
    echo "-- Using cached $CLANG_VERSION"
else
    echo "-- Setting up $CLANG_VERSION..."
    rm -rf "${TC:?}/$CLANG_VERSION" "${TC:?}/$CLANG_VERSION.tmp"
    curl -fsSL --retry 5 --retry-all-errors --retry-delay 5 -o "$TC/clang.tar.gz" \
        "$AOSP/platform/prebuilts/clang/host/linux-x86/+archive/$CLANG_COMMIT/$CLANG_VERSION.tar.gz" ||
        fail "could not download $CLANG_VERSION"
    mkdir -p "$TC/$CLANG_VERSION.tmp"
    tar -xzf "$TC/clang.tar.gz" -C "$TC/$CLANG_VERSION.tmp" || fail "could not extract $CLANG_VERSION"
    mv "$TC/$CLANG_VERSION.tmp" "$TC/$CLANG_VERSION"
    rm -f "$TC/clang.tar.gz"
fi
CLANG_REAL="$TC/$CLANG_VERSION/bin"
"$CLANG_REAL/clang" --version | head -n 1 || fail "clang is not usable"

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
rustup default "$RUST_VERSION" &> /dev/null || fail "could not select rustc $RUST_VERSION"   # rustfmt/cargo proxies on PATH
# rustup toolchain install can skip --component in a fresh RUSTUP_HOME: add rust-src
# (the kernel's Rust needs core's source) and rustfmt explicitly, and check.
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

# realboot's image tools (AOSP): mkbootimg, unpack_bootimg, avbtool, mkdtboimg
if [ -f "$TC/mkbootimg/mkbootimg.py" ] && [ -f "$TC/avbtool.py" ] && [ -f "$TC/mkdtboimg.py" ]; then
    echo "-- Using cached AOSP image tools"
else
    echo "-- Setting up AOSP image tools..."
    rm -rf "${TC:?}/mkbootimg"; mkdir -p "$TC/mkbootimg"
    # googlesource answers 503 at times: fetch each file whole, with long retries
    fetch() { curl -fsSL --retry 8 --retry-all-errors --retry-delay 15 -o "$1" "$2"; }
    fetch "$TC/mkbootimg.tar.gz" "$AOSP/platform/system/tools/mkbootimg/+archive/$MKBOOTIMG_COMMIT.tar.gz" &&
        tar -xzf "$TC/mkbootimg.tar.gz" -C "$TC/mkbootimg" && rm -f "$TC/mkbootimg.tar.gz" ||
        fail "could not download mkbootimg"
    fetch "$TC/avbtool.b64" "$AOSP/platform/external/avb/+/$AVB_COMMIT/avbtool.py?format=TEXT" &&
        base64 -d "$TC/avbtool.b64" > "$TC/avbtool.py" && rm -f "$TC/avbtool.b64" ||
        fail "could not download avbtool"
    fetch "$TC/mkdtboimg.b64" "$AOSP/platform/system/libufdt/+/$LIBUFDT_COMMIT/utils/src/mkdtboimg.py?format=TEXT" &&
        base64 -d "$TC/mkdtboimg.b64" > "$TC/mkdtboimg.py" && rm -f "$TC/mkdtboimg.b64" ||
        fail "could not download mkdtboimg"
fi
if [ -f "$TC/abl-libufdt/ufdt_overlay.c" ]; then
    echo "-- Using cached ABL libufdt"
else
    echo "-- Setting up ABL libufdt..."
    rm -rf "${TC:?}/abl-libufdt" "${TC:?}/abl-libufdt.tmp"; mkdir -p "$TC/abl-libufdt.tmp"
    curl -fsSL --retry 6 --retry-all-errors --retry-delay 20 -o "$TC/abl-libufdt.tar.gz" \
        "https://git.codelinaro.org/clo/la/abl/tianocore/edk2/-/archive/$ABL_EDK2_COMMIT/edk2-$ABL_EDK2_COMMIT.tar.gz?path=EmbeddedPkg/Library/LibUfdt" ||
        fail "could not download the ABL libufdt"
    tar -xzf "$TC/abl-libufdt.tar.gz" -C "$TC/abl-libufdt.tmp" --strip-components=4 ||
        fail "could not extract the ABL libufdt"
    [ -f "$TC/abl-libufdt.tmp/ufdt_overlay.c" ] || fail "ABL libufdt archive has no ufdt_overlay.c"
    mv "$TC/abl-libufdt.tmp" "$TC/abl-libufdt"; rm -f "$TC/abl-libufdt.tar.gz"
fi
export ABL_LIBUFDT="$TC/abl-libufdt"
for tool in mkbootimg:mkbootimg/mkbootimg.py unpack_bootimg:mkbootimg/unpack_bootimg.py avbtool:avbtool.py; do
    printf '#!/bin/sh\nexec python3 "%s" "$@"\n' "$TC/${tool#*:}" > "$TC/bin/${tool%%:*}"
    chmod +x "$TC/bin/${tool%%:*}"
done
for t in unpack_bootimg mkbootimg avbtool fdtget fdtput fdtoverlay dtc lz4 depmod modinfo python3 cpio cpp rsync pahole gcc; do
    command -v "$t" &> /dev/null || fail "tool $t missing"
done
# Every piece is in place: CI saves toolchain/ only when this marker exists.
: > "$TC/.complete"

# ccache: the tree's build.sh runs make with LLVM=$CLANG/, so hand it a copy of
# the clang bin dir where clang/clang++ go through ccache and every other tool
# is a symlink. CI restores and saves ~/.ccache.
CLANG="$CLANG_REAL"
if command -v ccache &> /dev/null; then
    CW="$REPO_ROOT/clang-ccache"
    rm -rf "${CW:?}"; mkdir -p "$CW/bin"
    ln -s "$TC/$CLANG_VERSION/lib" "$CW/lib"
    for f in "$CLANG_REAL"/*; do ln -s "$f" "$CW/bin/$(basename "$f")"; done
    for c in clang clang++; do
        rm -f "$CW/bin/$c"
        printf '#!/bin/sh\nexec ccache "%s" "$@"\n' "$CLANG_REAL/$c" > "$CW/bin/$c"
        chmod +x "$CW/bin/$c"
    done
    export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}" CCACHE_MAXSIZE="5G"
    export CCACHE_COMPILERCHECK="string:$CLANG_VERSION"
    ccache -z &> /dev/null || true
    CLANG="$CW/bin"
    echo "-- Enabling ccache ($(ccache --version | head -n 1), $CCACHE_DIR, max $CCACHE_MAXSIZE)"
fi
export LIBCLANG_PATH="$TC/$CLANG_VERSION/lib"

# --- DUMP: the ROM's boot/vendor_boot/dtbo/vbmeta + the phone's live.dtb --------
# The DUMP repo is public: its live.dtb has the phone's ids blanked (zeros).
if [ -n "${REALBOOT_DUMP_DIR:-}" ]; then
    DUMP_DIR="$(cd "$REALBOOT_DUMP_DIR" && pwd)" || fail "REALBOOT_DUMP_DIR=$REALBOOT_DUMP_DIR not found"
else
    echo "-- Fetching realboot DUMP from $REALBOOT_DUMP_REPO..."
    DUMP_DIR="$REPO_ROOT/realboot-dump"
    rm -rf "$DUMP_DIR"
    GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone -q --depth=1 "https://github.com/${REALBOOT_DUMP_REPO}.git" "$DUMP_DIR" ||
        fail "could not clone $REALBOOT_DUMP_REPO"
fi
for f in boot.img vendor_boot.img dtbo.img vbmeta.img live.dtb; do
    [ -f "$DUMP_DIR/$f" ] || fail "DUMP has no $f"
done
(cd "$DUMP_DIR" && sha256sum boot.img vendor_boot.img dtbo.img vbmeta.img | sed 's/^/   /')
# A live.dtb straight from a phone (REALBOOT_DUMP_DIR) carries its serial and
# device ids in bootargs. realboot's output can quote bootloader arguments, and CI
# logs and artifacts are public, so those values are scrubbed from everything this
# job prints or uploads. Blanked values (all zeros, as in the public DUMP) are
# skipped: there is nothing to hide, and runs of zeros would match unrelated text.
python3 -I - "$DUMP_DIR/live.dtb" > "$REPO_ROOT/realboot-private.txt" <<'PY'
import re, struct, sys
b = open(sys.argv[1], "rb").read()
off, strs = struct.unpack(">II", b[8:16]); i = off; path = []; args = []
while i < len(b):
    t = struct.unpack(">I", b[i:i + 4])[0]; i += 4
    if t == 1:
        e = b.index(b"\0", i); path.append(b[i:e].decode()); i = (e + 4) & ~3
    elif t == 2:
        path.pop()
    elif t == 3:
        ln, no = struct.unpack(">II", b[i:i + 8]); i += 8; v = b[i:i + ln]; i = (i + ln + 3) & ~3
        if path == ["", "chosen"] and b[strs + no:b.index(b"\0", strs + no)] == b"bootargs":
            args = v.rstrip(b"\0").decode(errors="replace").split()
    elif t == 9:
        break
for a in args:
    k, _, v = a.partition("=")
    if len(v) >= 8 and set(v) != {"0"} and re.search(r"serial|did|kg\.|imei|uid|mac|\.un$", k, re.I):
        print(v)
PY
[ $? -eq 0 ] || fail "could not read bootargs from live.dtb"
scrub_private() {
    local f="$1" v
    while read -r v; do sed -i "s/$v/<redacted>/g" "$f"; done < "$REPO_ROOT/realboot-private.txt"
}

# --- Patches and goodies -----------------------------------------------------
# The GKI Image and the vendor module config both start from gki_defconfig, so
# goodies written there end up in the kernel and in the modules' config alike.
export FINAL_DEFCONFIG="arch/arm64/configs/gki_defconfig"
echo "-- Loading device specific patches..."
source scripts/patches.sh
echo "-- Loading goodies..."
source scripts/goodies.sh

# --- Kernel, modules and device trees (the tree's build.sh) -----------------
echo "-- Building kernel, vendor modules and device trees..."
cd "$KERNEL_DIR" || fail "no $KERNEL_DIR"
export CLANG RUSTBIN BINDGEN KBUILD_BUILD_USER KBUILD_BUILD_HOST
export J="$(nproc --all)"
set -o pipefail
./build.sh all 2>&1 | tee build.log
BUILD_STATUS=$?
if [ "$BUILD_STATUS" -ne 0 ]; then
    for log in out/gki.log out/soc.log out/dtbs.log out/vendor/*.log; do
        [ -f "$log" ] && grep -q -E 'error:|Error [0-9]|\*\*\*' "$log" && { echo "== $log"; grep -m 20 -E 'error:|Error [0-9]|\*\*\*' "$log"; }
    done
    cp build.log ../build.log 2>/dev/null
    cp out/gki/.config ../final.config 2>/dev/null
    fail "kernel build failed"
fi

# gki_defconfig builds with Rust (CONFIG_RUST=y, binder's Rust driver): Kconfig
# drops it silently when rustc, bindgen or rust-src is unusable, so check.
cp out/gki/.config ../final.config
grep -q '^CONFIG_RUST=y' out/gki/.config ||
    fail "CONFIG_RUST is off in out/gki/.config (Rust toolchain not usable: scripts/rust_is_available.sh)"

# --- boot, vendor_boot and dtbo (realboot) ----------------------------------
echo "-- Building boot, vendor_boot and dtbo images..."
set +o pipefail
# QEMU_CHECK=0: realboot's QEMU initrd check needs files from the port's workspace;
# it runs below with a generated QEMU tree, as a warning only.
MODEM="${REALBOOT_MODEM:-0}" DUMP="$DUMP_DIR" MKDTBOIMG="$TC/mkdtboimg.py" QEMU_CHECK=0 ./build.sh images > realboot.log 2>&1
BUILD_STATUS=$?
if [ "$BUILD_STATUS" -eq 0 ] && command -v qemu-system-aarch64 &> /dev/null; then
    # tools/qemu-initrd-check.sh: the vendor + boot ramdisk, concatenated as the ABL
    # does, must unpack in the built kernel and start the ROM's first-stage init.
    QD="vendor/bsp612/out/diag/qemu"; mkdir -p "$QD"
    qemu-system-aarch64 -machine "virt,virtualization=on,gic-version=3,dumpdtb=$QD/nores.dtb" \
        -cpu max -smp 2 -m 4G -nographic &> /dev/null
    if [ -s "$QD/nores.dtb" ] && vendor/a52sxq/realboot/tools/qemu-initrd-check.sh "out/realboot/rb-tree" "out/qemu-initrd" >> realboot.log 2>&1; then
        echo "QEMU initrd check: PASS" >> realboot.log
    else
        echo "-- WARNING: QEMU initrd check did not pass (see above); packaging anyway" >> realboot.log
    fi
fi
scrub_private realboot.log
cat realboot.log | tee -a build.log
RB="out/realboot/rb-tree"
if [ -f "$RB/REPORT.txt" ]; then
    scrub_private "$RB/REPORT.txt"
    cp "$RB/REPORT.txt" ../realboot-REPORT.txt
fi
cp build.log ../build.log
cp out/gki/.config ../final.config
cp out/config-not-taken.txt ../config.log 2>/dev/null
[ "$BUILD_STATUS" -eq 0 ] || fail "realboot failed (realboot-REPORT.txt)"
for img in boot vendor_boot dtbo; do
    [ -s "$RB/$img.img" ] || fail "realboot produced no $img.img"
done
if grep -q 'NOT READY TO FLASH' "$RB/REPORT.txt"; then
    sed -n '/NOT READY TO FLASH/,/NOTHING WAS FLASHED/p' "$RB/REPORT.txt"
    # REALBOOT_ACCEPTED_BLOCKERS (device conf): "|"-separated prefixes of blockers
    # known not to stop the phone from booting; any other blocker stops packaging.
    UNACCEPTED=0
    while IFS= read -r b; do
        ok=0
        IFS='|' read -ra accepted <<< "${REALBOOT_ACCEPTED_BLOCKERS:-}"
        for a in "${accepted[@]}"; do [ -n "$a" ] && [ "${b#"$a"}" != "$b" ] && ok=1; done
        if [ "$ok" = 1 ]; then echo "   accepted: $b"; else echo "   NOT accepted: $b"; UNACCEPTED=1; fi
    done < <(sed -n '/NOT READY TO FLASH/,/NOTHING WAS FLASHED/s/^  - //p' "$RB/REPORT.txt")
    if [ "$UNACCEPTED" = 1 ] && [ "${REALBOOT_ALLOW_BLOCKERS:-false}" != "true" ]; then
        fail "realboot found blockers, not packaging (REALBOOT_ACCEPTED_BLOCKERS in the device conf)"
    fi
    echo "-- WARNING: packaging with realboot blockers (see REPORT.txt in the zip)"
fi

echo "-- Exporting build versions..."
KSU_NAME=$(grep -m 1 -e "-- BakaSU version name:" out/gki.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
KSU_CODE=$(grep -m 1 -e "-- BakaSU version code:" out/gki.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
SUSFS_VER=$(grep -m 1 -e "-- SUSFS_VERSION:" out/gki.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
BBG_VER=$(grep -m 1 -e "-- BBG version:" out/gki.log | awk -F': ' '{print $2}' | tr -d '[:space:]')
NOMOUNT_VER=$(grep -m 1 "NOMOUNT_BASE_VERSION" fs/nomount/nomount.h 2>/dev/null | awk -F'"' '{print $2}' | tr -d '[:space:]')
cd "$REPO_ROOT" || exit 1
{
    echo "KSU_NAME=${KSU_NAME:-N/A}"
    echo "KSU_CODE=${KSU_CODE:-N/A}"
    echo "SUSFS_VER=${SUSFS_VER:-N/A}"
    echo "BBG_VER=${BBG_VER:-N/A}"
    echo "NOMOUNT_VER=${NOMOUNT_VER:-N/A}"
} >> release_info.txt

# --- Flashable zip -----------------------------------------------------------
echo "-- Staging 6.12 flasher..."
[ -n "$ZIP_PREFIX" ] || fail "ZIP_PREFIX is not set in devices/$DEVICE/$OS.conf"
rm -rf output612
mkdir -p output612/images output612/META-INF/com/google/android
for img in boot vendor_boot dtbo; do
    cp "$KERNEL_DIR/$RB/$img.img" output612/images/
done
cp "$KERNEL_DIR/$RB/REPORT.txt" output612/REPORT.txt
if grep -rqaF -f realboot-private.txt output612; then
    fail "a device id from live.dtb ended up in the zip contents, not packaging"
fi
rm -f realboot-private.txt
echo "# Dummy file; update-binary is a shell script." > output612/META-INF/com/google/android/updater-script
bash scripts/external/update-binary-sm7325-612.sh output612/META-INF/com/google/android/update-binary ||
    fail "could not write update-binary"
ZIPNAME="$ZIP_PREFIX-$BUILD_DATE.zip"
(cd output612 && zip -rq9 "../$ZIPNAME" ./*) || fail "could not zip $ZIPNAME"
echo "-- Done: $ZIPNAME"
true
