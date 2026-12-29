#!/bin/sh
# Creates the administrator and the other accounts (VOID_EXTRA_USERS_FILE) with
# their password hashes, and locks root or sets its password.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step accounts

T=$TARGET

# The groups for drives and phones (storage) and the shared boxes (boxes), and
# the service account the shared boxes run as. It never logs in; members of
# the boxes group reach it through doas, for the boxes command alone.
for g in storage boxes; do
	grep -q "^$g:" "$T/etc/group" || in_target groupadd -r "$g"
done
if ! grep -q '^boxes:' "$T/etc/passwd"; then
	in_target useradd -r -m -d /var/lib/boxes -s /sbin/nologin -g boxes \
		-c "Shared boxes" boxes
fi
chmod 0750 "$T/var/lib/boxes"
add_subids "$T" boxes
# Every account is in boxes: useradd adds new ones to it, and so does
# /etc/local.d/boxes-users.start at boot (for accounts made with adduser).
mkdir -p "$T/etc/default"
set_line "$T/etc/default/useradd" GROUPS GROUPS=boxes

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
	chroot "$T" useradd -m -s /bin/ash -c "$2" ${groups:+-G "$groups"} -p "$3" "$1"
	# A range of subordinate IDs, for rootless containers (boxes).
	add_subids "$T" "$1"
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
