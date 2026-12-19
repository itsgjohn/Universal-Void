#!/bin/sh
# Tests system/bin/snap on a Btrfs image file: take, list, pruning by count
# and by age, a snapshot's fstab, the GRUB entries, rollback from the system
# and from a booted snapshot. Needs root, btrfs-progs and loop devices (CI).
#   sudo sh installer/dev/test-snap.sh
# shellcheck disable=SC2015,SC2012
set -u
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
S=$here/../../system/bin/snap
W=$(mktemp -d)
img=$W/disk.img
top=$W/top
root=$W/root
pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
truncate -s 400M "$img"
mkfs.btrfs -q -f "$img"
mkdir -p "$top" "$root"
mount -o loop "$img" "$top"
btrfs subvolume create "$top/@" >/dev/null
btrfs subvolume create "$top/@snapshots" >/dev/null
dev=$(findmnt -no SOURCE "$top")
uuid=$(blkid -o value -s UUID "$dev")
mount -o subvol=@ "$dev" "$root"
mkdir -p "$root/.snapshots" "$root/etc/default" "$root/boot"
mount -o subvol=@snapshots "$dev" "$root/.snapshots"
printf '%s\n' "UUID=$uuid / btrfs subvol=/@,noatime,compress=zstd:1 0 0" "UUID=$uuid /.snapshots btrfs subvol=/@snapshots,noatime 0 0" >"$root/etc/fstab"
echo 'GRUB_CMDLINE_LINUX_DEFAULT="modules=sd-mod quiet"' >"$root/etc/default/grub"
echo k >"$root/boot/vmlinuz-lts"; echo i >"$root/boot/initramfs-lts"; echo u >"$root/boot/intel-ucode.img"
echo v1 >"$root/etc/version"
echo 'quiet rootflags=subvol=@' >"$W/cmdline"
export SNAP_ROOT="$root" SNAP_TOP="$top" SNAP_CMDLINE="$W/cmdline" SNAP_GRUB=0
day=86400
t0=1800000000
SNAP_NOW=$t0 sh "$S" take "fresh install" >/dev/null && ok "take 1" || bad "take 1"
[ -d "$root/.snapshots/1/snapshot" ] && ok "snapshot 1 exists" || bad "snapshot 1 missing"
[ "$(btrfs property get -ts "$root/.snapshots/1/snapshot" ro)" = "ro=true" ] && ok "snapshot is read-only" || bad "not read-only"
grep -q "^UUID=$uuid / btrfs noauto,noatime,compress=zstd:1 0 0" "$root/.snapshots/1/snapshot/etc/fstab" && ok "snapshot fstab: noauto, no subvol" || { bad "snapshot fstab"; cat "$root/.snapshots/1/snapshot/etc/fstab"; }
grep -q "subvol=/@," "$root/.snapshots/1/snapshot/etc/fstab.snap" && ok "original fstab kept" || bad "fstab.snap"
grep -q "subvol=/@," "$root/etc/fstab" && ok "live fstab untouched" || bad "live fstab changed"
# five more snapshots, 1 day apart
i=2
while [ $i -le 6 ]; do
  echo "v$i" >"$root/etc/version"
  SNAP_NOW=$((t0 + (i-1)*day)) sh "$S" take "step $i" >/dev/null || bad "take $i"
  i=$((i+1))
done
# at t0+5d: newest 3 = 4,5,6; last 3 days (age < 3d) = 4 (2d? t0+3d age 2d),5,6, and 3 (age 3d: not <) -> kept 4 5 6
list=$(ls "$root/.snapshots" | sort -n | tr '\n' ' ')
[ "$list" = "4 5 6 " ] && ok "prune keeps the newest 3 when older ones are 3+ days old" || bad "prune by count: $list"
# many in one day: newest 3 + all within 3 days
i=7
while [ $i -le 10 ]; do
  SNAP_NOW=$((t0 + 5*day + i*60)) sh "$S" take "same day $i" >/dev/null || bad "take $i"
  i=$((i+1))
done
list=$(ls "$root/.snapshots" | sort -n | tr '\n' ' ')
[ "$list" = "4 5 6 7 8 9 10 " ] && ok "prune keeps all of the last 3 days" || bad "prune by age: $list"
out=$(SNAP_NOW=$((t0 + 5*day + 700)) sh "$S" list)
echo "$out" | grep -q '10 .*same day 10' && ok "list shows notes" || { bad "list"; echo "$out"; }
out=$(SNAP_NOW=$((t0 + 7*day)) sh "$S" list)
echo "$out" | grep -q '4 .*deleted at the next prune' && ok "list marks what goes next" || { bad "list marks"; echo "$out"; }
g=$(SNAP_NOW=$((t0 + 5*day + 700)) sh "$S" grub)
echo "$g" | grep -q "^submenu 'Snapshots (read-only)'" && ok "grub: a submenu" || bad "grub submenu"
echo "$g" | grep -q "linux /@snapshots/10/snapshot/boot/vmlinuz-lts root=UUID=$uuid rootflags=subvol=@snapshots/10/snapshot rootfstype=btrfs overlaytmpfs=yes modules=sd-mod quiet" && ok "grub: kernel line" || { bad "grub kernel line"; echo "$g"; }
echo "$g" | grep -q "initrd /@snapshots/10/snapshot/boot/intel-ucode.img /@snapshots/10/snapshot/boot/initramfs-lts" && ok "grub: initrd with microcode" || bad "grub initrd"
[ "$(echo "$g" | grep -c menuentry)" = 7 ] && ok "grub: one entry per kept snapshot" || bad "grub entries: $(echo "$g" | grep -c menuentry)"
echo "$g" | head -3 | grep -q 'Snapshot 10' && ok "grub: newest first" || bad "grub order"
if command -v grub-script-check >/dev/null 2>&1; then
    printf '%s\n' "$g" >"$root/grub-test.cfg"
    grub-script-check "$root/grub-test.cfg" && ok "grub: the menu passes grub-script-check" || { bad "grub-script-check"; echo "$g"; }
