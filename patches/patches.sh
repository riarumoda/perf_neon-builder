#!/bin/bash

# Patcher helper - 1.8
_patch_api_url() {
    sed -E 's#^https://github\.com/([^/]+)/([^/]+)/commit/([0-9a-fA-F]+)\.patch$#https://api.github.com/repos/\1/\2/commits/\3#' <<< "$1"
}

# Patch applier - 1.8
apply_patches() {
    for patch_url in "$@"; do
        echo "-- Applying patch: $(basename "$patch_url")"
        patch_url="$(_patch_api_url "$patch_url")"
        rm -f /tmp/temp_patch.patch
        if [[ -z "${GITHUB_TOKEN:-}" ]]; then
            curl -sL --fail --retry 3 -H "Accept: application/vnd.github.patch" "$patch_url" -o /tmp/temp_patch.patch || true
        else
            curl -sL --fail --retry 3 -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github.patch" "$patch_url" -o /tmp/temp_patch.patch || true
        fi
        if [ -s /tmp/temp_patch.patch ]; then
            patch -s -p1 --fuzz=5 < /tmp/temp_patch.patch || { echo "Fatal: Failed to apply patch!"; exit 1; }
        else
            echo "Fatal: Failed to download patch from $patch_url"
            exit 1
        fi
    done
}

# Commit reverter - 1.8
revert_commit() {
    for patch_url in "$@"; do
        echo "-- Reverting commit: $(basename "$patch_url")"
        patch_url="$(_patch_api_url "$patch_url")"
        rm -f /tmp/temp_revert.patch
        if [[ -z "${GITHUB_TOKEN:-}" ]]; then
            curl -sL --fail --retry 3 -H "Accept: application/vnd.github.patch" "$patch_url" -o /tmp/temp_revert.patch || true
        else
            curl -sL --fail --retry 3 -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github.patch" "$patch_url" -o /tmp/temp_revert.patch || true
        fi
        if [ -s /tmp/temp_revert.patch ]; then
            patch -R -s -p1 < /tmp/temp_revert.patch || { echo "Fatal: Failed to revert commit!"; exit 1; }
        else
            echo "Fatal: Failed to download revert patch from $patch_url"
            exit 1
        fi
    done
}

# Config helper - 1.8
# set_config <defconfig> KEY=VALUE...  (replaces any existing entry)
set_config() {
    cfg="$1"; shift
    for kv in "$@"; do
        key="${kv%%=*}"
        sed -i -e "/^${key}=/d" -e "/^# ${key} is not set[[:space:]]*$/d" "$cfg"
        echo "$kv" >>"$cfg"
    done
}

# Patcher - 2.0
echo " -- Applying device specific patches..."
source "patches/$DEVICE/$OS.sh" || { echo "-- ERROR: could not load device patches"; exit 1; }

# Lineage Hide procfs scrub: rewrite LineageOS names in procfs path output
# (fs/proc/base.c, fs/seq_file.c) and scrub the dirty suffix. Does not require
# KernelSU, so it runs here with the device patches independently of goodies.
lineage_hide_procfs() {
    local tree="$1"
    local dir script patcher

    echo " -- Applying Lineage Hide procfs scrub..."
    dir=$(mktemp -d) || { echo "-- Fatal: could not create temp dir for Lineage Hide!"; exit 1; }
    script="add_sus_lineage_hide.sh"
    if ! curl -fsSL --retry 3 \
        "https://raw.githubusercontent.com/3515615107/Lineage_Hide/refs/heads/main/scripts/patch/$script" \
        -o "$dir/$script"; then
        echo "-- Fatal: could not download Lineage Hide $script!"
        rm -rf "$dir"
        exit 1
    fi

    patcher="$dir/$script"
    # Device patch scripts already neutralize the dirty suffix with a bare ":",
    # and some trees never had the marker at all. The upstream patcher only
    # recognizes the bare printf or its ": printf ..." form, so skip just the
    # setlocalversion scrub and keep the procfs patch.
    if [ -f "$tree/scripts/setlocalversion" ] &&
       ! grep -qF "printf '%s' -dirty" "$tree/scripts/setlocalversion"; then
        echo "-- Lineage Hide: Dirty suffix already scrubbed or unsupported, skipping setlocalversion..."
        python3 - "$patcher" <<'PY' || { echo "-- Fatal: could not adapt Lineage Hide patcher!"; rm -rf "$dir"; exit 1; }
import sys

path = sys.argv[1]
src = open(path).read()
anchor = "\nresults = []\n"
override = (
    "\ndef plan_setlocalversion_apply(text):\n"
    "    return text, \"skipped\"\n"
)
if anchor not in src:
    raise SystemExit("cannot find results marker in patcher")
open(path, "w").write(src.replace(anchor, override + anchor, 1))
PY
    fi

    if ! bash "$patcher" "$tree"; then
        echo "-- Fatal: Lineage Hide procfs patcher failed!"
        rm -rf "$dir"
        exit 1
    fi

    rm -rf "$dir"
}
lineage_hide_procfs "$PWD/$KERNEL_DIR"
