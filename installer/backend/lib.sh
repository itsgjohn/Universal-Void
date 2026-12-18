# Shared by the hooks; sourced with ".", not run. POSIX sh.
#
# The hooks install onto $TARGET (default /mnt). The system's own files come
# from the setup directory (see setup_dir): packages.txt, bin/snap and files/.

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
		'@cache /var/cache/xbps'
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

# enable_locales <libc-locales file>: uncomments the chosen locales (and the
# rescue en_US.UTF-8) in /etc/default/libc-locales, whose lines read
# "#de_DE.UTF-8 UTF-8". An unknown locale fails.
enable_locales() {
	file=$1
	set -f
	# shellcheck disable=SC2086 # a space list, split on purpose
	set -- ${VOID_LOCALE:-} ${VOID_EXTRA_LOCALES:-} en_US.UTF-8
	set +f
	check_names "$@" || die "bad locale name"
	for name; do
		re=$(printf '%s' "$name" | sed 's/[.]/\\./g')
		grep -q "^#*$re " "$file" || die "unknown locale: $name"
		sed -i "s/^#*\($re \)/\1/" "$file"
	done
}

# mango_keyboard <config>: writes the chosen XKB layouts, variants and switch
# key into Mango's config. Mango rejects a line with an empty value, so a
# setting without one is left out.
mango_keyboard() {
	for v in "${VOID_XKB_LAYOUT:-us}" "${VOID_XKB_VARIANT:-}" "${VOID_XKB_OPTIONS:-}"; do
		check_value "$v"
	done
	set_line "$1" xkb_rules_layout "xkb_rules_layout=${VOID_XKB_LAYOUT:-us}"
	mango_optional "$1" xkb_rules_variant "${VOID_XKB_VARIANT:-}"
	mango_optional "$1" xkb_rules_options "${VOID_XKB_OPTIONS:-}"
}

# mango_optional <config> <key> <value>: sets key, or removes it when value is
# empty.
mango_optional() {
	if [ -n "$3" ]; then
		set_line "$1" "$2" "$2=$3"
	else
		sed -i "/^[[:space:]]*$2[[:space:]]*=/d" "$1"
	fi
}

# mango_launcher <config>: Mango's own config starts rofi, which is not
# installed; its launcher key opens Noctalia's launcher instead.
mango_launcher() {
	sed -i 's/spawn,rofi -show drun[[:space:]]*$/spawn,noctalia msg panel-toggle launcher/' "$1"
}

# mango_terminal <config>: the terminal key opens the terminal chooser
# (void-term), which opens the default choice when one is set; alt+ctrl+Return
# always shows the choices.
mango_terminal() {
	sed -i 's/spawn,foot[[:space:]]*$/spawn,foot -e void-term/' "$1"
	grep -q 'void-term --choose' "$1" ||
		printf '%s\n' 'bind=alt+ctrl,Return,spawn,foot -e void-term --choose' >>"$1"
}

# exec_files: the system files (under files/) that are programs, mode 0755.
exec_files() {
	echo usr/bin/void-session usr/bin/void-automount usr/bin/void-term usr/bin/void-dotfiles \
		usr/bin/firmware-prune usr/libexec/elogind/elogind.wrapper usr/libexec/boxes/load-image \
		etc/sv/zram/run etc/sv/zram/finish etc/sv/agetty-generic/run etc/sv/boxes-load/run
}

# mango_autostart <config>: Mango starts Noctalia and `boxes start` (boxes
# pick up this session's Wayland and sound sockets) with every session.
mango_autostart() {
	grep -qE '^[[:space:]]*exec_once[[:space:]]*=[[:space:]]*noctalia([[:space:]]|$)' "$1" ||
		printf '\nexec_once=noctalia\n' >>"$1"
	grep -q 'exec_once=boxes start' "$1" ||
		printf '%s\n' 'exec_once=boxes start' >>"$1"
}

# add_shell <shells file> <shell>: lists shell in /etc/shells, once.
add_shell() {
	grep -qxF "$2" "$1" 2>/dev/null || echo "$2" >>"$1"
}

# sudo_wheel_rule: the sudoers line that lets the wheel group use sudo.
sudo_wheel_rule() {
	echo '%wheel ALL=(ALL:ALL) ALL'
}

# services: the runit services the system turns on, in order.
services() {
	echo udevd dbus elogind polkitd NetworkManager usbmuxd zram grub-btrfs
}

# groups_for <role> <permissions>: the groups of an account, comma separated.
# Roles: admin (adds wheel, for sudo) or standard. Permissions (comma list):
# devices, audio, virtualization, containers (subuid ranges, no group).
groups_for() (
	groups=
	add() { groups="$groups${groups:+,}$1"; }
	[ "$1" = admin ] && add wheel
	IFS=,
	for perm in $2; do
		case $perm in
		devices) add video,input,storage,optical,plugdev,network ;;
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

# The image the default choice uses, unless the ISO's images/podman-image.ref
# names another.
# TEST-TAGS: back to :latest before merging.
BOXES_DEFAULT_IMAGE=ghcr.io/itsgjohn/podman-image:test

# The image store every account's Podman reads, read-only, besides its own.
BOXES_STORE=/usr/lib/containers/storage

# check_image <name>: fails unless name is a plain image name (it is written
# into /etc/boxes/boxes.conf). Mirrors invalid in src/screens/boxes.zig.
check_image() {
	case $1 in
	'' | [-./:]* | *[!A-Za-z0-9._/:@-]*) die "bad boxes image: $1" ;;
	esac
	[ "${#1}" -le 255 ] || die "bad boxes image (too long): $1"
}

# boxes_conf <mode> <image>: prints /etc/boxes/boxes.conf for a choice:
# default sets no image, so every template keeps its own (:latest, :gui,
# :vm); own sets one image for every template; none sets "none".
boxes_conf() {
	echo "# Written by the installer. The image boxes starts from:"
	echo "#   image = NAME         every template"
	echo "#   image.TEMPLATE = NAME  one template (cli, gui, vm, ...)"
	case $1 in
	default) echo "# Default: each template uses its own image from ghcr.io/itsgjohn/podman-image." ;;
	own) echo "image = $2" ;;
	none)
		echo "# No image was chosen at install; set one here."
		echo "image = none"
		;;
	*) die "bad boxes choice: $1" ;;
	esac
}

# storage_conf_store <file> <store>: makes containers-storage.conf(5) FILE
# list STORE as its only additional image store, keeping the rest. A missing
# file is created with the overlay driver.
storage_conf_store() {
	if [ ! -s "$1" ]; then
		printf '%s\n' '[storage]' 'driver = "overlay"' '' '[storage.options]' \
			"additionalimagestores = [\"$2\"]" >"$1"
		return 0
	fi
	awk -v s="$2" '
		function line() { return "additionalimagestores = [\"" s "\"]" }
		# A multi-line list: drop its remaining lines.
		skip { if ($0 ~ /\]/) skip = 0; next }
		/^[[:space:]]*additionalimagestores[[:space:]]*=/ {
			if (!done) print line()
			done = 1
			if ($0 !~ /\]/) skip = 1
			next
		}
		{ print }
		/^[[:space:]]*\[storage\.options\][[:space:]]*$/ && !done { print line(); done = 1 }
		END { if (!done) { print ""; print "[storage.options]"; print line() } }
	' "$1" >"$1.new" && cat "$1.new" >"$1" && rm -f "$1.new"
}
