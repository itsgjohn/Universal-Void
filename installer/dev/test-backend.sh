#!/bin/sh
# Tests the functions in backend/lib.sh, that preflight refuses bad input
# before touching anything, firmware matching and firmware-prune on a fake
# sysfs and firmware tree, and that dev/fake-backend names the same stages as
# the real hooks. Scratch files only; no disk is ever touched.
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
is "subvolumes: without swap" '@ /' '@home /home' '@snapshots /.snapshots' '@log /var/log' '@cache /var/cache/xbps'
run subvolumes VOID_SWAP_GIB=4
is "subvolumes: a swapfile adds @swap" '@ /' '@home /home' '@snapshots /.snapshots' '@log /var/log' \
	'@cache /var/cache/xbps' '@swap /swap'
opts=noatime,compress=zstd:1
run fstab_lines VOID_SWAP_GIB=4 -- ROOT ESP
is "fstab: subvolumes, ESP, swapfile, tmpfs" \
	'# Written by the installer. <device> <mount point> <type> <options> <dump> <pass>' \
	"UUID=ROOT / btrfs subvol=/@,$opts 0 0" \
	"UUID=ROOT /home btrfs subvol=/@home,$opts 0 0" \
	"UUID=ROOT /.snapshots btrfs subvol=/@snapshots,$opts 0 0" \
	"UUID=ROOT /var/log btrfs subvol=/@log,$opts 0 0" \
	"UUID=ROOT /var/cache/xbps btrfs subvol=/@cache,$opts 0 0" \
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

locales=$tmp/libc-locales
printf '%s\n' '#de_DE.UTF-8 UTF-8' '#de_DE ISO-8859-1' '#en_US.UTF-8 UTF-8' '#fr_FR.UTF-8 UTF-8' >"$locales"
run enable_locales VOID_LOCALE=de_DE.UTF-8 -- "$locales"
same "locales: the chosen one and the rescue one" "$locales" \
	'de_DE.UTF-8 UTF-8' '#de_DE ISO-8859-1' 'en_US.UTF-8 UTF-8' '#fr_FR.UTF-8 UTF-8'
run enable_locales VOID_LOCALE=xx_XX.UTF-8 -- "$locales"
refused "locales: an unknown locale is refused" 'unknown locale: xx_XX.UTF-8'

mango=$tmp/config.conf
printf '%s\n' 'xkb_rules_layout=us' 'xkb_rules_variant=intl' 'bind=SUPER,d,spawn,rofi -show drun' >"$mango"
run mango_keyboard VOID_XKB_LAYOUT=de,us 'VOID_XKB_VARIANT=,' VOID_XKB_OPTIONS=grp:win_space_toggle -- "$mango"
same "mango: layouts set, options added" "$mango" 'xkb_rules_layout=de,us' 'xkb_rules_variant=,' \
	'bind=SUPER,d,spawn,rofi -show drun' 'xkb_rules_options=grp:win_space_toggle'
run mango_keyboard VOID_XKB_LAYOUT=fr -- "$mango"
same "mango: empty settings are removed" "$mango" 'xkb_rules_layout=fr' 'bind=SUPER,d,spawn,rofi -show drun'
run mango_launcher -- "$mango"
same "mango: the launcher key opens Noctalia" "$mango" 'xkb_rules_layout=fr' \
	'bind=SUPER,d,spawn,noctalia msg panel-toggle launcher'

printf '%s\n' 'bind=Alt,Return,spawn,foot' 'bind=alt+shift,Return,dwindle_toggle_split_direction' >"$mango"
run mango_terminal -- "$mango"
same "mango: the terminal key opens the chooser" "$mango" 'bind=Alt,Return,spawn,foot -e void-term' \
	'bind=alt+shift,Return,dwindle_toggle_split_direction' 'bind=alt+ctrl,Return,spawn,foot -e void-term --choose'
run mango_terminal -- "$mango"
same "mango: the chooser keys are set once" "$mango" 'bind=Alt,Return,spawn,foot -e void-term' \
	'bind=alt+shift,Return,dwindle_toggle_split_direction' 'bind=alt+ctrl,Return,spawn,foot -e void-term --choose'

