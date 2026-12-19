# shellcheck shell=sh disable=SC2034,SC2154
# mkimg.universal.sh: the installer ISO's profile for Alpine's mkimage.sh
# (aports/scripts). alpine-build.sh puts it in ~/.mkimage and sets:
#   UNIVERSAL_APKS      the packages the ISO's repository (apks/) carries: the
#                       installed system's and the live system's
#   UNIVERSAL_PAYLOAD   a folder copied to universal/ on the ISO: the
#                       installer, its backend and the system's files
#   UNIVERSAL_LIVE      the live system's files (installer/iso/live)
#   UNIVERSAL_WORLD     the live system's packages (its /etc/apk/world)
#   UNIVERSAL_LOCALES   a file listing the locales, written to the live
#                       system's /usr/share/i18n/SUPPORTED

profile_universal() {
	profile_standard
	profile_abbrev="universal"
	title="Universal installer"
	desc="The installer for the Universal system, with every package it needs."
	arch="x86_64"
	image_name="universal-installer"
	output_filename="universal-installer.iso"
	kernel_addons=
	boot_addons="amd-ucode intel-ucode"
	initrd_ucode="/boot/amd-ucode.img /boot/intel-ucode.img"
	kernel_cmdline="console=tty0 console=ttyS0,115200"
	syslinux_serial="0 115200"
	apks="$apks $UNIVERSAL_APKS"
	apkovl="genapkovl-universal.sh"
	hostname="universal"
	# The boxes images can hold files over 4 GiB.
	iso_opts="-iso-level 3"
}

# The payload changes with every build, so its section is always rebuilt.
section_universal() {
	[ "$PROFILE" = universal ] || return 0
	build_section universal "$(date +%s)"
}

build_universal() {
	mkdir -p "$DESTDIR/universal"
	# Not cp -a: mkimage runs as a user, who cannot keep the owners.
	cp -R "$UNIVERSAL_PAYLOAD/." "$DESTDIR/universal/"
}
