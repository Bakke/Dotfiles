#!/bin/bash

# This script should be run as sudo!
set -euo pipefail

# Snapshots skip nested subvolumes, so Docker's data stays out of them
for dir in /var/lib/docker /var/lib/containerd; do
    if [ ! -e "$dir" ]; then
        btrfs subvolume create "$dir"
    elif ! btrfs subvolume show "$dir" > /dev/null 2>&1; then
        echo "$dir is not a subvolume, so snapshots include it" >&2
    fi
done

[ -e /etc/snapper/configs/root ] || snapper -c root create-config /
# snap-pac makes two snapshots per transaction, so this keeps about 10
snapper -c root set-config NUMBER_LIMIT=20 NUMBER_LIMIT_IMPORTANT=5 TIMELINE_CREATE=no

# archinstall also sets up hourly snapshots of /home
if [ -e /etc/snapper/configs/home ]; then
    snapper -c home set-config TIMELINE_CREATE=no
fi

systemctl enable --now snapper-cleanup.timer