# ── accounts ──

run groups_for -- admin devices,audio
is "groups: an administrator" wheel,video,input,storage,optical,plugdev,network,audio
run groups_for -- standard containers
is "groups: containers adds no group"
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

# ── firmware matching and firmware-prune (system/files) ──

sysfiles=$root/../system/files
fwlib=$sysfiles/usr/lib/void/firmware.sh
fwprune=$sysfiles/usr/bin/firmware-prune
# fwfixture SUFFIX KVER: set the paths of fake system "fwroot<SUFFIX>" and create its base dirs.
fwfixture() {
	fwroot=$tmp/fwroot$1
	fwsys=$tmp/fwsys$1
	kmod=$fwroot/usr/lib/modules/$2
	fwd=$fwroot/usr/lib/firmware
	fwconf=$fwroot/etc/xbps.d/90-firmware-prune.conf
	fwdb=$tmp/fwdb$1
	mkdir -p "$kmod" "$fwd"
}
fwfixture "" 6.1.0_1
mkdir -p "$fwd/amdgpu" "$fwd/nvidia/tu102" "$fwd/amd-ucode" "$fwd/cirrus" "$fwd/shared" \
	"$fwd/intel" "$fwd/dual" "$fwd/radeon" "$fwsys/bus/pci/devices/0000:00:00.0" \
	"$fwsys/bus/pci/devices/0000:00:14.3" "$fwsys/bus/usb/devices/1-1:1.0"
cat >"$kmod/modules.alias" <<'EOF'
# Aliases extracted from modules themselves.
alias pci:v00001002d00007340sv*sd*bc*sc*i* amdgpu
alias pci:v000010DEd*sv*sd*bc03sc*i* nouveau
alias pci:v00008086d0000272[34]sv*sd*bc*sc*i* iwlwifi
alias usb:v0E8Dp7601d*dc*dsc*dp*ic*isc*ip*in* mt7601u
alias pci:v000010ECd0000B723sv*sd*bc*sc*i* dualbus
alias usb:v0BDApB723d*dc*dsc*dp*ic*isc*ip*in* dualbus
alias acpi*:CSC3551:* snd_hda_scodec_cs35l41
EOF
printf '%s:\n' kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko.zst kernel/drivers/gpu/drm/nouveau/nouveau.ko.zst \
	kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko.zst kernel/drivers/net/wireless/mediatek/mt7601u/mt7601u.ko.zst \
	kernel/drivers/net/dualbus.ko.zst kernel/sound/pci/hda/snd-hda-scodec-cs35l41.ko.zst \
	kernel/drivers/bluetooth/btintel.ko.zst >"$kmod/modules.dep"
# modinfo stub: modinfo -b ROOT -k VER -F firmware MODULE... reads $FWDB.
cat >"$tmp/modinfo" <<'EOF'
#!/bin/sh
shift 6
for m; do awk -v m="$m" '$1 == m { print $2 }' "$FWDB"; done
EOF
cat >"$tmp/fwdb" <<'EOF'
amdgpu amdgpu/navi10_sos.bin
amdgpu amdgpu/gc_*.bin
nouveau nvidia/tu104/gsp.bin
nouveau shared/common.bin
iwlwifi shared/common.bin
iwlwifi iwlwifi-cc-a0-77.ucode
dualbus dual/fw.bin
mt7601u mt7601u.bin
snd_hda_scodec_cs35l41 cirrus/cs35l41.bin
btintel intel/ibt-1.sfi
EOF
# xbps stubs: the query lists one firmware package; the install logs its
# arguments and unpacks it again (minus what the configuration names).
cat >"$tmp/xbps-query" <<'EOF'
#!/bin/sh
echo 'ii linux-firmware-amd-20260810_1 AMD firmware'
EOF
cat >"$tmp/xbps-install" <<'EOF'
#!/bin/sh
echo "$*" >"$FWLOG"
for f in amdgpu/navi10_sos.bin.zst amdgpu/gc_11_0_0_pfp.bin.xz; do
	grep -qxF "noextract=/usr/lib/firmware/$f" "$FWCONF" 2>/dev/null || : >"$FWD/$f"
