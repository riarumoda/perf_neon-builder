#!/bin/bash
cd "$KERNEL_DIR"

# A subsystem crash (modem, adsp, cdsp) defaults to RESET_SOC, which panics the
# kernel and cold-resets the device without leaving any log behind. Restart the
# crashed subsystem instead.
SSR_REPO="https://github.com/crdroidandroid/android_kernel_xiaomi_sm6150/commit"
SSR_PATCH1="$SSR_REPO/a96d75e8fae4.patch"
SSR_PATCH2="$SSR_REPO/058cc89de375.patch"
SSR_PATCH3="$SSR_REPO/1bcf2ac53da3.patch"
SSR_PATCH4="$SSR_REPO/eaaff4d2092e.patch"

echo "-- Disabling panic on subsystem crash..."
apply_patches "$SSR_PATCH1"
apply_patches "$SSR_PATCH2"
apply_patches "$SSR_PATCH3"
apply_patches "$SSR_PATCH4"

# Specific tweaks
echo "-- Fixing fair scheduler..."
sed -i -e 's/update_load_avg(qcfs_rq, se, 0);/update_load_avg(se, 0);/g' \
       -e 's/update_load_avg(cfs_rq, se, 0);/update_load_avg(se, 0);/g' \
       kernel/sched/fair.c
sed -i '/se_update_runnable/d' kernel/sched/fair.c
sed -i '/assert_list_leaf_cfs_rq/d' kernel/sched/fair.c

echo "-- Disabling modversions..."
sed -i 's/^CONFIG_MODVERSIONS=y/# CONFIG_MODVERSIONS is not set/' $FINAL_DEFCONFIG

# tune default configs
echo "-- Tuning default configs..."
echo "CONFIG_LTO_CLANG=y" >> $FINAL_DEFCONFIG
echo "CONFIG_THINLTO=y" >> $FINAL_DEFCONFIG
echo "CONFIG_MODULE_REL_CRCS=y" >> $FINAL_DEFCONFIG
echo "CONFIG_SECURITY_SELINUX_DEVELOP=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_CRYPT=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_DEFAULT_KEY=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_SNAPSHOT=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_UEVENT=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_VERITY=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_VERITY_FEC=y" >> $FINAL_DEFCONFIG
echo "CONFIG_DM_BOW=y" >> $FINAL_DEFCONFIG

cd ..
