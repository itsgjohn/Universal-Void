# shellcheck shell=sh
# /etc/profile.d/20-runtime-dir.sh: XDG_RUNTIME_DIR without logind. The media
# service makes /run/user/<uid> at boot; an account added since gets it here
# (/run/user is sticky, like /tmp). A folder someone else made is never used:
# then a private folder in /tmp takes its place.
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
	_rt_uid=$(id -u)
	_rt_dir=/run/user/$_rt_uid
	[ -d "$_rt_dir" ] || mkdir -m 0700 "$_rt_dir" 2>/dev/null
	if [ ! -O "$_rt_dir" ] || [ -L "$_rt_dir" ]; then
		_rt_dir=/tmp/runtime-$_rt_uid
		[ -d "$_rt_dir" ] || mkdir -m 0700 "$_rt_dir" 2>/dev/null
	fi
	if [ -O "$_rt_dir" ] && [ ! -L "$_rt_dir" ]; then
		chmod 0700 "$_rt_dir"
		XDG_RUNTIME_DIR=$_rt_dir
		export XDG_RUNTIME_DIR
	fi
	unset _rt_uid _rt_dir
fi
