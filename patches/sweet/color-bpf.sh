#!/bin/bash
cd "$KERNEL_DIR"

# Specific tweaks
echo "-- Getting rid of the dirty flag..."
sed -i "s/printf '%s' -dirty/:/g" scripts/setlocalversion

echo "-- Trimming compiler/linker details from /proc/version..."
sed -i "s|sed 's/\[\[:space:\]\]\*\$//')|sed 's/[[:space:]]*\$//;s/ ([^()]*)//g')|g" scripts/mkcompile_h

echo "-- Applying BPF Spoofing..."
sed -i -e 's/^CONFIG_FAKE_UNAME_NONE=y/# CONFIG_FAKE_UNAME_NONE is not set/' \
       -e 's/^# CONFIG_FAKE_UNAME_5_10 is not set/CONFIG_FAKE_UNAME_5_10=y/' $FINAL_DEFCONFIG

echo "-- Disabling IKHeaders..."
sed -i 's/CONFIG_IKHEADERS=y/# CONFIG_IKHEADERS is not set/g' $FINAL_DEFCONFIG

# ColorOS panel tweaks: revert MIUI dimensions, raise minimum backlight.
echo "-- Restoring panel physical dimensions..."
sed -i -e 's/qcom,mdss-pan-physical-width-dimension = <695>;/qcom,mdss-pan-physical-width-dimension = <69>;/' \
       -e 's/qcom,mdss-pan-physical-height-dimension = <1546>;/qcom,mdss-pan-physical-height-dimension = <154>;/' \
       arch/arm64/boot/dts/qcom/xiaomi/sweet/dsi-panel-k6-38-0c-0a-fhd-dsc-video.dtsi \
       arch/arm64/boot/dts/qcom/xiaomi/sweet/dsi-panel-k6-38-0e-0b-fhd-dsc-video.dtsi

echo "-- Raising minimum backlight level..."
sed -i 's/qcom,mdss-dsi-bl-min-level = <4>;/qcom,mdss-dsi-bl-min-level = <47>;/' \
       arch/arm64/boot/dts/qcom/xiaomi/sweet/sweet-sdmmagpie.dtsi

cd ..