done
EOF
chmod +x "$tmp/modinfo" "$tmp/xbps-query" "$tmp/xbps-install"
echo pci:v00008086d00009A14sv00001D72sd00002125bc06sc00i00 >"$fwsys/bus/pci/devices/0000:00:00.0/modalias"
echo pci:v00008086d00002723sv00008086sd00000084bc02sc80i00 >"$fwsys/bus/pci/devices/0000:00:14.3/modalias"
echo usb:v0E8Dp7601d0000dc00dsc00dp00icFFiscFFipFFin00 >"$fwsys/bus/usb/devices/1-1:1.0/modalias"
for f in amdgpu/navi10_sos.bin.zst amdgpu/gc_11_0_0_pfp.bin.xz amdgpu/unclaimed.bin nvidia/tu102/gsp.bin \
	shared/common.bin iwlwifi-cc-a0-77.ucode dual/fw.bin mt7601u.bin cirrus/cs35l41.bin intel/ibt-1.sfi \
	amd-ucode/microcode_amd.bin; do
	echo "$f" >"$fwd/$f"
done
ln -s tu102 "$fwd/nvidia/tu104"
ln -s ../amdgpu/navi10_sos.bin.zst "$fwd/radeon/alias.bin.zst"
ln -s iwlwifi-cc-a0-77.ucode "$fwd/iwlwifi-alias.ucode"

fwenv() {
	env FW_SYSFS="$fwsys" FW_MODINFO="$tmp/modinfo" FWDB="$fwdb" FW_XBPS_QUERY="$tmp/xbps-query" \
		FW_XBPS_INSTALL="$tmp/xbps-install" FWLOG="$tmp/xbps.log" FWCONF="$fwconf" FWD="$fwd" "$@"
}
# fwlib_run <function> <argument>...: a firmware.sh function. Sets $out, $status.
fwlib_run() {
	status=0
	# shellcheck disable=SC2016 # expanded by the inner shell
	out=$(fwenv "$SH" -c '. "$1"; shift; "$@"' test "$fwlib" "$@" 2>"$tmp/err") || status=$?
	err=$(cat "$tmp/err")
}
# fwprune_run <argument>...: firmware-prune -r $fwroot. Sets $out, $status.
fwprune_run() {
	status=0
	out=$(fwenv "$SH" "$fwprune" -r "$fwroot" "$@" 2>&1) || status=$?
	err=$out
}
fwlist() { (cd "$fwd" && find . | sort); }

fwlib_run fw_kernels "$fwroot"
is "firmware: kernels found" 6.1.0_1
fwlib_run fw_modaliases
is "firmware: present modaliases" pci:v00008086d00002723sv00008086sd00000084bc02sc80i00 \
	pci:v00008086d00009A14sv00001D72sd00002125bc06sc00i00 usb:v0E8Dp7601d0000dc00dsc00dp00icFFiscFFipFFin00
printf '%s\n' pci:v00008086d00002723sv00008086sd00000084bc02sc80i00 \
	usb:v0E8Dp7601d0000dc00dsc00dp00icFFiscFFipFFin00 >"$tmp/devs"
fwlib_run fw_match "$fwroot" 6.1.0_1 <"$tmp/devs"
is "firmware: present devices match their modules (globs, [34])" iwlwifi mt7601u
printf '%s\n' 'a[1]*.bin' >"$tmp/odd"
printf 'f\ta[1]*.bin\n' >"$tmp/odd.tree"
fwlib_run fw_pattern "$tmp/odd.tree" <"$tmp/odd"
is "firmware: noextract patterns escape fnmatch characters" 'noextract=/usr/lib/firmware/a\[1\]\*.bin'
printf '%s\n' "$out" >"$tmp/odd.conf"
fwlib_run fw_gone "$tmp/odd.conf"
is "firmware: noextract patterns read back" "$(printf 'g\ta[1]*.bin')"

