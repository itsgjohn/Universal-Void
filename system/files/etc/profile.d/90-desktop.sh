# shellcheck shell=sh
# /etc/profile.d/90-desktop.sh: a login on a console (tty1, tty2, ...) starts
# the boxes and opens a console in the desktop box, whose shell opens the tmux
# session picker. Start your compositor from there (or from your own fish
# config). Leaving the desktop box comes back to this host shell.
#
# Not for root, logins over SSH or a serial line, or a shell inside a box. To
# stay on the host shell: `touch ~/.config/boxes/no-desktop`.
case $- in *i*) ;; *) return 0 ;; esac
_dt_tty=$(tty 2>/dev/null)
case $_dt_tty in
/dev/tty[0-9]*)
	if [ "$(id -u)" -ge 1000 ] && [ -z "${SSH_CONNECTION:-}" ] && [ -z "${BOXES_NAME:-}" ] &&
		[ ! -e "$HOME/.config/boxes/no-desktop" ] &&
		command -v boxes >/dev/null 2>&1; then
		boxes start || echo "boxes start failed; see the messages above."
		if boxes exists desktop || boxes create desktop desktop --mine; then
			boxes enter desktop || echo "The desktop box could not be entered; this is the host shell."
		else
			echo "The desktop box could not be made; this is the host shell."
		fi
	fi
	;;
esac
unset _dt_tty
