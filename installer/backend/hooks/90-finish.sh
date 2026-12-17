#!/bin/sh
# Puts the dotfiles into the home folder when online (else leaves a note on how
# to), takes the first snapshot "fresh install", adds it to the GRUB menu and
# unmounts.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step finish

T=$TARGET
user=${VOID_USERNAME:-}
home=$T/home/$user
url=${VOID_DOTFILES_URL:-}

# note: how to get the dotfiles later, in the user's home. void-dotfiles is
# the same command the install runs below.
note() {
	cat >"$home/DOTFILES.txt" <<EOF
Your dotfiles were not installed: $1.
To install them, connect to the network, then run:

    void-dotfiles $url

It clones the repository bare into ~/.config/dotfiles.git and checks its
files out into your home (~/.config, ~/.local, ...). A file of yours that it
would replace is kept as NAME.bak.
EOF
	in_target chown "$user:" "/home/$user/DOTFILES.txt"
	say "dotfiles: $1; note left in /home/$user/DOTFILES.txt"
}

if [ -z "$url" ]; then
	say "dotfiles: none chosen, the defaults stay"
elif [ "${VOID_ONLINE:-0}" != 1 ]; then
	check_url "$url"
	note "the install had no network"
else
	check_url "$url"
	cp -L /etc/resolv.conf "$T/etc/resolv.conf" 2>/dev/null || true
	if in_target su -l -s /bin/sh -c "void-dotfiles '$url'" "$user"; then
		say "dotfiles: checked out into your home (data in ~/.config/dotfiles.git)"
	else
		warn "the dotfiles could not be checked out into your home"
		note "getting $url failed"
	fi
fi

# The first snapshot: the system as installed, to roll back to.
in_target snap new "fresh install"
in_target grub-mkconfig -o /boot/grub/grub.cfg
if grep -q '@snapshots/1' "$T/boot/grub/grub-btrfs.cfg" 2>/dev/null; then
	say "GRUB snapshot menu lists the first snapshot"
else
	warn "the GRUB snapshot menu does not list the first snapshot"
fi

sync
unmount_target
say "done: remove the installation medium and reboot"
