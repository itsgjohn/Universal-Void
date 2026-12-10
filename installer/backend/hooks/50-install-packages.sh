#!/bin/sh
# Installs the packages (package_list in lib.sh) into $TARGET from the live
# medium's repository (VOID_OFFLINE_REPO, a space list of paths or URLs). The
# repository configuration on the live system is ignored (-i).
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step install-packages

# Package scripts (the kernel's initramfs, locales) run inside the new system
# and need these.
for d in dev proc sys; do
	mkdir -p "$TARGET/$d"
	run mount --rbind "/$d" "$TARGET/$d"
	mount --make-rslave "$TARGET/$d"
done

# The live system's trusted keys, for signed (remote) repositories.
mkdir -p "$TARGET/var/db/xbps/keys"
cp -a /var/db/xbps/keys/. "$TARGET/var/db/xbps/keys/" 2>/dev/null || true

set -f
repos=
for r in $VOID_OFFLINE_REPO; do
	repos="$repos -R $r"
done
pkgs=$(package_list | tr '\n' ' ')
# shellcheck disable=SC2086 # word lists, split on purpose
XBPS_ARCH=x86_64 run xbps-install -S -y -i -r "$TARGET" $repos $pkgs
set +f

[ -n "$(ls "$TARGET"/boot/vmlinuz-* 2>/dev/null)" ] || die "no kernel was installed"
say "installed $(xbps-query -r "$TARGET" -l | wc -l) packages"
