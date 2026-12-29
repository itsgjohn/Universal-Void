#!/bin/sh
# Installs boxes (the setup directory's boxes/, which is system/boxes/ in
# this repository) with its own install.sh, writes /etc/boxes/boxes.conf for
# the chosen base image (VOID_BOXES: default, own or none; VOID_BOXES_IMAGE
# for own), makes every account's Podman read the shared image store, and
# puts images there:
#   default  the base and desktop images, loaded from the ISO (images/, an
#            OCI layout and its refs); when that fails, the boxes-load
#            service loads them at the first boot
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
	# Its own installer, into the new system: /usr/local and /etc/boxes.
	run sh "$src/install.sh" --destdir "$T"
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

# leave_for_first_boot DIR: copies the images into the new system and turns
# on the boxes-load service there.
leave_for_first_boot() {
	mkdir -p "$T/usr/share/boxes"
	rm -rf "$T/usr/share/boxes/images"
	cp -R "$1" "$T/usr/share/boxes/images"
	in_target rc-update add boxes-load default >/dev/null
	say "the images are loaded at the first boot (service boxes-load)"
}

case $mode in
default)
	images=$setup/images
	if [ ! -f "$images/refs" ]; then
		warn "the ISO carries no boxes image; boxes downloads it the first time it is used"
	else
		# The images are read in place: their folder is bound into the target.
		mkdir -p "$T/run/boxes-src"
		run mount --bind "$images" "$T/run/boxes-src"
		rc=0
		in_target /usr/libexec/boxes/load-image /run/boxes-src || rc=$?
		umount "$T/run/boxes-src" 2>/dev/null || true
		rmdir "$T/run/boxes-src" 2>/dev/null || true
		if [ "$rc" -eq 0 ]; then
			say "images loaded: $(awk '{ print $2 }' "$images/refs" | tr '\n' ' ')"
		else
			warn "loading the images failed (exit $rc)"
			leave_for_first_boot "$images"
		fi
	fi
	;;
own)
	if [ "${VOID_ONLINE:-0}" = 1 ]; then
		cp -L /etc/resolv.conf "$T/etc/resolv.conf" 2>/dev/null || true
		# force_mask as load-image does it, so sudo works in the boxes.
		if in_target podman --root "$BOXES_STORE" --storage-opt "overlay.mount_program=$FUSE_OVERLAYFS" \
			--storage-opt "overlay.force_mask=$FORCE_MASK" pull "$img"; then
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
