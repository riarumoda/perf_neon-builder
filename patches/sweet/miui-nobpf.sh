#!/bin/bash
cd "$KERNEL_DIR"

# Specific tweaks
echo "-- Removing -openela from kernel version..."
sed -i 's/^EXTRAVERSION = -openela$/EXTRAVERSION =/' Makefile

echo "-- Getting rid of the dirty flag..."
sed -i "s/printf '%s' -dirty/:/g" scripts/setlocalversion

echo "-- Disabling IKHeaders..."
sed -i 's/CONFIG_IKHEADERS=y/# CONFIG_IKHEADERS is not set/g' $FINAL_DEFCONFIG
cd ..
