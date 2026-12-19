#!/bin/bash
cd "$KERNEL_DIR"

# Specific tweaks
echo "-- Getting rid of the dirty flag..."
sed -i "s/printf '%s' -dirty/:/g" scripts/setlocalversion

echo "-- Trimming compiler/linker details from /proc/version..."
sed -i "s|sed 's/\[\[:space:\]\]\*\$//')|sed 's/[[:space:]]*\$//;s/ ([^()]*)//g')|g" scripts/mkcompile_h

echo "-- Disabling IKHeaders..."
sed -i 's/CONFIG_IKHEADERS=y/# CONFIG_IKHEADERS is not set/g' $FINAL_DEFCONFIG
cd ..
