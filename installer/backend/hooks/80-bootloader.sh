#!/bin/sh
# Installs GRUB into EFI/void on the ESP (a whole-disk install also gets the
# fallback EFI/BOOT/BOOTX64.EFI), with os-prober on so other systems (Windows)
# are listed, and writes its menu. grub-btrfs adds the snapshots to it.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step bootloader

T=$TARGET
grub=$T/etc/default/grub
set_line "$grub" GRUB_DISTRIBUTOR 'GRUB_DISTRIBUTOR="Void"'
set_line "$grub" GRUB_DISABLE_OS_PROBER 'GRUB_DISABLE_OS_PROBER=false'
if [ "${VOID_SERIAL_CONSOLE:-0}" = 1 ]; then
	set_line "$grub" GRUB_CMDLINE_LINUX_DEFAULT 'GRUB_CMDLINE_LINUX_DEFAULT="loglevel=4 console=tty0 console=ttyS0,115200n8"'
	set_line "$grub" GRUB_TERMINAL 'GRUB_TERMINAL="console serial"'
	set_line "$grub" GRUB_SERIAL_COMMAND 'GRUB_SERIAL_COMMAND="serial --unit=0 --speed=115200"'
fi

install_grub() {
	in_target grub-install --target=x86_64-efi --efi-directory=/boot/efi \
		--bootloader-id=void "$@"
}
# The firmware boot entry needs writable EFI variables; without them the menu
# is still on the ESP, and the firmware's boot menu can pick it.
if ! install_grub; then
	warn "no firmware boot entry could be written; installing without one"
	install_grub --no-nvram
fi
if [ "$VOID_STRATEGY" = whole ]; then
	# The disk is ours alone: the fallback path boots it on any firmware.
	install_grub --removable
fi

# grub-btrfs says "No snapshots found" here: the first one is taken in finish.
in_target grub-mkconfig -o /boot/grub/grub.cfg
grep -q 'rootflags=subvol=/\?@' "$T/boot/grub/grub.cfg" ||
	die "the GRUB menu does not boot the @ subvolume"
say "GRUB menu written; boots subvolume @"
