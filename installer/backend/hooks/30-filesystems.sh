#!/bin/sh
# Formats the ESP (FAT32; on a custom install only with VOID_EFI_FORMAT=1) and
# the root (Btrfs), then creates the subvolumes (see subvolumes in lib.sh).
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step filesystems

esp=$(esp_dev)
root=$(root_dev)

if [ "$VOID_STRATEGY" = whole ] || [ "${VOID_EFI_FORMAT:-0}" = 1 ]; then
	run mkfs.vfat -F 32 -n EFI "$esp"
else
	say "keeping the ESP $esp as it is (other systems' boot files stay)"
fi
run mkfs.btrfs -f -L void "$root"

top=$(mktemp -d)
run mount -o subvolid=5 "$root" "$top"
subvolumes | while read -r sv _; do
	run btrfs subvolume create "$top/$sv"
done
run umount "$top"
rmdir "$top"
