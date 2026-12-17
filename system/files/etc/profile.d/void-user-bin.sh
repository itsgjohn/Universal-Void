# shellcheck shell=sh
# /etc/profile.d/void-user-bin.sh: puts your own command folders on PATH, after
# the system ones, so they never hide a system command. ~/.local/bin holds what
# `boxes export-bin` exports; ~/.config/bin holds the scripts of your dotfiles.
# POSIX sh: dash, bash and void-session read it through /etc/profile at login.
if [ -n "${HOME:-}" ]; then
	for void_bin in "$HOME/.local/bin" "${XDG_CONFIG_HOME:-$HOME/.config}/bin"; do
		case ":${PATH:-}:" in
		*":$void_bin:"*) ;;
		*) PATH=${PATH:+$PATH:}$void_bin ;;
		esac
	done
	unset void_bin
	export PATH
fi