fi
echo "$g" | grep -q '}.*menuentry' && bad "grub: two entries on one line" || ok "grub: each entry on its own lines"
# rollback to 5 (live): current becomes snapshot 11, @ = 5 (v5), fstab restored
echo v-now >"$root/etc/version"
SNAP_NOW=$((t0 + 6*day)) sh "$S" rollback 5 >/dev/null && ok "rollback 5" || bad "rollback 5"
[ "$(cat "$top/@/etc/version")" = v5 ] && ok "@ is snapshot 5" || bad "@ is $(cat "$top/@/etc/version")"
grep -q "subvol=/@," "$top/@/etc/fstab" && [ ! -e "$top/@/etc/fstab.snap" ] && ok "rolled-back fstab is the live one" || bad "rollback fstab"
[ -e "$top/@/etc/snap/grub-update" ] && ok "first-boot GRUB update marked" || bad "no grub-update mark"
[ "$(btrfs property get -ts "$top/@" ro)" = "ro=false" ] && ok "new @ is writable" || bad "new @ read-only"
grep -q 'before rollback to 5' "$root/.snapshots/11/info" && ok "the system before is snapshot 11" || bad "no snapshot 11"
ls -d "$top"/@old-* >/dev/null 2>&1 && ok "old root set aside" || bad "no @old"
# the old root is still mounted at $root (the running system): prune keeps it
running=$(btrfs subvolume show "$root" | head -n1)
SNAP_NOW=$((t0 + 6*day)) sh "$S" prune >/dev/null
ls -d "$top"/@old-* >/dev/null 2>&1 && ok "prune keeps the running old root" || bad "prune deleted the running root ($running)"
# booted from a snapshot: take refuses, the hook's grep wouldn't match
echo 'quiet rootflags=subvol=@snapshots/5/snapshot overlaytmpfs=yes' >"$W/cmdline"
SNAP_NOW=$((t0 + 6*day)) sh "$S" take x >/dev/null 2>&1 && bad "take ran in a snapshot boot" || ok "take refuses in a snapshot boot"
out=$(SNAP_NOW=$((t0 + 6*day)) sh "$S" list); echo "$out" | grep -q '5 .*(running now)' && ok "list marks the running snapshot" || { bad "running mark"; echo "$out"; }
sh "$S" rollback 99 >/dev/null 2>&1 && bad "rollback to a missing snapshot" || ok "rollback refuses a missing snapshot"
sh "$S" rollback '../x' >/dev/null 2>&1 && bad "rollback took a path" || ok "rollback refuses a path"
# rollback from a booted snapshot: the system (@) is saved read-only first
echo v-broken >"$top/@/etc/version"
SNAP_NOW=$((t0 + 6*day + 60)) sh "$S" rollback 6 >/dev/null && ok "rollback 6 from a snapshot boot" || bad "rollback 6"
[ "$(cat "$top/@/etc/version")" = v6 ] && ok "@ is snapshot 6" || bad "@ is $(cat "$top/@/etc/version")"
grep -q 'before rollback to 6' "$root/.snapshots/12/info" && [ "$(cat "$root/.snapshots/12/snapshot/etc/version")" = v-broken ] &&
  ok "the broken system is snapshot 12" || bad "no snapshot 12"
umount "$root/.snapshots"; umount "$root"
# now the old root is not mounted: prune deletes it
echo 'quiet rootflags=subvol=@' >"$W/cmdline"
mount -o subvol=@ "$dev" "$root"; mount -o subvol=@snapshots "$dev" "$root/.snapshots"
SNAP_NOW=$((t0 + 6*day)) sh "$S" prune >/dev/null
ls -d "$top"/@old-* >/dev/null 2>&1 && bad "prune left the old root" || ok "prune deletes the old root once it is not running"
umount "$root/.snapshots"; umount "$root"; umount "$top"
rm -f -- "${img:?}"
rmdir -- "${top:?}" "${root:?}"
rm -f -- "${W:?}/cmdline"
rmdir -- "${W:?}"
echo "snap: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
