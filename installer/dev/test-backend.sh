#!/bin/sh
# Tests the functions in backend/lib.sh, that preflight refuses bad input
# before touching anything, automount's rules on fake udev events, load-image's
# argument checks, and that dev/fake-backend names the same stages as the real
# hooks. Scratch files only; no disk is ever touched.
#   sh dev/test-backend.sh          uses sh
#   SH=dash sh dev/test-backend.sh  uses another shell
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SH=${SH:-sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Start from a clean environment, whatever the caller exported.
for name in $(env | sed -n 's/^\(VOID_[A-Z0-9_]*\)=.*/\1/p'); do
	unset "$name"
done

passed=0
failed=0
ok() { passed=$((passed + 1)); }
bad() {
	failed=$((failed + 1))
	echo "FAIL: $1"
}

# run <function> [VAR=value]... [-- <argument>...] calls a lib.sh function in
# $tmp/work, so a stray glob or file would show. Sets $out, $err and $status.
mkdir "$tmp/work"
: >"$tmp/work/stray-file"
lib=$root/backend/lib.sh
# shellcheck disable=SC2016 # expanded by the inner shell, not this one
call='set -eu; . "$1"; f=$2; shift 2; "$f" "$@"'
run() {
	fn=$1
	shift
	status=0
	out=$(
		cd "$tmp/work" || exit 1
		# Rebuild the arguments as: VAR=value... sh -c ... <function> <argument>...
		seen=0
		for a; do
			shift
			if [ "$seen" = 0 ] && [ "$a" = -- ]; then
				seen=1
				set -- "$@" "$SH" -c "$call" test "$lib" "$fn"
			else
				set -- "$@" "$a"
			fi
		done
		[ "$seen" = 1 ] || set -- "$@" "$SH" -c "$call" test "$lib" "$fn"
		exec env "$@" 2>"$tmp/err"
	) || status=$?
	err=$(cat "$tmp/err")
}

# is <name> <line>... expects success and exactly these lines.
is() {
	name=$1
	shift
	want=
	[ $# -eq 0 ] || want=$(printf '%s\n' "$@")
	if [ "$status" -eq 0 ] && [ "$out" = "$want" ]; then
		ok
	else
		bad "$name (status $status): $out $err"
	fi
}

# refused <name> <message> expects a failure naming the problem.
refused() {
	case $err in
	*"$2"*)
		if [ "$status" -ne 0 ]; then
			ok
			return
		fi
		;;
	esac
	bad "$1 (status $status): $out $err"
}

# same <name> <file> <line>... expects the file to hold exactly these lines.
same() {
	name=$1
	file=$2
	shift 2
	if [ "$status" -eq 0 ] && [ "$(cat "$file")" = "$(printf '%s\n' "$@")" ]; then
		ok
	else
		bad "$name (status $status): $(cat "$file") $err"
	fi
}

# ── names and the package list ──

run check_names -- base-system font-inter ca_ES@valencia gtk+3
is "names: plain names pass"
run check_names -- base-system 'font-*'
refused "names: a glob is refused" 'bad name: font-*'
run check_names -- ../x
refused "names: a path is refused" 'bad name: ../x'

printf '%s\n' '# the system' 'base-system   # comment' 'mango' '' 'noctalia mango' >"$tmp/packages.txt"
run package_list "VOID_PACKAGES_FILE=$tmp/packages.txt"
is "packages: list, comments and repeats dropped" base-system mango noctalia
printf '%s\n' '# nothing' >"$tmp/empty.txt"
run package_list "VOID_PACKAGES_FILE=$tmp/empty.txt"
refused "packages: an empty list is refused" 'the package list is empty'
run package_list "VOID_PACKAGES_FILE=$tmp/missing.txt"
refused "packages: a missing list is refused" 'no package list'
run package_list VOID_SETUP_DIR="$root/../system"
if [ -r "$root/../system/packages.txt" ]; then
	if [ "$status" -eq 0 ] && [ -n "$out" ]; then ok; else bad "packages: system/packages.txt is not usable: $err"; fi
fi

# ── partitions ──

run part_dev -- /dev/sda 2
is "part_dev: sda" /dev/sda2
run part_dev -- /dev/nvme0n1 2
is "part_dev: a trailing digit adds p" /dev/nvme0n1p2
run part_dev -- /dev/loop0 1
is "part_dev: loop" /dev/loop0p1
run esp_dev VOID_STRATEGY=whole VOID_DISK=/dev/vda
is "esp_dev: whole disk" /dev/vda1
run root_dev VOID_STRATEGY=whole VOID_DISK=/dev/nvme0n1
is "root_dev: whole disk" /dev/nvme0n1p2
run esp_dev VOID_STRATEGY=custom VOID_DISK=/dev/sda VOID_EFI_PART=/dev/sda1 VOID_ROOT_PART=/dev/sda5
is "esp_dev: custom" /dev/sda1
run root_dev VOID_STRATEGY=custom VOID_DISK=/dev/sda VOID_EFI_PART=/dev/sda1 VOID_ROOT_PART=/dev/sda5
is "root_dev: custom" /dev/sda5

# ── swap, subvolumes, fstab ──

run swap_gib
is "swap: none by default" 0
run swap_gib VOID_SWAP_GIB=16
is "swap: a number" 16
run swap_gib 'VOID_SWAP_GIB=8; reboot'
is "swap: junk counts as none" 0
run subvolumes
is "subvolumes: without swap" '@ /' '@home /home' '@snapshots /.snapshots' '@log /var/log' '@cache /var/cache'
run subvolumes VOID_SWAP_GIB=4
is "subvolumes: a swapfile adds @swap" '@ /' '@home /home' '@snapshots /.snapshots' '@log /var/log' \
	'@cache /var/cache' '@swap /swap'
opts=noatime,compress=zstd:1
run fstab_lines VOID_SWAP_GIB=4 -- ROOT ESP
is "fstab: subvolumes, ESP, swapfile, tmpfs" \
	'# Written by the installer. <device> <mount point> <type> <options> <dump> <pass>' \
	"UUID=ROOT / btrfs subvol=/@,$opts 0 0" \
	"UUID=ROOT /home btrfs subvol=/@home,$opts 0 0" \
	"UUID=ROOT /.snapshots btrfs subvol=/@snapshots,$opts 0 0" \
	"UUID=ROOT /var/log btrfs subvol=/@log,$opts 0 0" \
	"UUID=ROOT /var/cache btrfs subvol=/@cache,$opts 0 0" \
	"UUID=ROOT /swap btrfs subvol=/@swap,$opts 0 0" \
	'UUID=ESP /boot/efi vfat defaults,umask=0077 0 2' \
	'/swap/swapfile none swap defaults 0 0' \
	'tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0'

# ── config files ──

conf=$tmp/rc.conf
printf '%s\n' '# KEYMAP="us"' 'HARDWARECLOCK="UTC"' 'KEYMAP = old' >"$conf"
run set_line -- "$conf" KEYMAP 'KEYMAP="de"'
same "set_line: the first match is replaced, repeats go" "$conf" 'KEYMAP="de"' 'HARDWARECLOCK="UTC"'
run set_line -- "$conf" TIMEZONE 'TIMEZONE="Europe/Berlin"'
same "set_line: a missing key is appended" "$conf" 'KEYMAP="de"' 'HARDWARECLOCK="UTC"' 'TIMEZONE="Europe/Berlin"'
run set_line -- "$conf" 'KEY.*' 'x=1'
refused "set_line: a pattern key is refused" 'bad key'

run check_value -- de,us
is "check_value: a layout list passes"
run check_value -- 'us;rm'
refused "check_value: shell characters are refused" 'bad value'

run lang_profile VOID_LOCALE=de_DE.UTF-8
is "lang: the chosen language" '# Written by the installer: the system language.' \
	'export LANG=de_DE.UTF-8' 'export LC_COLLATE=C'
run lang_profile 'VOID_LOCALE=de;rm'
refused "lang: a bad locale is refused" 'bad locale name'
run xkb_profile VOID_XKB_LAYOUT=de,us 'VOID_XKB_VARIANT=,' VOID_XKB_OPTIONS=grp:win_space_toggle
is "xkb: layouts, variants and options" \
	'# Written by the installer: the desktop keyboard layouts and switch key.' \
	'export XKB_DEFAULT_LAYOUT=de,us' 'export XKB_DEFAULT_VARIANT=,' 'export XKB_DEFAULT_OPTIONS=grp:win_space_toggle'
run xkb_profile
is "xkb: us and nothing else by default" \
	'# Written by the installer: the desktop keyboard layouts and switch key.' 'export XKB_DEFAULT_LAYOUT=us'
# shellcheck disable=SC2016 # a literal $(x), refused unexpanded
run xkb_profile 'VOID_XKB_LAYOUT=us$(x)'
refused "xkb: shell characters are refused" 'bad value'

run apk_repositories -- 3.25
is "apk: main, community and tagged testing" \
	https://dl-cdn.alpinelinux.org/alpine/v3.25/main https://dl-cdn.alpinelinux.org/alpine/v3.25/community \
	'@testing https://dl-cdn.alpinelinux.org/alpine/edge/testing'

# Every service in runlevels is one the package list brings or one in
# system/files/etc/init.d, and each is listed once.
run runlevels
dups=$(printf '%s\n' "$out" | awk '{ print $1 }' | sort | uniq -d)
if [ "$status" -eq 0 ] && [ -z "$dups" ]; then ok; else bad "runlevels: repeated services: $dups $err"; fi
for sv in zram media automount; do
	if [ -x "$root/../system/files/etc/init.d/$sv" ] || [ -f "$root/../system/files/etc/init.d/$sv" ]; then ok; else
		bad "runlevels: $sv has no init script under system/files/etc/init.d"
	fi
done
bad_levels=$(printf '%s\n' "$out" | awk '$2 !~ /^(sysinit|boot|default|shutdown)$/')
if [ -z "$bad_levels" ]; then ok; else bad "runlevels: unknown runlevels: $bad_levels"; fi

run grub_cmdline
is "grub: modules, root type, quiet" 'modules=sd-mod,usb-storage,btrfs,nvme rootfstype=btrfs quiet'
run grub_cmdline VOID_SERIAL_CONSOLE=1
is "grub: a serial console adds ttyS0" \
	'modules=sd-mod,usb-storage,btrfs,nvme rootfstype=btrfs quiet console=tty0 console=ttyS0,115200n8'

mods=$tmp/modules
printf '%s\n' af_packet >"$mods"
run add_modules -- "$mods" fuse zram fuse af_packet
same "modules: each listed once" "$mods" af_packet fuse zram
shells=$tmp/shells
printf '%s\n' /bin/sh >"$shells"
run add_shell -- "$shells" /bin/ash
run add_shell -- "$shells" /bin/ash
same "shells: added once" "$shells" /bin/sh /bin/ash

mkdir -p "$tmp/sub/etc"
printf '%s\n' 'old:100000:65536' 'big:300000:65536' >"$tmp/sub/etc/subuid"
run add_subids -- "$tmp/sub" g
run add_subids -- "$tmp/sub" g
same "subuid: a new range after the last, once" "$tmp/sub/etc/subuid" 'old:100000:65536' 'big:300000:65536' 'g:365536:65536'
same "subgid: a missing file starts at 100000" "$tmp/sub/etc/subgid" 'g:100000:65536'

# ── accounts ──

run groups_for -- admin devices,audio
is "groups: an administrator" wheel,boxes,video,input,seat,storage,cdrom,netdev,audio
run groups_for -- standard virtualization
is "groups: virtualization adds kvm" boxes,kvm
run groups_for -- standard containers
is "groups: everyone is in boxes" boxes
run groups_for -- standard root
refused "groups: an unknown permission is refused" 'unknown permission: root'

# ── dotfiles ──

run check_url -- https://github.com/itsgjohn/dotfiles
is "url: https passes"
run check_url -- git@github.com:me/dots.git
is "url: git@ passes"
run check_url -- "https://example.org/a'b"
refused "url: a quote is refused" 'bad dotfiles URL'
run check_url -- example.org/dots
refused "url: no scheme is refused" 'bad dotfiles URL'

if [ "$(ls -A "$tmp/work")" = stray-file ]; then
	ok
else
	bad "a function created a file"
fi

# ── preflight refuses before touching anything ──

hook() {
	status=0
	out=$(cd "$tmp/work" && env VOID_TARGET="$tmp/target" "$@" \
		"$SH" "$root/backend/hooks/10-preflight.sh" 2>&1) || status=$?
	err=$out
}
hook VOID_STRATEGY=alongside VOID_DISK=/dev/null
refused "preflight: an unknown strategy" "VOID_STRATEGY must be whole or custom"
hook VOID_DISK=/dev/null
refused "preflight: no strategy" "VOID_STRATEGY must be whole or custom, not ''"
hook VOID_STRATEGY=whole VOID_DISK=/dev/null
refused "preflight: not a block device" "not a block device: '/dev/null'"
if [ ! -e "$tmp/target" ]; then ok; else bad "preflight created the target"; fi

# ── the Zig disk rules (src/target.zig) match the sh guards ──
# The refusals below need real block devices and lsblk, which the test
# environment may not have, so the guards are pinned by reading the hooks.

tgt=$root/src/target.zig
part=$root/backend/hooks/20-partition.sh
pre=$root/backend/hooks/10-preflight.sh
zig_guid=$(sed -n 's/^pub const esp_type_guid = "\(.*\)";$/\1/p' "$tgt" | tr '[:upper:]' '[:lower:]')
sh_guid=$(sed -n 's/.*type=\([0-9A-Fa-f-]*\), name=.*EFI.*/\1/p' "$part" | tr '[:upper:]' '[:lower:]')
if [ -n "$zig_guid" ] && [ "$zig_guid" = "$sh_guid" ]; then
	ok
else
	bad "ESP type GUID: target.zig '$zig_guid' vs 20-partition.sh '$sh_guid'"
fi
zig_mib=$(sed -n 's/^pub const esp_mib = \([0-9]*\);$/\1/p' "$tgt")
# shellcheck disable=SC2016 # the pattern matches a literal $ in the hook
part_mib=$(sed -n 's/.*size=\${VOID_ESP_MIB:-\([0-9]*\)}MiB.*/\1/p' "$part")
# shellcheck disable=SC2016 # the pattern matches a literal $ in the hook
pre_mib=$(sed -n 's/.*case \${VOID_ESP_MIB:-\([0-9]*\)} in.*/\1/p' "$pre")
if [ -n "$zig_mib" ] && [ "$zig_mib" = "$part_mib" ] && [ "$zig_mib" = "$pre_mib" ]; then
	ok
else
	bad "ESP size: target.zig '$zig_mib', 20-partition.sh '$part_mib', 10-preflight.sh '$pre_mib'"
fi
# shellcheck disable=SC2016 # the pattern matches a literal $ in the hook
pre_min=$(sed -n 's/.*"\${VOID_ESP_MIB:-[0-9]*}" -ge \([0-9]*\) \].*/\1/p' "$pre")
if [ -n "$pre_min" ] && [ "$zig_mib" -ge "$pre_min" ]; then
	ok
else
	bad "target.zig ESP size '$zig_mib' is below preflight's minimum '$pre_min'"
fi
# target.blockReason refuses efi == root and a non-FAT ESP without format.
# shellcheck disable=SC2016 # the pattern matches a literal $ in the hook
if grep -q '\[ "\$efi" != "\$root" \] || die' "$pre"; then
	ok
else
	bad "preflight: no guard against the same partition for efi and root"
fi
if grep -q 'VOID_EFI_FORMAT:-0}" != 1 \] && .*!= vfat \]' "$pre"; then
	ok
else
	bad "preflight: no guard against a non-FAT ESP without format"
fi

# ── automount (system/files) decides what to mount from udev's properties ──

am=$root/../system/files/usr/libexec/universal/automount
fstab=$tmp/am-fstab
printf '%s\n' '# root' 'UUID=ROOTUUID / btrfs defaults 0 0' '/dev/sdz9 /data ext4 defaults 0 2' >"$fstab"
# amrun VAR=value... -- <function> [argument...]: calls an automount function
# with the event's properties, findmnt stubbed to find nothing mounted.
mkdir -p "$tmp/stub"
printf '%s\n' '#!/bin/sh' 'exit 0' >"$tmp/stub/findmnt"
chmod +x "$tmp/stub/findmnt"
amrun() {
	status=0
	out=$(env -i PATH="$tmp/stub:$PATH" AUTOMOUNT_LIB=1 AUTOMOUNT_FSTAB="$fstab" "$@" 2>&1) || status=$?
}
# shellcheck disable=SC2016 # expanded by the inner shell
amcall='. "$1"; shift; "$@"'
wanted_is() {
	want=$1
	name=$2
	shift 2
	amrun "$@" "$SH" -c "$amcall" sh "$am" wanted
	if [ "$want" = yes ] && [ "$status" -eq 0 ]; then ok
	elif [ "$want" = no ] && [ "$status" -ne 0 ]; then ok
	else bad "automount: $name (want $want, status $status): $out"; fi
}
usb="ID_FS_USAGE=filesystem DEVNAME=/dev/sdb1 ID_FS_UUID=AAAA-1111"
# shellcheck disable=SC2086 # word lists, split on purpose
{
	wanted_is yes "a FAT stick is mounted" $usb ID_FS_TYPE=vfat
	wanted_is yes "an internal ext4 partition is mounted" ID_FS_USAGE=filesystem DEVNAME=/dev/nvme0n1p3 ID_FS_TYPE=ext4 ID_FS_UUID=E1
	wanted_is no "a partition in fstab by UUID is left" ID_FS_USAGE=filesystem DEVNAME=/dev/sda2 ID_FS_TYPE=btrfs ID_FS_UUID=ROOTUUID
	wanted_is no "a partition in fstab by name is left" ID_FS_USAGE=filesystem DEVNAME=/dev/sdz9 ID_FS_TYPE=ext4 ID_FS_UUID=X
	wanted_is no "the EFI partition is left" $usb ID_FS_TYPE=vfat ID_PART_ENTRY_TYPE=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
	wanted_is no "Windows recovery is left" $usb ID_FS_TYPE=ntfs ID_PART_ENTRY_TYPE=de94bba4-06d1-4d40-a16a-bfd50179d6ac
	wanted_is no "an MBR EFI partition is left" $usb ID_FS_TYPE=vfat ID_PART_ENTRY_TYPE=0xef
	wanted_is no "swap is left" $usb ID_FS_TYPE=swap
	wanted_is no "an encrypted partition is left" $usb ID_FS_TYPE=crypto_LUKS
	wanted_is no "a loop device is left" ID_FS_USAGE=filesystem DEVNAME=/dev/loop0 ID_FS_TYPE=ext4
	wanted_is no "zram is left" ID_FS_USAGE=filesystem DEVNAME=/dev/zram0 ID_FS_TYPE=ext4
	wanted_is no "a disc is left" ID_FS_USAGE=filesystem DEVNAME=/dev/sr0 ID_FS_TYPE=iso9660
	wanted_is no "a partition table is left" ID_FS_USAGE=raid DEVNAME=/dev/sdb ID_FS_TYPE=dos
	wanted_is no "UDISKS_IGNORE is honoured" $usb ID_FS_TYPE=vfat UDISKS_IGNORE=1
}
printf '%s\n' '#!/bin/sh' 'echo /media/x' >"$tmp/stub/findmnt"
# shellcheck disable=SC2086
wanted_is no "a partition mounted already is left" $usb ID_FS_TYPE=vfat
printf '%s\n' '#!/bin/sh' 'exit 0' >"$tmp/stub/findmnt"

# shellcheck disable=SC2016 # a literal $(x)
amrun "$SH" -c "$amcall" sh "$am" safe_name 'My Disk/../$(x)'
if [ "$out" = My-Disk-..-x- ] || [ "$out" = 'My-Disk-..-x' ]; then ok; else bad "automount: safe_name: '$out'"; fi
amrun "$SH" -c "$amcall" sh "$am" safe_name '../..'
case $out in */*) bad "automount: safe_name kept a slash: $out" ;; *) ok ;; esac

# The event loop hands each event's properties, and only the known ones, to
# handle.
# shellcheck disable=SC2016 # expanded by the inner shell
amrun "$SH" -c '. "$1"; handle() { echo "$ACTION $SUBSYSTEM $DEVNAME ${ID_FS_LABEL:-} ${EVIL:-none}"; }
	printf "%s\n" ACTION=add SUBSYSTEM=block DEVNAME=/dev/sdb1 "ID_FS_LABEL=a b" EVIL=1 "" \
		ACTION=remove SUBSYSTEM=block DEVNAME=/dev/sdc1 "" | event_loop; wait' sh "$am"
got=$(printf '%s\n' "$out" | sort)
want=$(printf '%s\n' 'add block /dev/sdb1 a b none' 'remove block /dev/sdc1  none' | sort)
if [ "$got" = "$want" ]; then ok; else bad "automount: event_loop: $out"; fi

# ── load-image checks its arguments before touching any store ──

li=$root/../system/files/usr/libexec/boxes/load-image
status=0
out=$(BOXES_STORE="$tmp/store" "$SH" "$li" 2>&1) || status=$?
if [ "$status" -eq 2 ] && [ ! -e "$tmp/store" ]; then ok; else bad "load-image: no argument: $status $out"; fi
mkdir -p "$tmp/noimg"
status=0
out=$(BOXES_STORE="$tmp/store" "$SH" "$li" "$tmp/noimg" 2>&1) || status=$?
if [ "$status" -ne 0 ] && [ ! -e "$tmp/store" ]; then
	case $out in *'no images in'*) ok ;; *) bad "load-image: empty dir: $out" ;; esac
else
	bad "load-image: empty dir: $out"
fi

# ── boxes ──

run check_image -- ghcr.io/itsgjohn/podman-image:latest
is "image: a registry name passes"
run check_image -- docker.io/me/img@sha256:abc123
is "image: a digest passes"
run check_image -- 'me/img;rm'
refused "image: shell characters are refused" 'bad boxes image'
run check_image -- -x
refused "image: a leading dash is refused" 'bad boxes image'
run check_image -- ''
refused "image: empty is refused" 'bad boxes image'

run boxes_conf -- own ghcr.io/me/box:1
case $out in *'
image = ghcr.io/me/box:1') ok ;; *) bad "boxes_conf: own sets the image: $out" ;; esac
run boxes_conf -- default ''
if [ "$status" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep '^image')" = 'image = ghcr.io/itsgjohn/podman-image:test' ]; then ok; else
	bad "boxes_conf: default sets the base image: $out $err"
fi
run boxes_conf -- none ''
case $out in *'
image = none') ok ;; *) bad "boxes_conf: none sets image = none: $out" ;; esac
run boxes_conf -- maybe ''
refused "boxes_conf: an unknown choice is refused" 'bad boxes choice'

store=/usr/lib/containers/storage
sc=$tmp/storage.conf
mp='mount_program = "/usr/bin/fuse-overlayfs"'
fm='force_mask = "shared"'
rm -f "$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: a missing file is created" "$sc" '[storage]' 'driver = "overlay"' '' '[storage.options]' \
	"additionalimagestores = [\"$store\"]" '' '[storage.options.overlay]' "$mp" "$fm"
printf '%s\n' '[storage]' 'driver = "overlay"' '[storage.options]' '# additionalimagestores = [' '# ]' 'pull_options = {}' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: added under [storage.options], comments kept" "$sc" '[storage]' 'driver = "overlay"' \
	'[storage.options]' "additionalimagestores = [\"$store\"]" '# additionalimagestores = [' '# ]' 'pull_options = {}' \
	'' '[storage.options.overlay]' "$mp" "$fm"
printf '%s\n' '[storage]' '[storage.options]' 'additionalimagestores = [' '  "/old",' ']' 'size = ""' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: an old multi-line list is replaced" "$sc" '[storage]' '[storage.options]' \
	"additionalimagestores = [\"$store\"]" 'size = ""' '' '[storage.options.overlay]' "$mp" "$fm"
printf '%s\n' '[storage]' 'driver = "btrfs"' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: a missing section is added" "$sc" '[storage]' 'driver = "btrfs"' '' '[storage.options]' \
	"additionalimagestores = [\"$store\"]" '' '[storage.options.overlay]' "$mp" "$fm"
printf '%s\n' '[storage]' '[storage.options]' '[storage.options.overlay]' '#mount_program = "/x"' 'mount_program = "/old"' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: fuse-overlayfs set in an existing overlay section, once" "$sc" '[storage]' '[storage.options]' \
	"additionalimagestores = [\"$store\"]" '[storage.options.overlay]' "$mp" "$fm" '#mount_program = "/x"'
printf '%s\n' '[storage]' '[storage.options.overlay]' 'force_mask = "private"' 'mountopt = "nodev"' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: an old force_mask is replaced" "$sc" '[storage]' '[storage.options.overlay]' \
	"$mp" "$fm" 'mountopt = "nodev"' '' '[storage.options]' "additionalimagestores = [\"$store\"]"

# ── the fake backend names the real stages ──

real=$(sed -n 's/^step \([a-z-]*\)$/\1/p' "$root"/backend/hooks/[0-9][0-9]-*.sh | tr '\n' ' ')
fake=$(VOID_HOOK_DELAY=0 "$SH" "$root/dev/fake-backend" | sed -n 's/^@@STEP //p' | tr '\n' ' ')
if [ "$real" = "$fake" ]; then ok; else bad "fake-backend stages '$fake' differ from the hooks '$real'"; fi
status=0
out=$(VOID_HOOK_DELAY=0 VOID_FAKE_FAIL=mount "$SH" "$root/dev/fake-backend" 2>&1) || status=$?
case $out in
*'@@STEP mount'*'failing on purpose'*) if [ "$status" -ne 0 ]; then ok; else bad "fake-backend: VOID_FAKE_FAIL exits 0"; fi ;;
*) bad "fake-backend: VOID_FAKE_FAIL did not fail at mount: $out" ;;
esac

# ── boxes (system/boxes/) installs where the boxes hook expects it ──

bx=$(mktemp -d)
status=0
out=$("$SH" "$root/../system/boxes/install.sh" --destdir "$bx" 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ -x "$bx/usr/local/bin/boxes" ] &&
	[ -f "$bx/etc/boxes/templates/cli.box" ] && [ -f "$bx/etc/boxes/templates/desktop.box" ] &&
	[ -x "$bx/usr/local/share/boxes/helpers/vm" ] && [ -f "$bx/etc/boxes/boxes.conf" ]; then
	ok
else
	bad "boxes install.sh: $out"
fi
echo mine >"$bx/etc/boxes/boxes.conf"
"$SH" "$root/../system/boxes/install.sh" --destdir "$bx" >/dev/null 2>&1
if [ "$(cat "$bx/etc/boxes/boxes.conf")" = mine ]; then ok; else bad "boxes install.sh replaced boxes.conf"; fi
rm -rf "$bx"

# ── /etc/profile.d/10-user-bin.sh puts ~/.local/bin after the system folders ──

pf="$root/../system/files/etc/profile.d/10-user-bin.sh"
# shellcheck disable=SC2016 # $1 and $PATH expand in the child shell
out=$(HOME=/home/u PATH=/usr/bin:/bin "$SH" -uc '. "$1"; . "$1"; echo "$PATH"' sh "$pf" 2>&1)
if [ "$out" = /usr/bin:/bin:/home/u/.local/bin ]; then ok; else bad "profile.d PATH: $out"; fi

# ── the desktop login script leaves non-interactive shells alone ──

pd="$root/../system/files/etc/profile.d/90-desktop.sh"
mkdir -p "$tmp/dstub"
# shellcheck disable=SC2016 # expands in the stub
printf '%s\n' '#!/bin/sh' 'echo "boxes $*" >>"$LOG"' >"$tmp/dstub/boxes"
chmod +x "$tmp/dstub/boxes"
# shellcheck disable=SC2016
LOG=$tmp/dlog PATH="$tmp/dstub:$PATH" "$SH" -c '. "$1"' sh "$pd" </dev/null >/dev/null 2>&1 || true
if [ ! -e "$tmp/dlog" ]; then ok; else bad "90-desktop.sh ran boxes in a non-interactive shell: $(cat "$tmp/dlog")"; fi

# ── exec_files: the programs under system/files, and only those ──

sysfiles=$root/../system/files
run exec_files
# shellcheck disable=SC2086 # a word list
listed=$(printf '%s\n' $out | sort)
present=$(cd "$sysfiles" && find . -type f -exec sh -c 'head -c2 "$1" | grep -q "#!"' sh {} \; -print | sed 's|^\./||' | sort)
if [ "$listed" = "$present" ]; then ok; else
	bad "exec_files does not match the scripts in system/files: listed '$(echo "$listed" | tr '\n' ' ')', present '$(echo "$present" | tr '\n' ' ')'"
fi

echo "$SH: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