# fw_prune_plan: the lists firmware-prune acts on, before it changes anything.
mkdir -p "$tmp/plan1"
fwlib_run fw_prune_plan "$fwroot" "$tmp/plan1"
is "fw_prune_plan: succeeds and prints nothing"
is_list() { # is_list NAME FILE LINE...: the file's lines are exactly these
	name=$1 f=$2
	shift 2
	status=0
	out=$(cat "$f")
	is "$name" "$@"
}
is_list "fw_prune_plan: delete" "$tmp/plan1/delete" amdgpu/gc_11_0_0_pfp.bin.xz amdgpu/navi10_sos.bin.zst \
	nvidia/tu102/gsp.bin nvidia/tu104 radeon/alias.bin.zst
is_list "fw_prune_plan: restore is empty" "$tmp/plan1/restore"
is_list "fw_prune_plan: keep" "$tmp/plan1/keep" cirrus/cs35l41.bin dual/fw.bin intel/ibt-1.sfi \
	iwlwifi-cc-a0-77.ucode mt7601u.bin shared/common.bin
is_list "fw_prune_plan: patterns" "$tmp/plan1/patterns" \
	noextract=/usr/lib/firmware/amdgpu/gc_11_0_0_pfp.bin.xz noextract=/usr/lib/firmware/amdgpu/navi10_sos.bin.zst \
	noextract=/usr/lib/firmware/nvidia/tu102/gsp.bin noextract=/usr/lib/firmware/nvidia/tu104 \
	"$(printf '#link\tnvidia/tu104\tnvidia/tu102')" noextract=/usr/lib/firmware/radeon/alias.bin.zst \
	"$(printf '#link\tradeon/alias.bin.zst\tamdgpu/navi10_sos.bin.zst')"
before=$(fwlist)
fwprune_run -n
is "firmware-prune -n: the summary" "firmware-prune: would prune 5 files (0.0 MiB), kept 9"
if [ "$(fwlist)" = "$before" ] && [ ! -e "$fwconf" ]; then ok; else bad "firmware-prune -n changed something"; fi

fwprune_run
is "firmware-prune: the summary" "firmware-prune: pruned 5 files (0.0 MiB), kept 9"
gone=
for f in amdgpu/navi10_sos.bin.zst amdgpu/gc_11_0_0_pfp.bin.xz nvidia radeon; do
	[ ! -e "$fwd/$f" ] && [ ! -L "$fwd/$f" ] || gone="$gone $f"
done
if [ -z "$gone" ]; then ok; else bad "firmware-prune: absent-PCI firmware (compressed, glob, via a link) still there:$gone"; fi
kept=
for f in iwlwifi-cc-a0-77.ucode iwlwifi-alias.ucode shared/common.bin dual/fw.bin mt7601u.bin cirrus/cs35l41.bin \
	intel/ibt-1.sfi amd-ucode/microcode_amd.bin amdgpu/unclaimed.bin; do
	[ -e "$fwd/$f" ] || kept="$kept $f"
done
if [ -z "$kept" ]; then ok; else bad "firmware-prune: kept firmware (present, USB, non-PCI, unclaimed) is missing:$kept"; fi
if [ "$(grep -c '^noextract=' "$fwconf")" = 5 ] && grep -q '^# Written by firmware-prune' "$fwconf" &&
	grep -qxF 'noextract=/usr/lib/firmware/nvidia/tu102/gsp.bin' "$fwconf"; then
	ok
else
	bad "firmware-prune: the xbps configuration: $(cat "$fwconf")"
fi

fwprune_run
is "firmware-prune: a second run prunes nothing" "firmware-prune: pruned 0 files (0.0 MiB), kept 9"
if [ "$(grep -c '^noextract=' "$fwconf")" = 5 ]; then ok; else bad "firmware-prune: a second run lost patterns"; fi

