#!/bin/sh
# Installs boxes (the setup directory's boxes/, which is system/boxes/ in
# this repository) with its own install.sh, writes /etc/boxes/boxes.conf for the chosen image
# (VOID_BOXES: default, own or none; VOID_BOXES_IMAGE for own), makes every
# account's Podman read the shared image store, and puts the image there:
#   default  loaded from the ISO (images/podman-image.oci.tar); when that
#            fails, the boxes-load service loads it at the first boot
#   own      pulled when the install is online; else boxes pulls it later
#   none     nothing
# A missing image never fails the install: boxes downloads one when used.
set -eu
# shellcheck source=../lib.sh disable=SC1091
. "$(dirname -- "$0")/../lib.sh"

step boxes

T=$TARGET
setup=$(setup_dir)
mode=${VOID_BOXES:-default}
img=${VOID_BOXES_IMAGE:-}
case $mode in
default | none) img= ;;
own) check_image "$img" ;;
*) die "bad boxes choice: $mode" ;;
esac

# --- The boxes tool --------------------------------------------------------
src=$setup/boxes
if [ -f "$src/install.sh" ]; then
	# Its own installer, into the new system, under /usr/local.
	run sh "$src/install.sh" --prefix /usr/local --destdir "$T"
fi
if [ -x "$T/usr/local/bin/boxes" ]; then
	say "boxes installed: /usr/local/bin/boxes"
else
	warn "the ISO carries no boxes tool (system/boxes/); boxes is not installed"
fi

# --- /etc/boxes/boxes.conf -------------------------------------------------
mkdir -p "$T/etc/boxes"
boxes_conf "$mode" "$img" >"$T/etc/boxes/boxes.conf"
sed 's/^/[boxes] boxes.conf: /' "$T/etc/boxes/boxes.conf"

# --- The shared image store ------------------------------------------------
mkdir -p "$T/etc/containers" "$T$BOXES_STORE"
storage_conf_store "$T/etc/containers/storage.conf" "$BOXES_STORE"
say "image store shared by every account: $BOXES_STORE"

# leave_for_first_boot ARCHIVE NAME: copies the archive into the new system
# and starts the boxes-load service there.
leave_for_first_boot() {
	mkdir -p "$T/usr/share/boxes/images"
	cp "$1" "$T/usr/share/boxes/images/podman-image.oci.tar"
	printf '%s\n' "$2" >"$T/usr/share/boxes/images/podman-image.ref"
	mkdir -p "$T/etc/runit/runsvdir/default"
	ln -sfn /etc/sv/boxes-load "$T/etc/runit/runsvdir/default/boxes-load"
	say "the image is loaded at the first boot (service boxes-load)"
}

case $mode in
default)
	archive=$setup/images/podman-image.oci.tar
	name=$(cat "$setup/images/podman-image.ref" 2>/dev/null || echo "$BOXES_DEFAULT_IMAGE")
	check_image "$name"
	if [ ! -f "$archive" ]; then
		warn "the ISO carries no boxes image; boxes downloads $name the first time it is used"
	else
		# The archive is read in place: its folder is bound into the target.
		mkdir -p "$T/run/boxes-src"
		run mount --bind "${archive%/*}" "$T/run/boxes-src"
		rc=0
		in_target /usr/libexec/boxes/load-image /run/boxes-src/podman-image.oci.tar "$name" || rc=$?
		umount "$T/run/boxes-src" 2>/dev/null || true
		rmdir "$T/run/boxes-src" 2>/dev/null || true
		if [ "$rc" -eq 0 ]; then
			say "image loaded: $name"
		else
			warn "loading the image failed (exit $rc)"
			leave_for_first_boot "$archive" "$name"
		fi
	fi
	;;
own)
	if [ "${VOID_ONLINE:-0}" = 1 ]; then
		cp -L /etc/resolv.conf "$T/etc/resolv.conf" 2>/dev/null || true
		if in_target podman --root "$BOXES_STORE" pull "$img"; then
			in_target sh -c "chmod a+rx $BOXES_STORE; find $BOXES_STORE -maxdepth 3 -type d -exec chmod a+rx {} +"
			say "image pulled: $img"
		else
			warn "pulling $img failed; boxes downloads it the first time it is used"
		fi
	else
		say "offline: boxes downloads $img the first time it is used"
	fi
	;;
none) say "no image chosen; set one in /etc/boxes/boxes.conf" ;;
esac
