#!/bin/sh
# Clones the dotfiles when online (else leaves a note on how to), takes the
# first snapshot "fresh install", adds it to the GRUB menu and unmounts.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step finish

T=$TARGET
user=${VOID_USERNAME:-}
home=$T/home/$user
url=${VOID_DOTFILES_URL:-}

# note: how to get the dotfiles later, in the user's home.
note() {
	cat >"$home/DOTFILES.txt" <<EOF
Your dotfiles were not installed: $1.
To install them, connect to the network, then run:

    git clone $url ~/.dotfiles
    ~/.dotfiles/link.sh

link.sh links each file of the repository into your home.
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
	# shellcheck disable=SC2016 # $HOME expands in the script, as the user
	printf '%s\n' 'set -eu' "git clone -- '$url' \"\$HOME/.dotfiles\"" \
		'if [ -x "$HOME/.dotfiles/link.sh" ]; then cd "$HOME/.dotfiles" && ./link.sh; fi' \
		>"$T/tmp/dotfiles.sh"
	if in_target su -l -s /bin/sh -c 'sh /tmp/dotfiles.sh' "$user"; then
		say "dotfiles: cloned into ~/.dotfiles and linked"
	else
		warn "the dotfiles could not be cloned or linked"
		note "cloning $url failed"
	fi
	rm -f "$T/tmp/dotfiles.sh"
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
