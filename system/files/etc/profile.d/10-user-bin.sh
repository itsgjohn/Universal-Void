# shellcheck shell=sh
# /etc/profile.d/10-user-bin.sh: puts ~/.local/bin on the host's PATH, after
# the system folders, so it never hides a system command. It holds what
# `boxes export-bin` exports. (Inside a box, ~/.local/bin comes first.)
if [ -n "${HOME:-}" ]; then
	case ":${PATH:-}:" in
	*":$HOME/.local/bin:"*) ;;
	*) PATH=${PATH:+$PATH:}$HOME/.local/bin ;;
	esac
	export PATH
fi