# A hardware change: an AMD GPU appears. Its firmware comes back.
mkdir -p "$fwsys/bus/pci/devices/0000:03:00.0"
echo pci:v00001002d00007340sv00001002sd00000B0Cbc03sc00i00 >"$fwsys/bus/pci/devices/0000:03:00.0/modalias"
fwprune_run -n
is "firmware-prune -n: a new device's firmware would be restored" \
	"firmware-prune: would restore 3 files pruned before (reinstalls the linux-firmware packages)" \
	"firmware-prune: would prune 0 files (0.0 MiB), kept 9"
fwprune_run
case $out in
*'pruned 0 files (0.0 MiB), kept 11') ok ;;
*) bad "firmware-prune: the summary after a restore: $out" ;;
esac
if [ "$status" -eq 0 ] && [ -e "$fwd/amdgpu/navi10_sos.bin.zst" ] && [ -e "$fwd/amdgpu/gc_11_0_0_pfp.bin.xz" ] &&
	[ "$(cat "$tmp/xbps.log")" = "-r $fwroot -fy linux-firmware-amd" ] &&
	[ "$(grep -c '^noextract=' "$fwconf")" = 2 ]; then
	ok
else
	bad "firmware-prune: restoring after a hardware change: $out"
fi

rm -f "$tmp/xbps.log"
fwprune_run --all
if [ "$status" -eq 0 ] && [ ! -e "$fwconf" ] && [ "$(cat "$tmp/xbps.log")" = "-r $fwroot -fy linux-firmware-amd" ]; then
	ok
else
	bad "firmware-prune --all: $out"
fi

# WHENCE attribution, on a second fake system: undeclared firmware of absent
# PCI-only drivers goes; USB helpers, mixed-bus drivers, present devices and
# files of no module stay.
fwfixture 2 6.2.0_1
whence=$fwroot/usr/share/licenses/linux-firmware/WHENCE
mkdir -p "$fwd/ath11k/WCN6855/hw2.0" "$fwd/intel" "$fwd/mix" "$fwd/mellanox" "$fwd/qcom" \
	"$fwd/amd-ucode" "$fwsys/bus/pci/devices/0000:00:00.0" "${whence%/*}"
cat >"$kmod/modules.alias" <<'EOF'
alias pci:v00008086d00002725sv*sd*bc*sc*i* iwlwifi
alias pci:v000017CBd00001103sv*sd*bc*sc*i* ath11k_pci
alias usb:v8087p0032d*dc*dsc*dp*ic*isc*ip*in* btusb
alias pci:v00001234d00005678sv*sd*bc*sc*i* mix-drv
alias acpi*:MIX0001:* mix-drv
alias pci:v000015B3d0000CB84sv*sd*bc*sc*i* mlxsw_spectrum
EOF
{
	echo 'kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko.zst:'
	echo 'kernel/drivers/net/wireless/intel/iwlwifi/mvm/iwlmvm.ko.zst: kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko.zst'
	echo 'kernel/drivers/net/wireless/ath/ath11k/ath11k.ko.zst:'
	echo 'kernel/drivers/net/wireless/ath/ath11k/ath11k_pci.ko.zst: kernel/drivers/net/wireless/ath/ath11k/ath11k.ko.zst'
	echo 'kernel/drivers/bluetooth/btintel.ko.zst:'
	echo 'kernel/drivers/bluetooth/btusb.ko.zst: kernel/drivers/bluetooth/btintel.ko.zst'
	echo 'kernel/drivers/misc/mix-drv.ko.zst:'
	echo 'kernel/drivers/net/ethernet/mellanox/mlxsw/mlxsw_spectrum.ko.zst:'
} >"$kmod/modules.dep"
echo 'mix_drv mix/declared.bin' >"$fwdb"
echo pci:v000015B3d0000CB84sv000015B3sd00000001bc02sc00i00 >"$fwsys/bus/pci/devices/0000:00:00.0/modalias"
for f in iwlwifi-ty-a0-gf-a0-89.ucode ath11k/WCN6855/hw2.0/amss.bin.zst 'ath11k/WCN6855/hw2.0/board 2.bin' \
	intel/ibt-0040-0041.sfi mix/declared.bin mix/whence.bin mellanox/mlxsw.mfa2 qcom/tplg.bin \
	amd-ucode/microcode.bin; do
	echo "$f" >"$fwd/$f"
