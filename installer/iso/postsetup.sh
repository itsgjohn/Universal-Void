#!/bin/sh
# postsetup.sh: void-mklive runs this on the finished live system just before
# packing it (mklive.sh -x), with the live root as $1. guest-build.sh sets:
#   VOID_REPO_DIR  the package repository it built
#   VOID_KEYS_DIR  the signing keys it trusted while downloading
set -eu

rootfs=${1:?usage: postsetup.sh <rootfs>}
repo=${VOID_REPO_DIR:?VOID_REPO_DIR is not set}
keys=${VOID_KEYS_DIR:?VOID_KEYS_DIR is not set}

# mklive keeps the live root at <image>/rootfs, and <image> becomes the ISO.
[ "${rootfs##*/}" = rootfs ] || {
	echo "postsetup: $rootfs is not mklive's <image>/rootfs" >&2
	exit 1
}
image=$(dirname -- "$rootfs")

# The repository goes on the ISO itself, beside the squashfs, so the live
# system sees it at /run/initramfs/live/void/repo. Hard links: same disk, no
# copy, and the download cache stays for the next build.
[ -e "$repo/x86_64-repodata" ] || {
	echo "postsetup: no repository index in $repo" >&2
	exit 1
}
mkdir -p "$image/void"
rm -rf "$image/void/repo"
cp -al "$repo" "$image/void/repo"
echo "postsetup: repository: $(find "$image/void/repo" -name '*.xbps' | wc -l) packages"

[ -s "$image/void/repo/firmware-manifest.tsv" ] || {
	echo "postsetup: no firmware manifest in $repo" >&2
	exit 1
}

# Every key the download trusted (Void's and the Universal repository's), so
# xbps on the live system accepts the packages' signatures.
mkdir -p "$rootfs/var/db/xbps/keys"
cp "$keys"/*.plist "$rootfs/var/db/xbps/keys/"

# The installer's start command and programs.
chmod 0755 "$rootfs/usr/bin/void-live-installer" \
	"$rootfs/usr/lib/void-installer/void-installer" \
	"$rootfs/usr/lib/void-installer/backend/void-install-backend" \
	"$rootfs"/usr/lib/void-installer/backend/hooks/*.sh

# The live firmware loader (void-live-firmware) uses the installed system's
# firmware library: copied from the packed system files, so there is one
# source. Its one-shot service is enabled here, as mklive -S looks for
# services before it copies the overlay in.
setup=$rootfs/usr/lib/void-installer/backend/setup/files
mkdir -p "$rootfs/usr/lib/void"
cp "$setup/usr/lib/void/firmware.sh" "$rootfs/usr/lib/void/firmware.sh"
chmod 0644 "$rootfs/usr/lib/void/firmware.sh"
chmod 0755 "$rootfs/usr/bin/void-live-firmware" "$rootfs/etc/sv/live-firmware/run"
ln -sfn /etc/sv/live-firmware "$rootfs/etc/runit/runsvdir/default/live-firmware"
