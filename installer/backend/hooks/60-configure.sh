#!/bin/sh
# Configures the new system: host name, time zone, console keymap, language,
# desktop keyboard layouts, the system files (services, login, automount,
# zram, doas, FUSE, containers), snap, fstab, the services, the Wi-Fi
# connection, and the initramfs.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step configure

T=$TARGET
setup=$(setup_dir)

# --- Host name -------------------------------------------------------------
host=${VOID_HOSTNAME:-alpine}
case $host in
-* | *- | *[!A-Za-z0-9-]*) die "bad host name: $host" ;;
esac
echo "$host" >"$T/etc/hostname"
grep -q "[[:space:]]$host\$" "$T/etc/hosts" 2>/dev/null ||
	printf '127.0.1.1\t%s.localdomain %s\n' "$host" "$host" >>"$T/etc/hosts"
say "host name: $host"

# --- Time zone -------------------------------------------------------------
tz=${VOID_TIMEZONE:-UTC}
if [ "$tz" = auto ]; then
	tz=UTC
	if [ "${VOID_ONLINE:-0}" = 1 ] && command -v curl >/dev/null; then
		tz=$(curl -fsS --max-time 5 https://ipapi.co/timezone 2>/dev/null || echo UTC)
	fi
fi
case $tz in
*..* | /* | *[!A-Za-z0-9_/+-]*) die "bad time zone: $tz" ;;
esac
[ -e "$T/usr/share/zoneinfo/$tz" ] || die "unknown time zone: $tz"
ln -sfn "/usr/share/zoneinfo/$tz" "$T/etc/localtime"
echo "$tz" >"$T/etc/timezone"
mkdir -p "$T/etc/conf.d"
set_line "$T/etc/conf.d/hwclock" clock 'clock="UTC"'
say "time zone: $tz"

# --- Console keymap --------------------------------------------------------
keymap=${VOID_KEYMAP:-us}
check_value "$keymap"
set_line "$T/etc/conf.d/loadkeys" keymap "keymap=\"$keymap\""
say "console keymap: $keymap"

# --- Language and desktop keyboard layouts ---------------------------------
mkdir -p "$T/etc/profile.d"
lang_profile >"$T/etc/profile.d/00-lang.sh"
xkb_profile >"$T/etc/profile.d/30-keyboard.sh"
say "language: ${VOID_LOCALE:-en_US.UTF-8}; desktop layouts: ${VOID_XKB_LAYOUT:-us}"
[ -z "${VOID_EXTRA_LOCALES:-}" ] ||
	say "more languages need nothing installed on Alpine: set LANG to one of: $VOID_EXTRA_LOCALES"

# --- System files and snap -------------------------------------------------
run cp -R "$setup/files/." "$T/"
mkdir -p "$T/usr/local/sbin"
install -m 0755 "$setup/bin/snap" "$T/usr/local/sbin/snap"
for f in $(exec_files); do
	[ ! -f "$T/$f" ] || chmod 0755 "$T/$f"
done
chmod 0600 "$T"/etc/doas.d/*.conf
add_shell "$T/etc/shells" /bin/ash
add_shell "$T/etc/shells" /bin/sh

# The kernel modules rootless containers and config layers need.
add_modules "$T/etc/modules" fuse tun
# cgroups v2 only, which rootless Podman needs.
set_line "$T/etc/rc.conf" rc_cgroup_mode 'rc_cgroup_mode="unified"'

# --- fstab -----------------------------------------------------------------
root_uuid=$(blkid -o value -s UUID "$(root_dev)")
esp_uuid=$(blkid -o value -s UUID "$(esp_dev)")
if [ -z "$root_uuid" ] || [ -z "$esp_uuid" ]; then
	die "no filesystem UUIDs"
fi
fstab_lines "$root_uuid" "$esp_uuid" >"$T/etc/fstab"
sed 's/^/[configure] fstab: /' "$T/etc/fstab"

# --- Services --------------------------------------------------------------
runlevels | while read -r sv level; do
	if [ -e "$T/etc/init.d/$sv" ]; then
		in_target rc-update add "$sv" "$level" >/dev/null
		say "service enabled: $sv ($level)"
	else
		warn "service not installed, skipped: $sv"
	fi
done
if [ "${VOID_SERIAL_CONSOLE:-0}" = 1 ]; then
	sed -i 's|^#*ttyS0::.*|ttyS0::respawn:/sbin/getty -L 115200 ttyS0 vt100|' "$T/etc/inittab"
	grep -q '^ttyS0::' "$T/etc/inittab" ||
		echo 'ttyS0::respawn:/sbin/getty -L 115200 ttyS0 vt100' >>"$T/etc/inittab"
	add_shell "$T/etc/securetty" ttyS0
	say "serial console: ttyS0"
fi

# --- The Wi-Fi network the live system is connected with --------------------
if [ "${VOID_ONLINE:-0}" = 1 ] && [ -d /etc/NetworkManager/system-connections ]; then
	dst=$T/etc/NetworkManager/system-connections
	mkdir -p "$dst"
	for c in /etc/NetworkManager/system-connections/*; do
		[ -f "$c" ] || continue
		install -m 0600 "$c" "$dst/"
		say "network connection copied: ${c##*/}"
	done
fi

# --- Initramfs, now that fstab and the modules are in place ------------------
mkdir -p "$T/etc/mkinitfs"
set_line "$T/etc/mkinitfs/mkinitfs.conf" features "features=\"$(initramfs_features)\""
for dir in "$T"/lib/modules/*; do
	[ -d "$dir" ] || continue
	in_target mkinitfs "${dir##*/}"
done
