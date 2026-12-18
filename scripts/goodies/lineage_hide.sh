#!/bin/bash
# Lineage Hide (KernelSU): harden BakaSU's SELinux context probes by blocking
# privileged context lookups from app UIDs (selinuxfs context/access,
# /proc/self/attr/current and security.selinux setxattr). The procfs lineage
# scrub does not require KernelSU and runs in patches/patches.sh before
# goodies. The patcher is fetched from upstream at build time so it always
# tracks the latest fixes.

LINEAGE_HIDE_SELINUX_SCRIPT="selinux_hide_expand.sh"
LINEAGE_HIDE_SELINUX_URL="https://raw.githubusercontent.com/3515615107/Lineage_Hide/refs/heads/main/scripts/patch/$LINEAGE_HIDE_SELINUX_SCRIPT"

lineage_hide_apply() {
    local tree="${1:-$PWD}"
    local dir

    echo "-- Lineage Hide: Fetching upstream SELinux patcher..."
    dir=$(mktemp -d) || { echo "-- Fatal: could not create temp dir for Lineage Hide!"; exit 1; }

    if ! curl -fsSL --retry 3 "$LINEAGE_HIDE_SELINUX_URL" -o "$dir/$LINEAGE_HIDE_SELINUX_SCRIPT"; then
        echo "-- Fatal: could not download Lineage Hide $LINEAGE_HIDE_SELINUX_SCRIPT!"
        rm -rf "$dir"
        exit 1
    fi

    # Accepts either the kernel root (KernelSU/ or drivers/kernelsu symlink) or
    # the KernelSU repo root.
    if ! bash "$dir/$LINEAGE_HIDE_SELINUX_SCRIPT" "$tree"; then
        echo "-- Fatal: Lineage Hide SELinux patcher failed!"
        rm -rf "$dir"
        exit 1
    fi

    rm -rf "$dir"
}