done
ln -s iwlwifi-ty-a0-gf-a0-89.ucode "$fwd/iwlwifi-alias.ucode"
ln -s iwlwifi-ty-a0-gf-a0-89.ucode "$fwd/iwlwifi-unlisted.ucode"

# Without WHENCE, only declared names count: nothing here is pruned.
fwprune_run -n
is "firmware-prune -n: no WHENCE keeps undeclared firmware (old behaviour)" \
	"firmware-prune: would prune 0 files (0.0 MiB), kept 11"

cat >"$whence" <<'EOF'
--------------------------------------------------------------------------

Driver: iwlwifi - Intel Wireless Wifi

File: iwlwifi-ty-a0-gf-a0-89.ucode
Link: iwlwifi-alias.ucode -> iwlwifi-ty-a0-gf-a0-89.ucode

Licence: Redistributable. See LICENCE.iwlwifi_firmware for details.

--------------------------------------------------------------------------

Driver: ath11k - Qualcomm Technologies 802.11ax chipset support

File: ath11k/WCN6855/hw2.0/amss.bin
RawFile: "ath11k/WCN6855/hw2.0/board 2.bin"

--------------------------------------------------------------------------

Driver: btintel - Intel Bluetooth USB devices

File: intel/ibt-0040-0041.sfi

--------------------------------------------------------------------------

Driver: mix-drv - a PCI driver that also binds an ACPI device

File: mix/whence.bin

--------------------------------------------------------------------------

Driver: mlxsw_spectrum - Mellanox Spectrum switch

File: mellanox/mlxsw.mfa2

--------------------------------------------------------------------------

Driver: Qualcomm ASoC tplg Firmware

File: qcom/tplg.bin

--------------------------------------------------------------------------
EOF
fwlib_run fw_whence "$fwroot"
is "firmware: WHENCE paths under their drivers (quotes, links, dashes)" \
	"$(printf 'Qualcomm\tqcom/tplg.bin')" "$(printf 'ath11k\tath11k/WCN6855/hw2.0/amss.bin')" \
	"$(printf 'ath11k\tath11k/WCN6855/hw2.0/board 2.bin')" "$(printf 'btintel\tintel/ibt-0040-0041.sfi')" \
	"$(printf 'iwlwifi\tiwlwifi-alias.ucode')" "$(printf 'iwlwifi\tiwlwifi-ty-a0-gf-a0-89.ucode')" \
	"$(printf 'mix_drv\tmix/whence.bin')" "$(printf 'mlxsw_spectrum\tmellanox/mlxsw.mfa2')"
fwlib_run fw_users "$fwroot" 6.2.0_1
case $out in
*"$(printf 'ath11k\tath11k_pci')"*"$(printf 'btintel\tbtusb')"*"$(printf 'iwlwifi\tiwlmvm')"*) ok ;;
*) bad "firmware: fw_users misses a user: $out" ;;
esac
fwprune_run -n
is "firmware-prune -n: WHENCE attribution" "firmware-prune: would prune 5 files (0.0 MiB), kept 6"
fwprune_run
is "firmware-prune: WHENCE attribution" "firmware-prune: pruned 5 files (0.0 MiB), kept 6"
gone=
for f in iwlwifi-ty-a0-gf-a0-89.ucode iwlwifi-alias.ucode iwlwifi-unlisted.ucode ath11k; do
	[ ! -e "$fwd/$f" ] && [ ! -L "$fwd/$f" ] || gone="$gone $f"
done
if [ -z "$gone" ]; then ok; else bad "firmware-prune: undeclared absent-PCI firmware (links, core+pci pair) still there:$gone"; fi
kept=
for f in intel/ibt-0040-0041.sfi mix/declared.bin mix/whence.bin mellanox/mlxsw.mfa2 qcom/tplg.bin \
	amd-ucode/microcode.bin; do
	[ -e "$fwd/$f" ] || kept="$kept $f"
