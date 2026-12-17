#!/bin/sh
# Configures the new system: host name, time zone, keymap, locales,
# Mango's keyboard layout and terminal key, fstab, the system files (zram,
# session, automount, terminal chooser, fixes),
# snap, firmware pruning, sudo, services, the Wi-Fi connection, and the
# initramfs.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step configure

T=$TARGET
setup=$(setup_dir)

# --- Host name -------------------------------------------------------------
host=${VOID_HOSTNAME:-void}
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
set_line "$T/etc/rc.conf" TIMEZONE "TIMEZONE=\"$tz\""
set_line "$T/etc/rc.conf" HARDWARECLOCK 'HARDWARECLOCK="UTC"'
say "time zone: $tz"

# --- Console keymap --------------------------------------------------------
keymap=${VOID_KEYMAP:-us}
check_value "$keymap"
set_line "$T/etc/rc.conf" KEYMAP "KEYMAP=\"$keymap\""
say "console keymap: $keymap"

# --- Locales: enable the chosen ones, then compile them ----------------------
enable_locales "$T/etc/default/libc-locales"
echo "LANG=${VOID_LOCALE:-en_US.UTF-8}" >"$T/etc/locale.conf"
in_target xbps-reconfigure -f glibc-locales
say "locales: $(grep -v '^#' "$T/etc/default/libc-locales" | awk '{ print $1 }' | tr '\n' ' ')"

# --- System files and snap -------------------------------------------------
run cp -R "$setup/files/." "$T/"
install -m 0755 "$setup/bin/snap" "$T/usr/bin/snap"
for f in usr/bin/void-session usr/bin/void-automount usr/bin/void-term usr/bin/void-dotfiles usr/bin/firmware-prune \
	usr/libexec/elogind/elogind.wrapper usr/libexec/boxes/load-image \
	etc/sv/zram/run etc/sv/zram/finish etc/sv/agetty-generic/run etc/sv/boxes-load/run; do
	[ ! -f "$T/$f" ] || chmod 0755 "$T/$f"
done
grep -qxF /usr/bin/void-session "$T/etc/shells" || echo /usr/bin/void-session >>"$T/etc/shells"

# --- Firmware: drop what this machine's absent PCI devices would need ----------
# The target's own firmware-prune, reading this machine's /sys. Never fatal:
# unpruned firmware only costs disk space.
rc=0
prune=$(sh "$T/usr/bin/firmware-prune" -r "$T" 2>&1) || rc=$?
printf '%s\n' "$prune" | sed "s/^/[$STAGE] /"
[ "$rc" -eq 0 ] || warn "firmware-prune failed (exit $rc); firmware may be only partly pruned"

# --- Desktop: Mango's keyboard layout, and Noctalia started with it ----------
mango=$T/etc/mango/config.conf
if [ -f "$mango" ]; then
	mango_keyboard "$mango"
	mango_launcher "$mango"
	mango_terminal "$mango"
	grep -qE '^[[:space:]]*exec_once[[:space:]]*=[[:space:]]*noctalia([[:space:]]|$)' "$mango" ||
		printf '\nexec_once=noctalia\n' >>"$mango"
	# boxes start: boxes pick up this session's Wayland and sound sockets.
	grep -q 'exec_once=boxes start' "$mango" ||
		printf '%s\n' 'exec_once=boxes start' >>"$mango"
	say "Mango: layouts ${VOID_XKB_LAYOUT:-us}, Noctalia and boxes at start, terminal key opens void-term"
else
	warn "Mango is not installed: no desktop keyboard layout written"
fi

# --- fstab -----------------------------------------------------------------
root_uuid=$(blkid -o value -s UUID "$(root_dev)")
esp_uuid=$(blkid -o value -s UUID "$(esp_dev)")
[ -n "$root_uuid" ] && [ -n "$esp_uuid" ] || die "no filesystem UUIDs"
fstab_lines "$root_uuid" "$esp_uuid" >"$T/etc/fstab"
sed 's/^/[configure] fstab: /' "$T/etc/fstab"

# --- sudo for the wheel group ----------------------------------------------
mkdir -p "$T/etc/sudoers.d"
echo '%wheel ALL=(ALL:ALL) ALL' >"$T/etc/sudoers.d/wheel"
chmod 0440 "$T/etc/sudoers.d/wheel"

# --- Services --------------------------------------------------------------
mkdir -p "$T/etc/runit/runsvdir/default"
for sv in udevd dbus elogind polkitd NetworkManager usbmuxd zram grub-btrfs; do
	if [ -d "$T/etc/sv/$sv" ]; then
		ln -sfn "/etc/sv/$sv" "$T/etc/runit/runsvdir/default/$sv"
		say "service enabled: $sv"
	else
		warn "service not installed, skipped: $sv"
	fi
done
if [ "${VOID_SERIAL_CONSOLE:-0}" = 1 ]; then
	ln -sfn /etc/sv/agetty-ttyS0 "$T/etc/runit/runsvdir/default/agetty-ttyS0"
	say "service enabled: agetty-ttyS0 (serial console)"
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
	if [ -f /etc/NetworkManager/conf.d/wifi-backend.conf ]; then
		mkdir -p "$T/etc/NetworkManager/conf.d"
		cp /etc/NetworkManager/conf.d/wifi-backend.conf "$T/etc/NetworkManager/conf.d/"
	fi
fi

# --- Initramfs, now that fstab and the system files are in place -------------
in_target dracut --regenerate-all --force
