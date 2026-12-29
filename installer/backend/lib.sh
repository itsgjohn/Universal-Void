# Shared by the hooks; sourced with ".", not run. POSIX sh.
#
# The hooks install Alpine Linux onto $TARGET (default /mnt). The system's own
# files come from the setup directory (see setup_dir): packages.txt, bin/snap,
# files/, boxes/, and on the ISO images/ (the boxes image) and dotfiles.bundle.

TARGET=${VOID_TARGET:-/mnt}
STAGE=backend

# Btrfs mount options of every subvolume.
BTRFS_OPTS=noatime,compress=zstd:1

# log_env prints the VOID_* variables a stage received, with secrets masked: this
# output is shown on screen and saved to the install log.
log_env() {
	env | grep '^VOID_[A-Z0-9_]*=' | sort |
		sed -e 's/^\(VOID_[A-Z0-9_]*\(HASH\|PASSPHRASE\)\)=..*/\1=<redacted>/' \
			-e "s/^/[$1] /"
}

# step <id> starts a stage: the TUI's progress line, then the environment.
step() {
	STAGE=$1
	echo "@@STEP $1"
	log_env "$1"
}

say() { echo "[$STAGE] $*"; }
warn() { echo "[$STAGE] warning: $*"; }
die() {
	echo "[$STAGE] error: $*" >&2
	exit 1
}

# run <command>... logs a command, then runs it.
run() {
	say "\$ $*"
	"$@"
}

# in_target <command>... runs a command inside the new system.
in_target() {
	run chroot "$TARGET" "$@"
}

# backend_dir: the directory holding lib.sh.
backend_dir() {
	CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd
}

# setup_dir: VOID_SETUP_DIR, else backend/setup (the live ISO's copy), else the
# project's system/ folder next to installer/ (a source checkout).
setup_dir() {
	if [ -n "${VOID_SETUP_DIR:-}" ]; then
		echo "$VOID_SETUP_DIR"
	elif [ -d "$(backend_dir)/setup" ]; then
		echo "$(backend_dir)/setup"
	else
		echo "$(backend_dir)/../../system"
	fi
}

# check_names <name>...: fails on a name with characters outside
# A-Za-z0-9_.@+- (package, locale and keymap names never need more).
check_names() (
	LC_ALL=C
	for name; do
		case $name in
		'' | *[!A-Za-z0-9_.@+-]*)
			echo "bad name: $name" >&2
			exit 1
			;;
		esac
	done
)

# package_list prints the packages to install, one per line, duplicates
# dropped: the list file (VOID_PACKAGES_FILE, default <setup>/packages.txt;
# "#" starts a comment).
package_list() (
	set -f
	file=${VOID_PACKAGES_FILE:-$(setup_dir)/packages.txt}
	[ -r "$file" ] || {
		echo "no package list: $file" >&2
		exit 1
	}
	# shellcheck disable=SC2046,SC2086 # word lists, split on purpose
	set -- $(sed 's/#.*//' "$file")
	[ $# -gt 0 ] || {
		echo "the package list is empty: $file" >&2
		exit 1
	}
	check_names "$@" || exit 1
	printf '%s\n' "$@" | awk '!seen[$0]++'
)

# part_dev <disk> <n>: the device of partition n ("p" after a trailing digit:
# /dev/nvme0n1p2, /dev/loop0p1; /dev/sda2).
part_dev() {
	case $1 in
	*[0-9]) echo "${1}p$2" ;;
	*) echo "$1$2" ;;
	esac
}

# esp_dev and root_dev: the partitions of this install.
esp_dev() {
	if [ "${VOID_STRATEGY:-}" = custom ]; then
		echo "${VOID_EFI_PART:-}"
	else
		part_dev "${VOID_DISK:-}" 1
	fi
}

root_dev() {
	if [ "${VOID_STRATEGY:-}" = custom ]; then
		echo "${VOID_ROOT_PART:-}"
	else
		part_dev "${VOID_DISK:-}" 2
	fi
}

# swap_gib: the swapfile size, 0 for none.
swap_gib() {
	case ${VOID_SWAP_GIB:-0} in
	'' | *[!0-9]*) echo 0 ;;
	*) echo "$((${VOID_SWAP_GIB:-0} + 0))" ;;
	esac
}

