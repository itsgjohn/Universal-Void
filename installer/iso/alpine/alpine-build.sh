#!/bin/sh
# alpine-build.sh <build dir>: the part of the ISO build that runs inside an
# alpine:3.25 container, as root, from the repository root (build-iso.sh
# starts it). It uses Alpine's own image tool, mkimage.sh from aports, with
# the profile in mkimg.universal.sh. build-iso.sh has already put the payload
# (installer, backend, system files) in <build dir>/payload. Writes
# <build dir>/universal-installer.iso, owned by HOST_UID:HOST_GID when set.
set -eu

build=${1:?usage: alpine-build.sh <build dir>}
here=installer/iso
release=3.25
mirror=${ALPINE_MIRROR:-https://dl-cdn.alpinelinux.org/alpine}

say() { echo "alpine-build: $*"; }
die() {
	echo "alpine-build: $*" >&2
	exit 1
}
# words <file>: the names in a package list, "#" comments dropped.
words() {
	sed 's/#.*//' "$1" | tr -s ' \t' '\n' | sed '/^$/d'
}

[ -f "$here/live-packages.txt" ] || die "run it from the repository root"
payload=$build/payload
setup=$payload/universal/backend/setup
[ -x "$payload/universal/void-installer" ] || die "no installer in $payload (run build-iso.sh)"
[ -f "$setup/packages.txt" ] || die "no system files in $setup"

say "installing the build tools"
apk add --no-cache --quiet abuild alpine-conf apk-tools busybox fakeroot syslinux \
	xorriso squashfs-tools mtools grub grub-efi git musl-locales openssl

# A signing key for the ISO's repository and its kernel modules. Its public
# half goes into the ISO's initramfs, so the live system trusts the
# repository, and from there into every installed system.
# We are root already: SUDO is empty (else it calls doas, which is not here).
say "making a signing key"
SUDO='' USER=${USER:-root} PACKAGER=${PACKAGER:-Universal ISO <iso@localhost>} \
	abuild-keygen -a -i -n || die "abuild-keygen failed"

say "getting Alpine's image scripts (aports $release-stable)"
aports=$build/aports
rm -rf "$aports"
git clone --quiet --depth 1 --branch "$release-stable" --filter=blob:none --sparse \
	https://github.com/alpinelinux/aports.git "$aports"
git -C "$aports" sparse-checkout set scripts
mkdir -p "$HOME/.mkimage"
cp "$here/alpine/mkimg.universal.sh" "$here/alpine/genapkovl-universal.sh" "$HOME/.mkimage/"

# The locales the live system lists: every UTF-8 locale musl-locales has.
locales=$build/SUPPORTED
: >"$locales"
for f in /usr/share/i18n/locales/musl/*; do
	n=${f##*/}
	case $n in
	*.UTF-8) echo "$n UTF-8" >>"$locales" ;;
	esac
done
[ -s "$locales" ] || die "musl-locales lists no locales"
say "locales: $(wc -l <"$locales")"

# The ISO's repository holds the installed system's packages (testing ones
# are named NAME@testing there; the tag is dropped here) and the live
# system's. mkimage adds every dependency.
UNIVERSAL_WORLD=$(words "$here/live-packages.txt" | tr '\n' ' ')
UNIVERSAL_APKS="$UNIVERSAL_WORLD $(words "$setup/packages.txt" | sed 's/@testing$//' | tr '\n' ' ')"
UNIVERSAL_PAYLOAD=$(CDPATH='' cd -- "$payload" && pwd)
UNIVERSAL_LIVE=$(CDPATH='' cd -- "$here/live" && pwd)
UNIVERSAL_LOCALES=$(CDPATH='' cd -- "$build" && pwd)/SUPPORTED
export UNIVERSAL_WORLD UNIVERSAL_APKS UNIVERSAL_PAYLOAD UNIVERSAL_LIVE UNIVERSAL_LOCALES

work=$build/mkimage-work
out=$build/mkimage-out
rm -rf "$work" "$out"
mkdir -p "$work" "$out"
say "running mkimage"
sh "$aports/scripts/mkimage.sh" --tag "$release" --arch x86_64 --profile universal \
	--workdir "$work" --outdir "$out" \
	--repository "$mirror/v$release/main" \
	--repository "$mirror/v$release/community" \
	--repository "$mirror/edge/testing" || die "mkimage failed"

iso=$build/universal-installer.iso
mv "$out/universal-installer.iso" "$iso"
rm -rf "$work" "$out" "$aports" "$locales"
if [ -n "${HOST_UID:-}" ]; then
	chown "$HOST_UID:${HOST_GID:-$HOST_UID}" "$iso"
fi
say "ISO: $iso ($(($(wc -c <"$iso") / 1048576)) MiB)"
