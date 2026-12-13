#!/system/bin/sh
# sm7325-common's product.prop sets ro.bpf.kver_override=5.10.x so the BPF
# loader accepts the 5.4 kernel. On a 6.x kernel that spoof is wrong, so drop
# it before init triggers load_bpf_programs (right after post-fs-data).
# /product is never touched: on a 5.4 kernel this script exits, and without a
# KernelSU kernel it never runs, so the override comes back on its own.

PROP=ro.bpf.kver_override
MODDIR=${0%/*}

major=$(uname -r | cut -d. -f1)
case "$major" in
    '' | *[!0-9]*) exit 0 ;;
esac
[ "$major" -ge 6 ] || exit 0

value=$(getprop "$PROP")
[ -n "$value" ] || exit 0

if command -v resetprop >/dev/null 2>&1; then
    resetprop -d "$PROP"
else
    /data/adb/ksud resetprop -d "$PROP"
fi

# Leave a note of what was removed, for checking with: cat <module>/last_run
echo "kernel $(uname -r): removed $PROP=$value" > "$MODDIR/last_run"