done
if [ -z "$kept" ]; then ok; else bad "firmware-prune: kept firmware (USB helper, ACPI, present, no module) is missing:$kept"; fi

# The Wi-Fi card appears: its undeclared firmware would come back.
mkdir -p "$fwsys/bus/pci/devices/0000:00:14.3"
echo pci:v00008086d00002725sv00008086sd00000024bc02sc80i00 >"$fwsys/bus/pci/devices/0000:00:14.3/modalias"
fwprune_run -n
is "firmware-prune -n: a present device keeps its WHENCE firmware" \
	"firmware-prune: would restore 3 files pruned before (reinstalls the linux-firmware packages)" \
	"firmware-prune: would prune 0 files (0.0 MiB), kept 6"

mkdir -p "$tmp/plan2"
fwlib_run fw_prune_plan "$fwroot" "$tmp/plan2"
is "fw_prune_plan: after a hardware change, succeeds"
is_list "fw_prune_plan: pruned files wanted again are restored" "$tmp/plan2/restore" \
	iwlwifi-alias.ucode iwlwifi-ty-a0-gf-a0-89.ucode iwlwifi-unlisted.ucode
if [ ! -s "$tmp/plan2/delete" ]; then ok; else bad "fw_prune_plan: nothing is deleted after a hardware change"; fi
fwlib_run fw_prune_plan "$tmp/no-such-root" "$tmp/plan2"
if [ "$status" -ne 0 ]; then ok; else bad "fw_prune_plan: a root with no kernel modules must fail"; fi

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
if [ "$status" -eq 0 ] && ! printf '%s\n' "$out" | grep -q '^image'; then ok; else bad "boxes_conf: default sets no image: $out $err"; fi
run boxes_conf -- none ''
case $out in *'
image = none') ok ;; *) bad "boxes_conf: none sets image = none: $out" ;; esac
run boxes_conf -- maybe ''
refused "boxes_conf: an unknown choice is refused" 'bad boxes choice'

store=/usr/lib/containers/storage
sc=$tmp/storage.conf
rm -f "$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: a missing file is created" "$sc" '[storage]' 'driver = "overlay"' '' '[storage.options]' \
	"additionalimagestores = [\"$store\"]"