# subvolumes prints "<subvolume> <mount point>" lines. Only @ is snapshotted:
# the others keep their content across a rollback.
subvolumes() {
	printf '%s\n' '@ /' '@home /home' '@snapshots /.snapshots' '@log /var/log' \
		'@cache /var/cache'
	[ "$(swap_gib)" -eq 0 ] || echo '@swap /swap'
}

# fstab_lines <root-uuid> <esp-uuid> prints /etc/fstab.
fstab_lines() {
	echo "# Written by the installer. <device> <mount point> <type> <options> <dump> <pass>"
	subvolumes | while read -r sv mp; do
		printf 'UUID=%s %s btrfs subvol=/%s,%s 0 0\n' "$1" "$mp" "$sv" "$BTRFS_OPTS"
	done
	printf 'UUID=%s /boot/efi vfat defaults,umask=0077 0 2\n' "$2"
	[ "$(swap_gib)" -eq 0 ] || echo "/swap/swapfile none swap defaults 0 0"
	echo "tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0"
}

# set_line <file> <key> <line>: the first line setting key (commented out or
# not, as "key=..." or "key = ...") becomes line, and the others go; with none,
# line is appended. key must be letters, digits and "_".
set_line() {
	case $2 in
	'' | *[!A-Za-z0-9_]*) die "set_line: bad key: $2" ;;
	esac
	[ -f "$1" ] || : >"$1"
	awk -v k="$2" -v l="$3" '
		$0 ~ "^[#[:space:]]*" k "[[:space:]]*=" { if (!done) print l; done = 1; next }
		{ print }
		END { if (!done) print l }
	' "$1" >"$1.new" && cat "$1.new" >"$1" && rm -f "$1.new"
}

# check_value <value>: fails unless value is a plain XKB or keymap value.
check_value() {
	case $1 in
	*[!A-Za-z0-9_.,:+@-]*) die "bad value: $1" ;;
	esac
}

# exec_files: the system files (under files/) that are programs, mode 0755.
exec_files() {
	echo etc/init.d/zram etc/init.d/media etc/init.d/automount etc/init.d/boxes-load \
		usr/libexec/universal/automount usr/libexec/boxes/load-image \
		etc/apk/commit_hooks.d/snap.pre-commit etc/grub.d/41_snapshots etc/local.d/snap.start \
		etc/local.d/boxes-users.start
}

# lang_profile: /etc/profile.d/00-lang.sh, the system language (musl has no
# locale files to generate: musl-locales translates messages, and LANG picks
# the language).
lang_profile() {
	lang=${VOID_LOCALE:-en_US.UTF-8}
	check_names "$lang" || die "bad locale name: $lang"
	echo "# Written by the installer: the system language."
	echo "export LANG=$lang"
	echo "export LC_COLLATE=C"
}

# xkb_profile: /etc/profile.d/30-keyboard.sh, the desktop keyboard layouts. A
# Wayland compositor (in the desktop box, which gets these variables) reads
# XKB_DEFAULT_*; a setting without a value is left out.
xkb_profile() {
	for v in "${VOID_XKB_LAYOUT:-us}" "${VOID_XKB_VARIANT:-}" "${VOID_XKB_OPTIONS:-}"; do
		check_value "$v"
	done
	echo "# Written by the installer: the desktop keyboard layouts and switch key."
	echo "export XKB_DEFAULT_LAYOUT=${VOID_XKB_LAYOUT:-us}"
	[ -z "${VOID_XKB_VARIANT:-}" ] || echo "export XKB_DEFAULT_VARIANT=$VOID_XKB_VARIANT"
	[ -z "${VOID_XKB_OPTIONS:-}" ] || echo "export XKB_DEFAULT_OPTIONS=$VOID_XKB_OPTIONS"
}

# apk_repositories <version>: the new system's /etc/apk/repositories: Alpine's
# main and community repositories of that release, and testing (tagged, so
# only packages named NAME@testing come from it).
apk_repositories() {
	mirror=https://dl-cdn.alpinelinux.org/alpine
	echo "$mirror/v$1/main"
	echo "$mirror/v$1/community"
	echo "@testing $mirror/edge/testing"
}

