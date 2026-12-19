#!/bin/sh
# Puts the dotfiles (the system's default settings for every box) at
# /usr/local/share/dotfiles: a git clone owned by root, updated with
# `doas git -C /usr/local/share/dotfiles pull`. Online it is cloned from
# VOID_DOTFILES_URL; offline from the copy on the ISO (dotfiles.bundle), with
# its remote set to the URL so a later pull works. Then takes the first
# snapshot "fresh install", adds it to the GRUB menu and unmounts.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step finish

T=$TARGET
setup=$(setup_dir)
url=${VOID_DOTFILES_URL:-}
dest=/usr/local/share/dotfiles
bundle=$setup/dotfiles.bundle

clone_dotfiles() {
	rm -rf "${T:?}$dest"
	mkdir -p "$T/usr/local/share"
	if [ "${VOID_ONLINE:-0}" = 1 ] && [ -n "$url" ] &&
		git clone --quiet "$url" "$T$dest"; then
		say "dotfiles: cloned from $url"
		return 0
	fi
	[ -f "$bundle" ] || return 1
	rm -rf "${T:?}$dest"
	git clone --quiet "$bundle" "$T$dest" || return 1
	if [ -n "$url" ]; then
		git -C "$T$dest" remote set-url origin "$url"
	else
		git -C "$T$dest" remote remove origin
	fi
	say "dotfiles: copied from the ISO (pull later for updates: doas git -C $dest pull)"
}

if [ -z "$url" ] && [ ! -f "$bundle" ]; then
	say "dotfiles: none chosen; boxes start without system defaults"
else
	[ -z "$url" ] || check_url "$url"
	if clone_dotfiles; then
		chown -R 0:0 "$T$dest"
		chmod -R go-w "$T$dest"
		# The checkout is root's; git refuses a repository owned by someone
		# else unless told it is safe (root runs it through doas).
		git config --file "$T/etc/gitconfig" --get-all safe.directory 2>/dev/null |
			grep -qxF "$dest" ||
			git config --file "$T/etc/gitconfig" --add safe.directory "$dest"
	else
		warn "the dotfiles could not be put in $dest; boxes start without system defaults"
	fi
fi

# The first snapshot: the system as installed, to roll back to.
in_target env SNAP_GRUB=0 /usr/local/sbin/snap take "fresh install"
in_target grub-mkconfig -o /boot/grub/grub.cfg
if grep -q '@snapshots/1/snapshot' "$T/boot/grub/grub.cfg"; then
	say "GRUB menu lists the first snapshot"
else
	warn "the GRUB menu does not list the first snapshot"
fi

sync
unmount_target
say "done: remove the installation medium and reboot"
