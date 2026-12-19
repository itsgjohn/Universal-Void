#!/bin/sh
# Puts the dotfiles (the system's default settings for every box) at
# /usr/local/share/dotfiles: a git clone owned by root, updated with
# `doas git -C /usr/local/share/dotfiles pull`. Online it is cloned from
# VOID_DOTFILES_URL. Offline, or when that clone fails, the ISO's copy is used
# (dotfiles.bundle, made from the address in dotfiles.url), but only when it is
# a copy of that same address. An empty VOID_DOTFILES_URL means no dotfiles.
# Then takes the first snapshot "fresh install", adds it to the GRUB menu and
# unmounts.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step finish

T=$TARGET
setup=$(setup_dir)
url=${VOID_DOTFILES_URL:-}
dest=/usr/local/share/dotfiles
bundle=$setup/dotfiles.bundle

# bundle_matches: whether the ISO's copy is a copy of $url.
bundle_matches() {
	[ -f "$bundle" ] && [ -f "$setup/dotfiles.url" ] &&
		[ "$(cat "$setup/dotfiles.url")" = "$url" ]
}

clone_dotfiles() {
	rm -rf "${T:?}$dest"
	mkdir -p "$T/usr/local/share"
	if [ "${VOID_ONLINE:-0}" = 1 ] && git clone --quiet "$url" "$T$dest"; then
		say "dotfiles: cloned from $url"
		return 0
	fi
	bundle_matches || return 1
	rm -rf "${T:?}$dest"
	git clone --quiet "$bundle" "$T$dest" || return 1
	git -C "$T$dest" remote set-url origin "$url"
	say "dotfiles: copied from the ISO (pull later for updates: doas git -C $dest pull)"
}

if [ -z "$url" ]; then
	say "dotfiles: none chosen; boxes start without system defaults"
else
	check_url "$url"
	if clone_dotfiles; then
		chown -R 0:0 "$T$dest"
		chmod -R go-w "$T$dest"
		# The checkout is root's; git refuses a repository owned by someone
		# else unless told it is safe (root runs it through doas).
		git config --file "$T/etc/gitconfig" --get-all safe.directory 2>/dev/null |
			grep -qxF "$dest" ||
			git config --file "$T/etc/gitconfig" --add safe.directory "$dest"
	else
		warn "the dotfiles could not be put in $dest (offline, and the ISO has no copy of $url); boxes start without system defaults"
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
