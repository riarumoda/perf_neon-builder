#!/bin/bash
# Lineage Hide (KernelSU): harden BakaSU's SELinux context probes. The procfs
# lineage scrub does not require KernelSU and runs in patches/patches.sh before
# goodies. The patcher is fetched from upstream at build time so it always
# tracks the latest fixes.

LINEAGE_HIDE_SELINUX_URL="https://raw.githubusercontent.com/3515615107/Lineage_Hide/refs/heads/main/scripts/patch/aosp_selinux_hide.sh"

lineage_hide_apply() {
    local tree="${1:-$PWD}"
    local dir

    echo "-- Lineage Hide: Fetching upstream SELinux patcher..."
    dir=$(mktemp -d) || { echo "-- Fatal: could not create temp dir for Lineage Hide!"; exit 1; }

    if ! curl -fsSL --retry 3 "$LINEAGE_HIDE_SELINUX_URL" -o "$dir/aosp_selinux_hide.sh"; then
        echo "-- Fatal: could not download Lineage Hide aosp_selinux_hide.sh!"
        rm -rf "$dir"
        exit 1
    fi

    if ! bash "$dir/aosp_selinux_hide.sh" "$tree"; then
        echo "-- Fatal: Lineage Hide SELinux patcher failed!"
        rm -rf "$dir"
        exit 1
    fi

    rm -rf "$dir"
}