printf '%s\n' '[storage]' 'driver = "overlay"' '[storage.options]' '# additionalimagestores = [' '# ]' 'pull_options = {}' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: added under [storage.options], comments kept" "$sc" '[storage]' 'driver = "overlay"' \
	'[storage.options]' "additionalimagestores = [\"$store\"]" '# additionalimagestores = [' '# ]' 'pull_options = {}'
printf '%s\n' '[storage]' '[storage.options]' 'additionalimagestores = [' '  "/old",' ']' 'size = ""' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: an old multi-line list is replaced" "$sc" '[storage]' '[storage.options]' \
	"additionalimagestores = [\"$store\"]" 'size = ""'
printf '%s\n' '[storage]' 'driver = "btrfs"' >"$sc"
run storage_conf_store -- "$sc" "$store"
same "storage.conf: a missing section is added" "$sc" '[storage]' 'driver = "btrfs"' '' '[storage.options]' \
	"additionalimagestores = [\"$store\"]"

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
out=$("$SH" "$root/../system/boxes/install.sh" --prefix /usr/local --destdir "$bx" 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ -x "$bx/usr/local/bin/boxes" ] &&
	[ -f "$bx/usr/local/share/boxes/templates/cli.box" ] &&
	[ -x "$bx/usr/local/share/boxes/helpers/vm" ] && [ -d "$bx/etc/boxes/templates" ]; then
	ok
else
	bad "boxes install.sh: $out"
fi
rm -rf "$bx"

# ── void-dotfiles checks a bare repository out over the home folder ──

df=$(mktemp -d)
if command -v git >/dev/null 2>&1; then
	vd="$root/../system/files/usr/bin/void-dotfiles"
	gitq() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
	r=$df/repo
	h=$df/home
	mkdir -p "$r/.config/fish" "$r/.config/helix" "$r/.local/bin" "$h/.config/fish" "$h/.config/mango" "$h/.local"
	echo new >"$r/.config/fish/config.fish"
	echo h >"$r/.config/helix/config.toml"
	echo b >"$r/.local/bin/hello"
	gitq init "$r" && gitq -C "$r" add -A && gitq -C "$r" commit -m one
	echo old >"$h/.config/fish/config.fish"
	echo mine >"$h/.config/mango/config.conf"
	echo file >"$h/.config/helix"
	echo taken >"$h/.config/helix.bak"
	echo notdir >"$h/.local/bin"
	status=0
	out=$(HOME=$h "$SH" "$vd" "$r" 2>&1) || status=$?
	dot() { git --git-dir="$h/.config/dotfiles.git" --work-tree="$h" "$@"; }
	if [ "$status" -eq 0 ] && [ "$(cat "$h/.config/fish/config.fish")" = new ] &&
		[ "$(cat "$h/.config/fish/config.fish.bak")" = old ] && [ "$(cat "$h/.config/helix.bak.1")" = file ] &&
		[ "$(cat "$h/.config/helix/config.toml")" = h ] && [ "$(cat "$h/.config/mango/config.conf")" = mine ] &&
		[ "$(cat "$h/.local/bin/hello")" = b ] && [ "$(cat "$h/.local/bin.bak")" = notdir ] &&
		[ ! -e "$h/.git" ] && [ -z "$(dot status --porcelain)" ] &&
		[ "$(dot config status.showUntrackedFiles)" = no ] &&
		[ "$(dot rev-parse --abbrev-ref '@{u}')" = origin/main ]; then
		ok
	else
		bad "void-dotfiles: bare checkout over the home: $out"
	fi
	status=0
	out=$(HOME=$h "$SH" "$vd" "$r" 2>&1) || status=$?
	if [ "$status" -ne 0 ]; then ok; else bad "void-dotfiles: a second run did not refuse"; fi
	rm -rf "$h/.config/dotfiles.git"
	status=0
	out=$(HOME=$h "$SH" "$vd" "$df/nothing" 2>&1) || status=$?
	if [ "$status" -ne 0 ] && [ ! -e "$h/.config/dotfiles.git" ]; then ok; else bad "void-dotfiles: a bad url left a repository: $out"; fi
else
	echo "(git missing: void-dotfiles not tested)"
fi
rm -rf "$df"

# ── /etc/profile.d/void-user-bin.sh puts ~/.local/bin after the system folders ──

pf="$root/../system/files/etc/profile.d/void-user-bin.sh"
# shellcheck disable=SC2016 # $1 and $PATH expand in the child shell
out=$(HOME=/home/u PATH=/usr/bin:/bin "$SH" -uc '. "$1"; . "$1"; echo "$PATH"' sh "$pf" 2>&1)
if [ "$out" = /usr/bin:/bin:/home/u/.local/bin ]; then ok; else bad "profile.d PATH: $out"; fi

# ── system/sync.list names every file under system/files once, and only those ──

sys=$root/../system
listed=$(sed 's/#.*//' "$sys/sync.list" | awk 'NF { print $2 }' | sort)
present=$(cd "$sys/files" && find . -type f | sed 's|^\./||' | sort)
if [ "$listed" = "$present" ] && [ -z "$(printf '%s\n' "$listed" | uniq -d)" ]; then ok; else
	bad "sync.list does not match system/files: $(printf '%s\n' "$listed" | diff - "$(printf '%s\n' "$present" >"$tmp/present"; echo "$tmp/present")" | grep '^[<>]' | tr '\n' ' ')"
fi
bad_parts=$(sed 's/#.*//' "$sys/sync.list" | awk 'NF && $1 !~ /^(session|path|dotfiles|chooser|automount|zram|repository|fonts|fixes|skip)$/ { print $1 }')
if [ -z "$bad_parts" ]; then ok; else bad "sync.list: unknown parts: $bad_parts"; fi

echo "$SH: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
