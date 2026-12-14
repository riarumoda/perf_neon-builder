#!/bin/bash
# Lineage Hide: scrub LineageOS names from procfs path output and harden
# BakaSU's SELinux context probes. The patchers are fetched from upstream at
# build time so they always track the latest fixes.

LINEAGE_HIDE_RAW="https://raw.githubusercontent.com/3515615107/Lineage_Hide/refs/heads/main/scripts/patch"
LINEAGE_HIDE_PATCHERS=(
    add_sus_lineage_hide.sh
    aosp_selinux_hide.sh
)

lineage_hide_apply() {
    local tree="${1:-$PWD}"
    local dir script patcher

    echo "-- Lineage Hide: Fetching upstream patchers..."
    dir=$(mktemp -d) || { echo "-- Fatal: could not create temp dir for Lineage Hide!"; exit 1; }

    for script in "${LINEAGE_HIDE_PATCHERS[@]}"; do
        if ! curl -fsSL --retry 3 "$LINEAGE_HIDE_RAW/$script" -o "$dir/$script"; then
            echo "-- Fatal: could not download Lineage Hide $script!"
            rm -rf "$dir"
            exit 1
        fi
    done

    patcher="$dir/add_sus_lineage_hide.sh"
    # Device patch scripts already neutralize the dirty suffix with a bare ":",
    # and some trees never had the marker at all. The upstream patcher only
    # recognizes the bare printf or its ": printf ..." form, so skip just the
    # setlocalversion scrub and keep the procfs/SELinux patches.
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

    if ! bash "$dir/aosp_selinux_hide.sh" "$tree"; then
        echo "-- Fatal: Lineage Hide SELinux patcher failed!"
        rm -rf "$dir"
        exit 1
    fi

    rm -rf "$dir"
}
