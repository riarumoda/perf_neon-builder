#!/bin/bash
# UNICA flasher packaging for SM7325 devices
# Sourced from build.sh after the kernel has been compiled.

# Resolve the LineageOS codename and DTBO path for this device
if [ -n "$UNICA_CODENAME" ]; then
    CODENAME="$UNICA_CODENAME"
elif [[ "$DEVICE" == "a52" ]]; then
    CODENAME="a52sxq"
else
    CODENAME="${DEVICE}xq"
fi
DTBO_DIR="${UNICA_DTBO_DIR:-arch/arm64/boot/dts/samsung/$DEVICE/$CODENAME}"

# .dtbo files live under out/ for O=out builds, next to the sources otherwise.
if [ -z "${UNICA_DTBO_IMAGE:-}" ]; then
    if compgen -G "$PWD/$KERNEL_DIR/out/$DTBO_DIR/*.dtbo" > /dev/null; then
        DTBO_DIR="out/$DTBO_DIR"
    elif ! compgen -G "$PWD/$KERNEL_DIR/$DTBO_DIR/*.dtbo" > /dev/null; then
        echo "-- ERROR: no .dtbo files found for $CODENAME"
        exit 1
    fi
fi

# Direct API override, then the token-authenticated API, then the update channel.
magisk_apk_url() {
    local url channel gh=()
    [ -n "${MAGISK_APK_URL:-}" ] && { echo "$MAGISK_APK_URL"; return 0; }
    [ -n "${GITHUB_TOKEN:-}" ] && gh=(-H "Authorization: Bearer $GITHUB_TOKEN")

    url="$(curl -fsSL --retry 2 "${gh[@]}" \
        "https://api.github.com/repos/topjohnwu/Magisk/releases/latest" 2>/dev/null |
        grep -oE '"browser_download_url": *"[^"]+\.apk"' | grep -v 'app-debug' | head -n 1 | cut -d'"' -f4)"
    [ -n "$url" ] && { echo "$url"; return 0; }

    for channel in stable beta canary; do
        url="$(curl -fsSL --retry 2 \
            "https://raw.githubusercontent.com/topjohnwu/magisk-files/master/$channel.json" 2>/dev/null |
            grep -oE '"link": *"[^"]+\.apk"' | head -n 1 | cut -d'"' -f4)"
        [ -n "$url" ] && { echo "$url"; return 0; }
    done
    return 1
}

# Prepare boot image tools
BIN_DIR="$PWD/$KERNEL_DIR/clang/bin"
mkdir -p "$BIN_DIR"
# UNICA_REPACK_ON_DEVICE=true (the 6.12 build) also needs the arm64 magiskboot,
# which the flasher runs in recovery.
NEED_ARM64_MB=false
[ "${UNICA_REPACK_ON_DEVICE:-false}" = "true" ] && [ ! -s "$BIN_DIR/magiskboot-arm64" ] && NEED_ARM64_MB=true
if [ ! -x "$BIN_DIR/magiskboot" ] || [ "$NEED_ARM64_MB" = "true" ]; then
    echo "-- Downloading magiskboot..."
    APK_URL="$(magisk_apk_url)" || APK_URL=""
    [ -n "$APK_URL" ] || { echo "-- ERROR: could not resolve Magisk APK URL (set MAGISK_APK_URL)"; exit 1; }
    echo "   -> $APK_URL"
    MAGISK_APK="$BIN_DIR/magisk.apk"
    curl -fsSL --retry 5 --retry-all-errors -o "$MAGISK_APK" "$APK_URL" ||
        { rm -f "$MAGISK_APK"; echo "-- ERROR: failed to download $APK_URL"; exit 1; }
    unzip -p "$MAGISK_APK" "lib/x86_64/libmagiskboot.so" > "$BIN_DIR/magiskboot" 2>/dev/null
    unzip -p "$MAGISK_APK" "lib/arm64-v8a/libmagiskboot.so" > "$BIN_DIR/magiskboot-arm64" 2>/dev/null
    rm -f "$MAGISK_APK"
    [ -s "$BIN_DIR/magiskboot" ] || { echo "-- ERROR: $APK_URL has no lib/x86_64/libmagiskboot.so"; exit 1; }
    [ -s "$BIN_DIR/magiskboot-arm64" ] || { echo "-- ERROR: $APK_URL has no lib/arm64-v8a/libmagiskboot.so"; exit 1; }
    chmod +x "$BIN_DIR/magiskboot" "$BIN_DIR/magiskboot-arm64"
fi
if [ ! -x "$BIN_DIR/avbtool" ]; then
    echo "-- Downloading avbtool..."
    AVBTOOL_URL="https://android.googlesource.com/platform/external/avb/+/refs/heads/master/avbtool.py?format=TEXT"
    curl -sL "$AVBTOOL_URL" | base64 --decode -i > "$BIN_DIR/avbtool"
    chmod +x "$BIN_DIR/avbtool"
fi

# Download the stock boot image used as the repack base. With
# UNICA_REPACK_ON_DEVICE=true there is none: the flasher repacks the boot and
# vendor_boot already on the phone, so the zip fits whatever ROM is installed.
REPACK_ON_DEVICE="${UNICA_REPACK_ON_DEVICE:-false}"
if [ "$REPACK_ON_DEVICE" != "true" ]; then
    echo "-- Downloading stock boot image..."
    mkdir -p "$BIN_DIR/images"
    STOCK_BOOT="$BIN_DIR/images/boot.img"
    if [ -n "$UNICA_BOOT_URL" ]; then
        BOOT_URL="$UNICA_BOOT_URL"
    else
        BOOT_URL="$(curl -s "https://download.lineageos.org/api/v2/devices/$CODENAME/builds" | grep -oE 'https://[^\"]+/boot\.img' | head -n 1)"
    fi
    [ -n "$BOOT_URL" ] || { echo "-- ERROR: could not find boot.img download link for $CODENAME"; exit 1; }
    curl -sSL --retry 5 --retry-all-errors --retry-delay 5 -o "$STOCK_BOOT" "$BOOT_URL"
    ls -alhZ "$STOCK_BOOT"
