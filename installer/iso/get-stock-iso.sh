#!/bin/sh
# get-stock-iso.sh: downloads Void's newest official live ISO (x86_64, glibc,
# "base") into build/cache/ and checks its SHA-256 against Void's list. When
# the file is already there, it is only checked again. build-iso.py boots it
# as the helper system that builds our ISO.
#
#   sh installer/iso/get-stock-iso.sh
#
# VOID_MIRROR picks another mirror (default: Void's main one), VOID_BUILD_DIR
# another build folder (default: build/ beside installer/).
set -eu

mirror=${VOID_MIRROR:-https://repo-default.voidlinux.org}
url=$mirror/live/current
installer=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
build=${VOID_BUILD_DIR:-$(dirname -- "$installer")/build}
cache=$build/cache
mkdir -p "$cache"

curl -fsSL --retry 3 -o "$cache/sha256sum.txt" "$url/sha256sum.txt"
# Lines read: SHA256 (void-live-x86_64-20250202-base.iso) = <hash>
line=$(grep -E '^SHA256 \(void-live-x86_64-[0-9]+-base\.iso\) = [0-9a-f]{64}$' "$cache/sha256sum.txt" | sort | tail -n 1)
[ -n "$line" ] || {
	echo "get-stock-iso: no x86_64 base ISO listed at $url" >&2
	exit 1
}
name=${line#SHA256 (}
name=${name%%)*}
sum=${line##* }
iso=$cache/$name

check() {
	echo "$sum  $iso" | sha256sum -c --status -
}

if [ -f "$iso" ] && check; then
	echo "get-stock-iso: $name is here and checks out"
	exit 0
fi
echo "get-stock-iso: downloading $name"
curl -fL --retry 3 -o "$iso.part" "$url/$name"
mv "$iso.part" "$iso"
check || {
	echo "get-stock-iso: $name failed its SHA-256 check; deleted" >&2
	rm -f "$iso"
	exit 1
}
# Older stock ISOs are no longer needed.
for old in "$cache"/void-live-x86_64-*-base.iso; do
	[ "$old" = "$iso" ] || rm -f "$old"
done
echo "get-stock-iso: $name ok"
