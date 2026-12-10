#!/bin/sh
# guest-build.sh: builds the installer ISO inside the helper VM, which runs
# Void's own live ISO, as root. build-iso.py unpacks its input tar at /in:
#
#   /in/void-installer            the installer program
#   /in/backend/  /in/system/     the backend and the installed system's files
#   /in/LICENSE /in/NOTICE /in/licenses/
#   /in/iso/                      this script, postsetup.sh, live-packages.txt,
#                                 overlay/
#   /in/void-mklive/              the newest void-mklive
#
# and attaches two disks, found by their serial: "voidwork" (the download
# cache and mklive's build; kept between builds with --keep) and "voidout"
# (the finished ISO is written onto it). The last line it prints is
# "@@ISO_OK <bytes>" or "@@ISO_FAIL <why>".
set -eu

in=/in
work=/w
main=https://repo-default.voidlinux.org/current

say() { echo "[guest] $*"; }
fail() {
	echo "@@ISO_FAIL $*"
	exit 1
}
# disk <serial>: the device of the virtio disk with that serial.
disk() {
	d=/dev/disk/by-id/virtio-$1
	[ -b "$d" ] || fail "no disk with serial $1"
	readlink -f "$d"
}
# words <file>: the names in a package list, "#" comments dropped.
words() {
	sed 's/#.*//' "$1" | tr -s ' \t' '\n' | sed '/^$/d'
}

# 1. The network (xbps syncing Void's index proves it).
n=0
until xbps-install -S -R "$main" >/dev/null 2>&1; do
	n=$((n + 1))
	[ "$n" -lt 60 ] || fail "no network"
	sleep 2
done
say "network up"

# 2. The work disk.
wd=$(disk voidwork)
blkid "$wd" >/dev/null 2>&1 || mkfs.ext4 -q -L voidwork "$wd"
mkdir -p "$work"
mount -o discard "$wd" "$work"

# 3. The repositories: Void's, plus every repository= line of the installed
# system's xbps.d (the Universal repository, for Noctalia).
repos="--repository=$main"
for f in "$in"/system/files/etc/xbps.d/*.conf; do
	[ -f "$f" ] || continue
	# shellcheck disable=SC2013 # one URL per line, no spaces
	for r in $(sed -n 's/^[[:space:]]*repository=//p' "$f"); do
		repos="$repos --repository=$r"
	done
done
say "repositories: $repos"

# 4. Every package the installed system can need: the system's list, with all
# their dependencies. Downloading into an
# empty root makes xbps resolve the whole tree. Finished files stay in the
# cache, so a retry only fetches what is missing.
pkgs=$(words "$in/system/packages.txt" | tr '\n' ' ')
repo=$work/repo
resolve=$work/resolve
mkdir -p "$repo"
rm -rf "$resolve"
n=0
# shellcheck disable=SC2086 # word lists, split on purpose
until yes | XBPS_ARCH=x86_64 timeout 3600 xbps-install -S -y -D -r "$resolve" -c "$repo" \
	$repos base-system $pkgs; do
	n=$((n + 1))
	[ "$n" -lt 8 ] || fail "the downloads failed 8 times"
	say "download stalled or failed, retry $n of 7"
	sleep 5
done

# 5. Turn the downloads into a repository; drop versions an earlier build left.
(cd "$repo" && xbps-rindex -a ./*.xbps >/dev/null && xbps-rindex -r . >/dev/null) ||
	fail "could not index the repository"
say "repository: $(find "$repo" -name '*.xbps' | wc -l) packages, $(du -sh "$repo" | cut -f1)"

# 5b. The firmware manifest: which package holds each firmware file, so the
# live system (void-live-firmware) can unpack single files without reading
# whole packages to search them. One line per file or link, tab-separated:
# path under /usr/lib/firmware, package file, link target ("" for a file).
# xbps-query reads each package's file list (files.plist, at its very start).
man=$repo/firmware-manifest.tsv
: >"$man.new"
for f in "$repo"/linux-firmware*.xbps; do
	[ -f "$f" ] || continue
	b=${f##*/}
	XBPS_ARCH=x86_64 xbps-query -i --repository="$repo" -R -f "${b%.*.xbps}" >"$work/files" ||
		fail "could not list the files of $b"
	awk -v pkg="$b" -v OFS='\t' '
	substr($0, 1, 18) != "/usr/lib/firmware/" { next }
	{
		p = substr($0, 19); t = ""
		if ((i = index(p, " -> ")) > 0) { t = substr(p, i + 4); p = substr(p, 1, i - 1) }
		print p, pkg, t
	}' "$work/files" >>"$man.new"
done
rm -f "$work/files"
[ -s "$man.new" ] || fail "no linux-firmware package in the repository"
sort -u "$man.new" >"$man" && rm -f "$man.new"
say "firmware manifest: $(wc -l <"$man") files"

# 6. What goes into the live system: the installer under
# /usr/lib/void-installer (its backend carries the system's files as setup/),
# plus the overlay (tty1 starts the installer).
inc=$work/include
lib=$inc/usr/lib/void-installer
rm -rf "$inc"
mkdir -p "$lib"
cp -R "$in/iso/overlay/." "$inc/"
cp "$in/void-installer" "$lib/"
cp -R "$in/backend" "$lib/backend"
cp -R "$in/system" "$lib/backend/setup"
cp -R "$in/LICENSE" "$in/NOTICE" "$in/licenses" "$lib/"
chmod -R u=rwX,go=rX "$inc"

# 7. The live ISO. mklive must run from its own folder, and builds there.
mk=$work/void-mklive
rm -rf "$mk" "$work/void-installer.iso"
cp -R "$in/void-mklive" "$mk"
cp "$in/iso/postsetup.sh" "$work/postsetup.sh"
chmod 0755 "$work/postsetup.sh"
live=$(words "$in/iso/live-packages.txt" | tr '\n' ' ')
# linux-base pulls in the linux-firmware packages; the live system keeps them
# out (they are in the repository, see void-live-firmware).
nofw="linux-firmware linux-firmware-amd linux-firmware-broadcom linux-firmware-intel"
nofw="$nofw linux-firmware-network linux-firmware-nvidia linux-firmware-qualcomm linux-firmware-dvb"
say "running mklive"
(
	cd "$mk"
	VOID_REPO_DIR=$repo VOID_KEYS_DIR=$resolve/var/db/xbps/keys \
		./mklive.sh -a x86_64 -p "$live" -g "$nofw" -I "$inc" -x "$work/postsetup.sh" \
		-S "dbus NetworkManager" -T "Void installer" -o "$work/void-installer.iso"
) || fail "mklive failed"

# 8. Hand the ISO to the host, then free the work disk for the next build.
size=$(wc -c <"$work/void-installer.iso")
dd if="$work/void-installer.iso" of="$(disk voidout)" bs=4M conv=fsync 2>/dev/null ||
	fail "could not write the ISO out"
rm -rf "$work/void-installer.iso" "$inc" "$resolve" "$mk"
fstrim "$work" 2>/dev/null || true
sync
echo "@@ISO_OK $size"
