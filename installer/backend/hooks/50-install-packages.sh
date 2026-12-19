#!/bin/sh
# Installs the packages (package_list in lib.sh) into $TARGET with apk, from
# the live medium's repository (VOID_OFFLINE_REPO, a space list of paths or
# URLs; online, Alpine's own repositories may follow). The live system's
# repository list is not used. Then writes the new system's own list:
# Alpine's repositories of the same release.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step install-packages

T=$TARGET
# Package scripts (the kernel's initramfs, groups) run inside the new system
# and need these.
for d in dev proc sys; do
	mkdir -p "$T/$d"
	run mount --rbind "/$d" "$T/$d"
	mount --make-rslave "$T/$d"
done

# The repositories for this install: the medium's, then Alpine's when online
# (a package newer there is taken from there), with testing tagged.
release=$(sed -n 's/^\([0-9]*\.[0-9]*\).*/\1/p' /etc/alpine-release 2>/dev/null)
[ -n "$release" ] || release=3.25
repos=$(mktemp)
set -f
for r in $VOID_OFFLINE_REPO; do
	echo "$r"
done >"$repos"
if [ "${VOID_ONLINE:-0}" = 1 ]; then
	apk_repositories "$release" >>"$repos"
	cp -L /etc/resolv.conf "$T/etc/resolv.conf" 2>/dev/null || true
fi
# The medium's repository also carries the testing packages, so it gets the
# tag as well: a NAME@testing package is found offline.
for r in $VOID_OFFLINE_REPO; do
	echo "@testing $r"
done >>"$repos"
sed 's/^/[install-packages] repository: /' "$repos"

# The live system's trusted keys (Alpine's and the ISO's own).
mkdir -p "$T/etc/apk/keys"
cp -a /etc/apk/keys/. "$T/etc/apk/keys/"

pkgs=$(package_list | tr '\n' ' ')
# shellcheck disable=SC2086 # word lists, split on purpose
run apk add --root "$T" --initdb --no-cache --repositories-file "$repos" $pkgs
set +f
rm -f "$repos"

apk_repositories "$release" >"$T/etc/apk/repositories"
sed 's/^/[install-packages] new system repository: /' "$T/etc/apk/repositories"

[ -n "$(ls "$T"/boot/vmlinuz-* 2>/dev/null)" ] || die "no kernel was installed"
say "installed $(apk --root "$T" info 2>/dev/null | wc -l) packages"
