#!/bin/sh
# Creates the administrator and the other accounts (VOID_EXTRA_USERS_FILE) with
# their password hashes, and locks root or sets its password.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step accounts

T=$TARGET
# Every account gets a subuid/subgid range, for rootless containers.
touch "$T/etc/subuid" "$T/etc/subgid"

# existing_groups <comma list>: the groups that exist in the new system.
existing_groups() (
	out=
	IFS=,
	for g in $1; do
		if grep -q "^$g:" "$T/etc/group"; then
			out="$out${out:+,}$g"
		fi
	done
	echo "$out"
)

# add_user <name> <full name> <hash> <groups>
add_user() {
	case $1 in
	root | '' | [!a-z_]* | *[!a-z0-9_-]*) die "bad account name: $1" ;;
	esac
	case $3 in
	'$'*) ;;
	*) die "account $1 has no password hash" ;;
	esac
	groups=$(existing_groups "$4")
	say "account $1 (groups: ${groups:-none})"
	# The hash is passed as an argument, never logged.
	chroot "$T" useradd -m -s /usr/bin/void-session -c "$2" ${groups:+-G "$groups"} -p "$3" "$1"
}

admin=${VOID_USERNAME:-}
add_user "$admin" "${VOID_FULLNAME:-}" "${VOID_PASSWORD_HASH:-}" \
	"$(groups_for admin devices,audio,virtualization)"
if [ "${VOID_HOME_LIMIT_BYTES:-0}" != 0 ]; then
	warn "home size limits are not supported yet; none set"
fi

if [ -n "${VOID_EXTRA_USERS_FILE:-}" ]; then
	tab=$(printf '\t')
	while IFS=$tab read -r name full role perms hash limit; do
		[ -n "$name" ] || continue
		case $role in
		admin | standard) ;;
		*) die "account $name has a bad role: $role" ;;
		esac
		add_user "$name" "$full" "$hash" "$(groups_for "$role" "$perms")"
		[ "${limit:-0}" = 0 ] || warn "home size limit of $name not set (not supported yet)"
	done <"$VOID_EXTRA_USERS_FILE"
fi

case ${VOID_ROOT_MODE:-locked} in
locked)
	in_target passwd -l root
	;;
password)
	case ${VOID_ROOT_PASSWORD_HASH:-} in
	'$'*) ;;
	*) die "root has no password hash" ;;
	esac
	say "root password set"
	chroot "$T" usermod -p "$VOID_ROOT_PASSWORD_HASH" root
	;;
*) die "bad VOID_ROOT_MODE: $VOID_ROOT_MODE" ;;
esac