fi

# Build the DTBO image, or reuse the one UNICA_DTBO_IMAGE points at.
DTBO_IMG="$PWD/$KERNEL_DIR/out/arch/arm64/boot/dtbo.img"
if [ -n "${UNICA_DTBO_IMAGE:-}" ]; then
    echo "-- Using dtbo image produced by the build..."
    DTBO_SRC="$PWD/$KERNEL_DIR/$UNICA_DTBO_IMAGE"
    [ -f "$DTBO_SRC" ] || { echo "-- ERROR: dtbo image not found at $DTBO_SRC"; exit 1; }
    if [ "$(readlink -f "$DTBO_SRC")" != "$(readlink -f "$DTBO_IMG")" ]; then
        cp "$DTBO_SRC" "$DTBO_IMG"
    fi
else
    echo "-- Generating dtbo image..."
    MKDTBOIMG="$PWD/$KERNEL_DIR/out/mkdtboimg.py"
    curl -sSL "https://android.googlesource.com/platform/system/libufdt/+/refs/heads/main/utils/src/mkdtboimg.py?format=TEXT" | base64 -d > "$MKDTBOIMG"
    chmod +x "$MKDTBOIMG"
    ( cd "$KERNEL_DIR" && python3 "$MKDTBOIMG" create out/arch/arm64/boot/dtbo.img "$DTBO_DIR"/*.dtbo ) \
        || { echo "-- ERROR: failed to generate dtbo image from $DTBO_DIR"; exit 1; }
fi
[ -s "$DTBO_IMG" ] || { echo "-- ERROR: dtbo image is missing or empty at $DTBO_IMG"; exit 1; }

IMAGE_FILE="$PWD/$KERNEL_DIR/out/arch/arm64/boot/Image"
if [ "$REPACK_ON_DEVICE" = "true" ]; then
    # Staged for the flasher: the kernel, the vendor_boot dtb
    # (UNICA_VENDOR_DTB), the first-stage modules (UNICA_VENDOR_MODULES: a
    # depmod'ed dir with modules.load) and the arm64 magiskboot.
    # UNICA_FSTAB_EROFS=true makes the flasher add erofs entries for vendor,
    # product and odm to the first-stage fstab.
    echo "-- Staging the on-device repack..."
    [ -s "$IMAGE_FILE" ] || { echo "-- ERROR: no kernel at $IMAGE_FILE"; exit 1; }
    [ -s "$UNICA_VENDOR_DTB" ] || { echo "-- ERROR: no dtb at $UNICA_VENDOR_DTB"; exit 1; }
    [ -f "$UNICA_VENDOR_MODULES/modules.load" ] || { echo "-- ERROR: no modules.load in $UNICA_VENDOR_MODULES"; exit 1; }
else
    # Unpack the stock boot image, replace its kernel and repack it
    echo "-- Rebuilding boot image..."
    TMP_DIR="$PWD/$KERNEL_DIR/out/arch/arm64/boot/tmp"
    REPACKED_BOOT="$PWD/$KERNEL_DIR/out/arch/arm64/boot/boot.img"
    rm -rf "$TMP_DIR"
    mkdir -p "$TMP_DIR"
    cp "$STOCK_BOOT" "$TMP_DIR/boot.img"
    (
        cd "$TMP_DIR"
        "$BIN_DIR/avbtool" erase_footer --image "boot.img"
        "$BIN_DIR/magiskboot" unpack boot.img
        rm -f kernel
        cp "$IMAGE_FILE" kernel
        "$BIN_DIR/magiskboot" repack boot.img boot-repacked.img
        cp boot-repacked.img "$REPACKED_BOOT"
    ) || { echo "-- ERROR: could not repack boot.img"; exit 1; }
fi

# Stage the UNICA flasher package
echo "-- Staging UNICA package..."
rm -rf output
mkdir -p output/images output/META-INF/com/google/android
cp "$KERNEL_DIR/out/arch/arm64/boot/dtbo.img" output/images/dtbo.img
if [ "$REPACK_ON_DEVICE" = "true" ]; then
    mkdir -p output/repack/modules
    cp "$IMAGE_FILE" output/repack/kernel
    cp "$UNICA_VENDOR_DTB" output/repack/dtb
    cp "$BIN_DIR/magiskboot-arm64" output/repack/magiskboot
    for f in "$UNICA_VENDOR_MODULES"/*; do
        [ -f "$f" ] && cp "$f" output/repack/modules/
    done
    [ "${UNICA_FSTAB_EROFS:-false}" = "true" ] && : > output/repack/fstab-erofs
else
    cp "$REPACKED_BOOT" output/images/boot.img
fi
echo "# Dummy file; update-binary is a shell script." > output/META-INF/com/google/android/updater-script
touch output/META-INF/com/google/android/update-binary
chmod +x scripts/external/update-binary-sm7325.sh
bash scripts/external/update-binary-sm7325.sh

# Zip the final flasher
echo "-- Zipping UNICA package..."
[ -n "$ZIP_PREFIX" ] || { echo "-- ERROR: ZIP_PREFIX is not set in devices/$DEVICE/$OS.conf"; exit 1; }
ZIPNAME="$ZIP_PREFIX-$BUILD_DATE.zip"
cd output
zip -rq9 "../$ZIPNAME" ./*
cd ..
