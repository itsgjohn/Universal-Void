#!/bin/sh
# Whole disk: a new GPT with an ESP (VOID_ESP_MIB, default 512) and a Linux
# root partition with the rest. Custom: the partition table stays as it is.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step partition

if [ "$VOID_STRATEGY" = custom ]; then
	say "custom: the partition table is left as it is"
	exit 0
fi

disk=$VOID_DISK
# Old signatures first, so no stale filesystem or RAID header is found later.
for p in $(lsblk -nrpo NAME,TYPE "$disk" | awk '$2 == "part" { print $1 }'); do
	run wipefs -a "$p"
done
run wipefs -a "$disk"

# The type GUIDs: EFI System, and Linux root (x86-64).
say "\$ sfdisk $disk (GPT: ${VOID_ESP_MIB:-512} MiB ESP, root with the rest)"
printf '%s\n' 'label: gpt' \
	"size=${VOID_ESP_MIB:-512}MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name=\"EFI\"" \
	'type=4F68BCE3-E8CD-4DB1-96E7-FBCAF984B709, name="void"' |
	sfdisk --wipe always --wipe-partitions always "$disk"

if command -v udevadm >/dev/null; then
	udevadm settle || true
fi
wait_dev "$(esp_dev)"
wait_dev "$(root_dev)"
say "ESP $(esp_dev), root $(root_dev)"
