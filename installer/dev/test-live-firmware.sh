#!/bin/sh
# Tests iso/overlay/usr/bin/void-live-firmware, the live USB's firmware
# loader, on a fake sysfs, kernel, firmware tree and repository (real .xbps
# files made with tar and zstd): only network and Bluetooth modules count,
# only missing files are unpacked, names are looked up in the manifest (with
# prefixes, chip directories and links), modules are reloaded with the
# modules that use them, and a failed unload falls back to a rebind.
# Scratch files only.
#   sh dev/test-live-firmware.sh          uses sh
#   SH=dash sh dev/test-live-firmware.sh  uses another shell
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SH=${SH:-sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

passed=0
failed=0
ok() { passed=$((passed + 1)); }
bad() {
	failed=$((failed + 1))
	echo "FAIL: $1"
}

script=$root/iso/overlay/usr/bin/void-live-firmware
fwlib=$root/../system/files/usr/lib/void/firmware.sh
live=$tmp/live
sys=$tmp/sys
repo=$tmp/repo
kmod=$live/usr/lib/modules/6.1.0_1
fwd=$live/usr/lib/firmware
mkdir -p "$kmod" "$fwd/mediatek" "$repo" "$sys/module/iwlwifi/holders" "$sys/module/iwlmvm/holders" \
	"$sys/bus/pci/drivers/iwlwifi" "$sys/bus/pci/devices/0000:00:02.0" "$sys/bus/pci/devices/0000:00:14.3" \
	"$sys/bus/usb/devices/1-1:1.0" "$sys/bus/usb/devices/1-2:1.0"
: >"$sys/module/iwlwifi/holders/iwlmvm"
ln -s ../../../../module/iwlwifi "$sys/bus/pci/drivers/iwlwifi/module"
ln -s ../../drivers/iwlwifi "$sys/bus/pci/devices/0000:00:14.3/driver"
echo pci:v00001002d00007340sv00001002sd00000001bc03sc00i00 >"$sys/bus/pci/devices/0000:00:02.0/modalias"
echo pci:v00008086d000051F0sv00008086sd00000094bc02sc80i00 >"$sys/bus/pci/devices/0000:00:14.3/modalias"
echo usb:v0E8Dp7601d0000dc00dsc00dp00icFFiscFFipFFin00 >"$sys/bus/usb/devices/1-1:1.0/modalias"
echo usb:v8087p0026d0002dcE0dsc01dp01icE0isc01ip01in00 >"$sys/bus/usb/devices/1-2:1.0/modalias"

cat >"$kmod/modules.alias" <<'EOF'
alias pci:v00001002d00007340sv*sd*bc*sc*i* amdgpu
alias pci:v00008086d000051F0sv*sd*bc*sc*i* iwlwifi
alias pci:v000017CBd00001103sv*sd*bc*sc*i* ath11k_pci
alias usb:v0E8Dp7601d*dc*dsc*dp*ic*isc*ip*in* mt7601u
alias usb:v*p*d*dcE0dsc01dp01ic*isc*ip*in* btusb
EOF
cat >"$kmod/modules.dep" <<'EOF'
kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko.zst:
kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko.zst:
kernel/drivers/net/wireless/intel/iwlwifi/mvm/iwlmvm.ko.zst: kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko.zst
kernel/drivers/net/wireless/ath/ath11k/ath11k_pci.ko.zst:
kernel/drivers/net/wireless/mediatek/mt7601u/mt7601u.ko.zst:
kernel/drivers/bluetooth/btusb.ko.zst: kernel/drivers/bluetooth/btintel.ko.zst kernel/lib/crc.ko.zst
kernel/drivers/bluetooth/btintel.ko.zst:
EOF
# modinfo stub: modinfo -b ROOT -k VER -F firmware MODULE... reads $FWDB.
cat >"$tmp/modinfo" <<'EOF'
#!/bin/sh
shift 6
for m; do awk -v m="$m" '$1 == m { print $2 }' "$FWDB"; done
EOF
cat >"$tmp/fwdb" <<'EOF'
amdgpu amdgpu/navi10_sos.bin
iwlwifi iwlwifi-so-a0-gf-a0-89.ucode
mt7601u mediatek/mt7601u.bin
btintel intel/ibt-0040-*.sfi
crc crc/never.bin
EOF
# modprobe stub: logs its arguments; fails "-r" of the module in $FAIL_RM.
cat >"$tmp/modprobe" <<'EOF'
#!/bin/sh
echo "$*" >>"$MPLOG"
[ "$1" = -r ] && [ "$2" = "${FAIL_RM:-}" ] && exit 1
exit 0
EOF
chmod +x "$tmp/modinfo" "$tmp/modprobe"
echo present >"$fwd/mediatek/mt7601u.bin.zst"

# The repository: two packages, and the manifest guest-build.sh would write
# (xbps-query gives absolute link targets).
mkpkg() {
	pkg=$1
	shift
	rm -rf "$tmp/pkg" && mkdir -p "$tmp/pkg/usr/lib/firmware"
	echo props >"$tmp/pkg/props.plist"
	for e; do
		p=${e%%=*}
		mkdir -p "$(dirname "$tmp/pkg/usr/lib/firmware/$p")"
		case $e in
		*=*) ln -s "${e#*=}" "$tmp/pkg/usr/lib/firmware/$p" ;;
		*) echo "$p" >"$tmp/pkg/usr/lib/firmware/$p" ;;
		esac
		t=
		case $e in *=*) t=/usr/lib/firmware/$(dirname "$p")/${e#*=} ;; esac
		t=$(echo "$t" | sed -e 's|/\./|/|g' -e 's|^/usr/lib/firmware/\.\./|/usr/lib/firmware/|')
		printf '%s\t%s\t%s\n' "$p" "$pkg" "$t" >>"$repo/firmware-manifest.tsv"
	done
	(cd "$tmp/pkg" && tar -c ./props.plist ./usr) | zstd -q -o "$repo/$pkg"
}
mkpkg linux-firmware-network-1_1.x86_64.xbps \
	intel/iwlwifi/iwlwifi-so-a0-gf-a0-86.ucode.zst intel/iwlwifi/iwlwifi-so-a0-gf-a0.pnvm.zst \
	intel/iwlwifi/iwlwifi-cc-a0-77.ucode.zst \
	iwlwifi-so-a0-gf-a0-86.ucode.zst=intel/iwlwifi/iwlwifi-so-a0-gf-a0-86.ucode.zst \
	iwlwifi-so-a0-gf-a0.pnvm.zst=intel/iwlwifi/iwlwifi-so-a0-gf-a0.pnvm.zst \
	iwlwifi-cc-a0-77.ucode.zst=intel/iwlwifi/iwlwifi-cc-a0-77.ucode.zst \
	mediatek/mt7601u.bin.zst intel/ibt-0040-0041.sfi.zst intel/ibt-0041-0041.sfi.zst \
	ath11k/WCN6855/hw2.0/amss.bin.zst ath11k/WCN6855/hw2.0/board-2.bin.zst ath11k/QCA6390/hw2.0/m3.bin.zst
