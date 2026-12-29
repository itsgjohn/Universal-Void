#!/bin/sh
# test-shared-store.sh: boxes made from the shared, root-owned image store
# (/usr/lib/containers/storage), as on an installed system: sudo works in
# them, and a package installs. Run as root in a throwaway Alpine (CI runs it
# in a privileged alpine container, see .github/workflows/test-shared-store.yml):
#   sh installer/dev/test-shared-store.sh IMAGES
# IMAGES holds refs and oci/, as installer/iso/get-boxes-image.sh makes them.
# It installs what it needs with apk, loads the images with the system's
# load-image, writes /etc/containers/storage.conf as the installer does, and
# makes boxes as an ordinary user.
set -u
src=$(cd "$(dirname "$0")/../.." && pwd)
images=${1:?usage: test-shared-store.sh IMAGES}
passed=0 failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
bad() { failed=$((failed + 1)); echo "FAIL $1"; }
check() {
    name=$1; shift
    if out=$("$@" 2>&1); then ok "$name"; else bad "$name"; printf '%s\n' "$out" | tail -n 15 | sed 's/^/     | /'; fi
}

echo "== host setup"
apk add -q podman fuse-overlayfs crun shadow shadow-subids doas socat >/dev/null || exit 1
podman --version; fuse-overlayfs --version 2>&1 | grep -i 'fuse-overlayfs'
mount --make-rshared / 2>/dev/null || true
grep -q '^user_allow_other' /etc/fuse.conf 2>/dev/null || echo user_allow_other >>/etc/fuse.conf
mkdir -p /etc/containers
# No systemd and no cgroup delegation in a container: no cgroups for boxes.
printf '[containers]\ncgroups = "disabled"\n[engine]\ncgroup_manager = "cgroupfs"\nevents_logger = "file"\n' >/etc/containers/containers.conf

# The installer's own storage.conf writer.
# shellcheck source=../backend/lib.sh disable=SC1091
. "$src/installer/backend/lib.sh"
storage_conf_store /etc/containers/storage.conf /usr/lib/containers/storage
cat /etc/containers/storage.conf

install -D -m 0755 "$src/system/files/usr/libexec/boxes/load-image" /usr/local/sbin/load-image
check "load the images into the shared store" /usr/local/sbin/load-image "$images"
sh "$src/system/boxes/install.sh" >/dev/null || exit 1
first=$(awk 'NR == 1 { print $2 }' "$images/refs")
printf 'image = %s\n' "$first" >/etc/boxes/boxes.conf

# The boxes group and account, and doas, as hooks/70-accounts.sh and
# files/etc/doas.d make them; tess is in the group, like every account.
addgroup -S boxes
adduser -S -D -h /var/lib/boxes -s /sbin/nologin -G boxes boxes
adduser -D -s /bin/sh tess
addgroup tess boxes
printf '%s\n' 'tess:200000:65536' 'boxes:300000:65536' >>/etc/subuid
printf '%s\n' 'tess:200000:65536' 'boxes:300000:65536' >>/etc/subgid
mkdir -p /etc/doas.d
cp "$src/system/files/etc/doas.d/30-boxes.conf" /etc/doas.d/
uid=$(id -u tess)
install -d -o tess -g tess -m 0700 "/run/user/$uid"
install -d -o boxes -g boxes -m 0700 "/run/user/$(id -u boxes)"

as_user() {
    su tess -s /bin/sh -c "cd; export XDG_RUNTIME_DIR=/run/user/$uid; $1"
}

echo "== as an ordinary user"
check "the image comes from the shared store" as_user "podman images --format '{{.Repository}}:{{.Tag}} {{.ReadOnly}}' | grep -F '$first true'"
check "make cli box c1 (yours)" as_user "boxes create cli c1 --mine </dev/null 2>&1 | grep 'yours only'"
check "c1: /usr/bin/sudo is root's and setuid" as_user "boxes run c1 stat -c '%u %a' /usr/bin/sudo | grep -Ex '0 4[0-7]{3}'"
check "c1: /etc is root's" as_user "boxes run c1 stat -c %u /etc | grep -x 0"
check "c1: sudo -n true" as_user "boxes run c1 sudo -n true"
check "c1: sudo dnf install a package" as_user "boxes run c1 sudo dnf install -y -q --setopt=install_weak_deps=False tree"
check "c1: the package runs" as_user "boxes run c1 tree --version"
check "c1: you are still you" as_user "boxes run c1 id -un | grep -x tess"

echo "== a shared box"
check "make shared cli box s1" as_user "boxes create cli s1 --shared </dev/null 2>&1 | grep 'shared with everyone'"
check "s1: sudo -n true" as_user "boxes run s1 sudo -n true"
check "s1: sudo dnf install a package" as_user "boxes run s1 sudo dnf install -y -q --setopt=install_weak_deps=False tree"

echo "== the desktop box"
check "make the desktop box" as_user "boxes create desktop desktop </dev/null 2>&1 | grep 'yours only'"
check "desktop: sudo -n true" as_user "boxes run desktop sudo -n true"
check "desktop: sudo dnf install a package" as_user "boxes run desktop sudo dnf install -y -q --setopt=install_weak_deps=False tree"
check "the desktop box can't be shared" as_user "! boxes create desktop d2 --shared </dev/null"

echo "passed $passed, failed $failed"
[ "$failed" = 0 ]
