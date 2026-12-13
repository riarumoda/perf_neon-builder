#!/bin/bash

# Export nomount variables
NOMOUNT_SETUP_URI="https://raw.githubusercontent.com/maxsteeel/nomount/refs/heads/master/kernel/setup.sh"
NOMOUNT_SETUP_BRANCH="dev"

# Setup nomount
cd $KERNEL_DIR
echo "-- NoMount: Running setup script..."
curl -LSs --fail --retry 3 -H "Authorization: Bearer $GITHUB_TOKEN" "$NOMOUNT_SETUP_URI" | bash -s "$NOMOUNT_SETUP_BRANCH" &> /dev/null || { echo "-- Fatal: NoMount setup script failed to download/run!"; exit 1; }
# mod_kobj_parent_backup is only used under #ifdef MODULE; built in, it is an
# unused static that -Werror rejects (upstream dev since 2026-12-12).
if grep -q '^static struct kobject \*mod_kobj_parent_backup;$' fs/nomount/nomount.c 2>/dev/null; then
    echo "-- NoMount: Marking mod_kobj_parent_backup __maybe_unused..."
    sed -i 's/^static struct kobject \*mod_kobj_parent_backup;$/static struct kobject *mod_kobj_parent_backup __maybe_unused;/' fs/nomount/nomount.c
fi
echo "CONFIG_NOMOUNT=y" >> "$FINAL_DEFCONFIG"
cd ..