mkpkg linux-firmware-amd-1_1.x86_64.xbps amdgpu/navi10_sos.bin.zst

# lf [VAR=value]... [-- argument...]: runs the loader. Sets $out, $status.
lf() {
	status=0
	out=$(
		seen=0
		for a; do
			shift
			if [ "$seen" = 0 ] && [ "$a" = -- ]; then
				seen=1
				set -- "$@" "$SH" "$script"
			else
				set -- "$@" "$a"
			fi
		done
		[ "$seen" = 1 ] || set -- "$@" "$SH" "$script"
		exec env FW_LIB="$fwlib" FW_LIVE_REPO="$repo" FW_LIVE_ROOT="$live" FW_LIVE_KVER=6.1.0_1 \
			FW_LIVE_LOCK="$tmp/lock" FW_SYSFS="$sys" FW_MODINFO="$tmp/modinfo" FWDB="$tmp/fwdb" \
			FW_MODPROBE="$tmp/modprobe" MPLOG="$tmp/mp.log" "$@" 2>&1
	) || status=$?
}
fwlist() { (cd "$fwd" && find . | sort); }
has() { [ -e "$fwd/$1" ] || [ -L "$fwd/$1" ]; }

# A dry run: lists exactly the missing network/Bluetooth files, changes nothing.
before=$(fwlist)
: >"$tmp/mp.log"
lf -- -n
want="live-firmware: would unpack 5 files:
intel/ibt-0040-0041.sfi.zst
intel/iwlwifi/iwlwifi-so-a0-gf-a0-86.ucode.zst
intel/iwlwifi/iwlwifi-so-a0-gf-a0.pnvm.zst
iwlwifi-so-a0-gf-a0-86.ucode.zst
iwlwifi-so-a0-gf-a0.pnvm.zst
live-firmware: would reload: btusb iwlwifi "
if [ "$status" -eq 0 ] && [ "$out" = "$want" ]; then ok; else bad "dry run (status $status): $out"; fi
if [ "$(fwlist)" = "$before" ] && [ ! -s "$tmp/mp.log" ]; then ok; else bad "the dry run changed something"; fi