# runlevels: the OpenRC services the system turns on, "<service> <runlevel>",
# in order. udev replaces mdev; NetworkManager replaces Alpine's networking;
# local runs /etc/local.d (snap's first boot after a rollback).
runlevels() {
	printf '%s\n' 'devfs sysinit' 'dmesg sysinit' 'udev sysinit' 'udev-trigger sysinit' \
		'udev-settle sysinit' \
		'hwclock boot' 'modules boot' 'sysctl boot' 'hostname boot' 'bootmisc boot' \
		'syslog boot' 'seedrng boot' 'loadkeys boot' 'cgroups boot' 'zram boot' 'media boot' \
		'dbus default' 'seatd default' 'networkmanager default' 'chronyd default' \
		'udev-postmount default' 'automount default' 'local default' \
		'mount-ro shutdown' 'killprocs shutdown' 'savecache shutdown'
}

# initramfs_features: the mkinitfs features: what the initramfs needs to find
# and mount a Btrfs root on SATA, NVMe, USB or a virtual disk.
initramfs_features() {
	echo "ata base btrfs ide keymap kms nvme scsi usb virtio"
}

# grub_cmdline: the kernel command line of every GRUB entry, besides root and
# rootflags (GRUB adds those). Alpine's initramfs loads these modules first.
grub_cmdline() {
	line="modules=sd-mod,usb-storage,btrfs,nvme rootfstype=btrfs quiet"
	[ "${VOID_SERIAL_CONSOLE:-0}" != 1 ] || line="$line console=tty0 console=ttyS0,115200n8"
	echo "$line"
}

# add_modules <modules file> <module>...: lists each module in /etc/modules
# (loaded at boot by the modules service), once.
add_modules() {
	file=$1
	shift
	for m; do
		grep -qxF "$m" "$file" 2>/dev/null || echo "$m" >>"$file"
	done
}

# next_subid <file>: the first number after every range in /etc/subuid or
# /etc/subgid, at least 100000.
next_subid() {
	awk -F: 'BEGIN { n = 100000 } NF >= 3 && $2 + $3 > n { n = $2 + $3 } END { print n }' "$1" 2>/dev/null ||
		echo 100000
}

# add_subids <root> <account>: gives an account a range of 65536 subordinate
# user and group IDs, for rootless containers, unless it has one.
add_subids() {
	for f in "$1/etc/subuid" "$1/etc/subgid"; do
		touch "$f"
		grep -q "^$2:" "$f" || echo "$2:$(next_subid "$f"):65536" >>"$f"
	done
}

# add_shell <shells file> <shell>: lists shell in /etc/shells, once.
add_shell() {
	grep -qxF "$2" "$1" 2>/dev/null || echo "$2" >>"$1"
}

# groups_for <role> <permissions>: the groups of an account, comma separated.
# Roles: admin (adds wheel, for doas) or standard. Permissions (comma list):
# devices (graphics, input, the seat, drives and phones under /media; the
# desktop box needs it), audio, virtualization, containers (subuid ranges, no
# group). Everyone is in boxes, for the shared boxes; accounts made later get
# it from useradd's defaults or, at the next boot, from
# /etc/local.d/boxes-users.start.
groups_for() (
	groups=
	add() { groups="$groups${groups:+,}$1"; }
	[ "$1" = admin ] && add wheel
	add boxes
	IFS=,
	for perm in $2; do
		case $perm in
		devices) add video,input,seat,storage,cdrom,netdev ;;
		audio) add audio ;;
		virtualization) add kvm ;;
		admin | containers | '') ;;
		*)
			echo "unknown permission: $perm" >&2
			exit 1
			;;
		esac
	done
	echo "$groups"
)

# check_url <url>: fails unless url looks like a git repository address made of
# plain characters (it is written into a script run in the new system).
check_url() {
	case $1 in
	*[!A-Za-z0-9:/._@~+%=-]*) die "bad dotfiles URL: $1" ;;
	https://?* | http://?* | ssh://?* | git://?* | git@?*) ;;
	*) die "bad dotfiles URL: $1" ;;
	esac
}

# wait_dev <device>: waits up to 10 s for a block device node to appear.
wait_dev() {
	n=0
	while [ ! -b "$1" ]; do
		n=$((n + 1))
		[ "$n" -le 20 ] || die "$1 did not appear"
		sleep 0.5
	done
}

# unmount_target: unmounts everything under $TARGET (an earlier attempt's or
# this one's), deepest first.
unmount_target() {
	if [ -f "$TARGET/swap/swapfile" ]; then
		swapoff "$TARGET/swap/swapfile" 2>/dev/null || true
	fi
	if findmnt -rno TARGET | grep -Eq "^$TARGET(/|$)"; then
		run umount -R "$TARGET"
	fi
}

