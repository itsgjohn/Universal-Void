#!/bin/sh
# Checks everything before any disk is touched: the strategy and its
# confirmation, the disk and partitions, UEFI, the package repository, the
# package list and the tools. Unmounts what an earlier attempt left mounted.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step preflight

disk=${VOID_DISK:-}
strategy=${VOID_STRATEGY:-}
case $strategy in
whole | custom) ;;
*) die "VOID_STRATEGY must be whole or custom, not '$strategy'" ;;
esac
[ -b "$disk" ] || die "not a block device: '$disk'"
[ "$(lsblk -dno TYPE "$disk")" = disk ] || die "$disk is not a whole disk"

# parts_of <disk>: its partitions, one per line.
parts_of() {
	lsblk -nrpo NAME,TYPE "$1" | awk '$2 == "part" { print $1 }'
}

if [ "$strategy" = whole ]; then
	if [ -n "$(parts_of "$disk")" ] && [ "${VOID_WIPE_CONFIRMED:-}" != 1 ]; then
		die "$disk has partitions and the wipe was not confirmed (VOID_WIPE_CONFIRMED=1)"
	fi
	case ${VOID_ESP_MIB:-512} in
	'' | *[!0-9]*) die "bad VOID_ESP_MIB: ${VOID_ESP_MIB:-}" ;;
	esac
	[ "${VOID_ESP_MIB:-512}" -ge 256 ] || die "the ESP needs at least 256 MiB"
else
	efi=${VOID_EFI_PART:-}
	root=${VOID_ROOT_PART:-}
	[ "${VOID_WIPE_CONFIRMED:-}" = 1 ] || die "a custom install reformats $root; the wipe was not confirmed"
	[ -b "$efi" ] || die "EFI partition is not a block device: '$efi'"
	[ -b "$root" ] || die "root partition is not a block device: '$root'"
	[ "$efi" != "$root" ] || die "the EFI and root partitions are the same"
	for p in "$efi" "$root"; do
		parts_of "$disk" | grep -qxF "$p" || die "$p is not a partition of $disk"
	done
	if [ "${VOID_EFI_FORMAT:-0}" != 1 ] && [ "$(blkid -o value -s TYPE "$efi" || true)" != vfat ]; then
		die "$efi has no FAT filesystem; turn on Format EFI"
	fi
fi
case ${VOID_SWAP_GIB:-0} in
'' | *[!0-9]*) die "bad VOID_SWAP_GIB: ${VOID_SWAP_GIB:-}" ;;
esac

[ -d /sys/firmware/efi ] || die "not booted in UEFI mode; the install is UEFI-only"

repo=${VOID_OFFLINE_REPO:-}
[ -n "$repo" ] || die "no package repository on the live medium (VOID_OFFLINE_REPO)"
for r in $repo; do
	case $r in
	/*) [ -e "$r/x86_64/APKINDEX.tar.gz" ] || die "not a package repository: $r" ;;
	esac
done
count=$(package_list | wc -l) || die "the package list is not usable"
say "$count packages to install from $repo"

for tool in lsblk blkid findmnt wipefs sfdisk mkfs.vfat mkfs.btrfs btrfs \
	apk chroot mount umount awk sed git; do
	command -v "$tool" >/dev/null || die "missing tool on the live system: $tool"
done
[ -d "$(setup_dir)/files" ] || die "missing system files: $(setup_dir)/files"
[ -r "$(setup_dir)/bin/snap" ] || die "missing snap: $(setup_dir)/bin/snap"

# Nothing of this install may be in use.
unmount_target
mkdir -p "$TARGET"
for p in $(parts_of "$disk"); do
	if [ "$strategy" = custom ] && [ "$p" != "${VOID_EFI_PART:-}" ] && [ "$p" != "${VOID_ROOT_PART:-}" ]; then
		continue
	fi
	if [ -n "$(lsblk -nro MOUNTPOINTS "$p" 2>/dev/null || lsblk -nro MOUNTPOINT "$p")" ]; then
		die "$p is mounted; unmount it first"
	fi
done
say "ready: $strategy install onto $disk"