# The real run: unpacks them (links as links), reloads iwlmvm before iwlwifi.
lf
case $out in
"live-firmware: unpacked 5 files, reloaded: btusb iwlwifi in "*" s") ok ;;
*) bad "the summary (status $status): $out" ;;
esac
miss=
for f in intel/ibt-0040-0041.sfi.zst intel/iwlwifi/iwlwifi-so-a0-gf-a0-86.ucode.zst \
	intel/iwlwifi/iwlwifi-so-a0-gf-a0.pnvm.zst iwlwifi-so-a0-gf-a0-86.ucode.zst iwlwifi-so-a0-gf-a0.pnvm.zst; do
	has "$f" || miss="$miss $f"
done
[ -L "$fwd/iwlwifi-so-a0-gf-a0-86.ucode.zst" ] || miss="$miss (not a link)"
[ "$(cat "$fwd/iwlwifi-so-a0-gf-a0-86.ucode.zst")" = intel/iwlwifi/iwlwifi-so-a0-gf-a0-86.ucode.zst ] ||
	miss="$miss (link content)"
if [ -z "$miss" ]; then ok; else bad "files not unpacked:$miss"; fi
extra=
for f in amdgpu intel/iwlwifi/iwlwifi-cc-a0-77.ucode.zst intel/ibt-0041-0041.sfi.zst ath11k crc props.plist; do
	if has "$f" || [ -e "$live/$f" ]; then extra="$extra $f"; fi
done
if [ -z "$extra" ]; then ok; else bad "unpacked what is not needed (graphics, other chips, absent devices):$extra"; fi
if [ "$(cat "$fwd/mediatek/mt7601u.bin.zst")" = present ]; then ok; else bad "a present file was overwritten"; fi
want="btusb
-r iwlmvm
-r iwlwifi
iwlwifi
iwlmvm"
if [ "$(cat "$tmp/mp.log")" = "$want" ]; then ok; else bad "the reloads: $(cat "$tmp/mp.log")"; fi

# Again: nothing missing, nothing reloaded.
: >"$tmp/mp.log"
lf
case $out in
"live-firmware: nothing missing (3 network modules checked) in "*" s") ok ;;
*) bad "a second run (status $status): $out" ;;
esac
if [ ! -s "$tmp/mp.log" ]; then ok; else bad "a second run reloaded: $(cat "$tmp/mp.log")"; fi

# A name on the command line: looked up in the manifest, with its chip
# directory (board-2.bin), not the other chips of ath11k/.
lf -- ath11k/WCN6855/hw2.0/amss.bin
if [ "$status" -eq 0 ] && has ath11k/WCN6855/hw2.0/amss.bin.zst && has ath11k/WCN6855/hw2.0/board-2.bin.zst &&
	! has ath11k/QCA6390; then
	ok
else
	bad "a named file (status $status): $out"
fi

# An unload that fails: the device is rebound instead.
rm -rf "$fwd/intel/iwlwifi" "$fwd"/iwlwifi-*
: >"$tmp/mp.log"
lf FAIL_RM=iwlwifi
case $out in
*"could not unload iwlwifi; rebinding"*"unpacked 4 files, reloaded: iwlwifi "*) ok ;;
*) bad "the rebind fallback (status $status): $out" ;;
esac
if [ "$(cat "$sys/bus/pci/drivers/iwlwifi/unbind" 2>/dev/null)" = 0000:00:14.3 ] &&
	[ "$(cat "$sys/bus/pci/drivers/iwlwifi/bind" 2>/dev/null)" = 0000:00:14.3 ] &&
	[ "$(cat "$tmp/mp.log")" = "$(printf '%s\n' '-r iwlmvm' '-r iwlwifi' iwlmvm)" ]; then
	ok
else
	bad "the rebind: $(cat "$tmp/mp.log")"
fi

# Failures never stop the boot: no manifest, no library, a broken package.
lf FW_LIVE_MANIFEST="$tmp/none"
if [ "$status" -eq 0 ] && [ "$out" = "live-firmware: no firmware manifest at $tmp/none; nothing done" ]; then
	ok
else
	bad "no manifest (status $status): $out"
fi
lf FW_LIB="$tmp/none"
if [ "$status" -eq 0 ]; then ok; else bad "no library (status $status): $out"; fi
rm -rf "$fwd/intel" "$fwd"/iwlwifi-*
echo broken >"$repo/linux-firmware-network-1_1.x86_64.xbps"
lf
case $status:$out in
"0:"*"could not unpack from linux-firmware-network-1_1.x86_64.xbps"*) ok ;;
*) bad "a broken package (status $status): $out" ;;
esac

echo "$SH: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
