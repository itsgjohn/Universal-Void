#!/bin/sh -e
# genapkovl-universal.sh <hostname>: makes <hostname>.apkovl.tar.gz in the
# current folder, the live system's configuration overlay: Alpine's init
# unpacks it over the live root at boot and installs its /etc/apk/world.
# mkimage.sh runs it under fakeroot; mkimg.universal.sh says what it reads.

host=${1:?usage: genapkovl-universal.sh <hostname>}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

rc_add() {
	mkdir -p "$tmp/etc/runlevels/$2"
	ln -sf "/etc/init.d/$1" "$tmp/etc/runlevels/$2/$1"
}

# The live system's own files: inittab (the installer on tty1 and ttyS0),
# local.d/live.start (binds the boot medium), live-installer.
cp -a "${UNIVERSAL_LIVE:?}/." "$tmp/"

mkdir -p "$tmp/etc/apk" "$tmp/usr/share/i18n"
echo "$host" >"$tmp/etc/hostname"
# shellcheck disable=SC2086 # a word list, split on purpose
printf '%s\n' ${UNIVERSAL_WORLD:?} >"$tmp/etc/apk/world"
cp "${UNIVERSAL_LOCALES:?}" "$tmp/usr/share/i18n/SUPPORTED"

rc_add devfs sysinit
rc_add dmesg sysinit
rc_add modloop sysinit
rc_add udev sysinit
rc_add udev-trigger sysinit
rc_add udev-settle sysinit

rc_add hwclock boot
rc_add modules boot
rc_add sysctl boot
rc_add hostname boot
rc_add bootmisc boot
rc_add syslog boot

rc_add dbus default
rc_add networkmanager default
rc_add local default

rc_add mount-ro shutdown
rc_add killprocs shutdown
rc_add savecache shutdown

# Only the top folders go in, not "." itself: unpacking "." would give the
# live root the temporary folder's mode (0700).
chown -R 0:0 "$tmp"
# shellcheck disable=SC2046 # one name per top folder
tar -c -C "$tmp" $(ls "$tmp") | gzip -9n >"$host.apkovl.tar.gz"
