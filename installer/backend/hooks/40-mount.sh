#!/bin/sh
# Mounts the new system at $TARGET: @ as /, each other subvolume at its mount
# point, the ESP at /boot/efi; creates the swapfile when one was asked for.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step mount

root=$(root_dev)
subvolumes | while read -r sv mp; do
	mkdir -p "$TARGET$mp"
	run mount -o "subvol=/$sv,$BTRFS_OPTS" "$root" "$TARGET$mp"
done
mkdir -p "$TARGET/boot/efi"
run mount -o umask=0077 "$(esp_dev)" "$TARGET/boot/efi"

gib=$(swap_gib)
if [ "$gib" -gt 0 ]; then
	# A swapfile on Btrfs must not be copy-on-write; mkswapfile sees to it.
	run btrfs filesystem mkswapfile --size "${gib}g" "$TARGET/swap/swapfile"
fi
findmnt -R "$TARGET" | sed "s/^/[mount] /"
