# shellcheck shell=sh
# /etc/profile.d/void-user-bin.sh: puts ~/.local/bin on PATH, after the system
# folders, so it never hides a system command. It holds what `boxes
# export-bin` exports and your dotfiles' scripts (such as `dot`).
# POSIX sh: dash, bash and void-session read it through /etc/profile at login.
if [ -n "${HOME:-}" ]; then
	case ":${PATH:-}:" in
	*":$HOME/.local/bin:"*) ;;
	*) PATH=${PATH:+$PATH:}$HOME/.local/bin ;;
	esac
	export PATH
fi