# ── boxes (hooks/65-boxes.sh) ──

# The base image: cli and templates without an image of their own use it.
# TEST-TAGS: back to the release tag before merging.
BOXES_DEFAULT_IMAGE=ghcr.io/itsgjohn/podman-image:test

# The image store every account's Podman reads, read-only, besides its own.
BOXES_STORE=/usr/lib/containers/storage
FUSE_OVERLAYFS=/usr/bin/fuse-overlayfs
# The shared store keeps owners and modes in an xattr (see storage_conf_store).
FORCE_MASK=shared

# check_image <name>: fails unless name is a plain image name (it is written
# into /etc/boxes/boxes.conf). Mirrors invalid in src/screens/boxes.zig.
check_image() {
	case $1 in
	'' | [-./:]* | *[!A-Za-z0-9._/:@-]*) die "bad boxes image: $1" ;;
	esac
	[ "${#1}" -le 255 ] || die "bad boxes image (too long): $1"
}

# boxes_conf <mode> <image>: prints /etc/boxes/boxes.conf for a choice. The
# 'image' line is the base image (cli, and templates without one of their
# own); gui, vm and desktop keep theirs. default: the Podman-Image base;
# own: the image typed at install; none: "none", so cli needs one set later.
boxes_conf() {
	echo "# /etc/boxes/boxes.conf, written by the installer."
	echo "#   image = NAME             templates without an image of their own (cli)"
	echo "#   image.TEMPLATE = NAME    one template, over its own image"
	case $1 in
	default) echo "image = $BOXES_DEFAULT_IMAGE" ;;
	own) echo "image = $2" ;;
	none)
		echo "# No image was chosen at install; set one here."
		echo "image = none"
		;;
	*) die "bad boxes choice: $1" ;;
	esac
}

# storage_conf_store <file> <store>: makes containers-storage.conf(5) FILE
# list STORE as its only additional image store, mount images with
# fuse-overlayfs and keep files' owners and modes in an xattr (force_mask),
# keeping the rest. A missing file is created with the overlay driver.
#
# Why: root owns the files in the shared store, and root is not mapped in a
# rootless user's namespace, so in a box every image file would belong to
# nobody: sudo can't run, and the kernel's overlayfs refuses to copy such a
# folder up ("creating /etc/mtab symlink: permission denied"). With
# force_mask = "shared", load-image stores each file as root:root 0755 (no
# setuid on disk) with its real owner and mode in user.containers.override_stat,
# and fuse-overlayfs shows a box that owner and mode, mapped into the box.
storage_conf_store() {
	if [ ! -s "$1" ]; then
		printf '%s\n' '[storage]' 'driver = "overlay"' '' '[storage.options]' \
			"additionalimagestores = [\"$2\"]" '' '[storage.options.overlay]' \
			"mount_program = \"$FUSE_OVERLAYFS\"" "force_mask = \"$FORCE_MASK\"" >"$1"
		return 0
	fi
	awk -v s="$2" -v m="$FUSE_OVERLAYFS" -v f="$FORCE_MASK" '
		function line() { return "additionalimagestores = [\"" s "\"]" }
		function mline() { return "mount_program = \"" m "\"\nforce_mask = \"" f "\"" }
		# A multi-line list: drop its remaining lines.
		skip { if ($0 ~ /\]/) skip = 0; next }
		/^[[:space:]]*additionalimagestores[[:space:]]*=/ {
			if (!done) print line()
			done = 1
			if ($0 !~ /\]/) skip = 1
			next
		}
		/^[[:space:]]*(mount_program|force_mask)[[:space:]]*=/ {
			if (!mdone) print mline()
			mdone = 1
			next
		}
		{ print }
		/^[[:space:]]*\[storage\.options\][[:space:]]*$/ && !done { print line(); done = 1 }
		/^[[:space:]]*\[storage\.options\.overlay\][[:space:]]*$/ && !mdone { print mline(); mdone = 1 }
		END {
			if (!done) { print ""; print "[storage.options]"; print line() }
			if (!mdone) { print ""; print "[storage.options.overlay]"; print mline() }
		}
	' "$1" >"$1.new" && cat "$1.new" >"$1" && rm -f "$1.new"
}
