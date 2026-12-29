#!/usr/bin/env python3
"""Installs the system from a built ISO in a VM and checks the result.

    python3 installer/iso/e2e-install.py build/universal-installer.iso

1. Boots the ISO with UEFI firmware (OVMF), as a real PC would, on a serial
   console. The installer starts there; ctrl+c closes it to a root shell.
2. Runs the install backend with fixed choices on a blank 24 GiB disk:
   the whole disk, offline (every package from the ISO), the default boxes
   images, the dotfiles from the ISO, a serial console.
3. Boots the installed disk and checks it: the Btrfs root subvolume, the
   services, boxes, the dotfiles, the first snapshot and its GRUB entry, the
   boxes images, a network connection, and that apk takes a snapshot first.
4. Boots snapshot 1 from GRUB (read-only, changes kept in RAM), rolls back
   to it, boots again and checks the package added in step 3 is gone.

Needs qemu-system-x86_64, OVMF (the ovmf package), xorriso, openssl and
python3-pexpect. The serial output goes to build/e2e-install.log.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

import pexpect

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LOG = os.path.join(ROOT, "build", "e2e-install.log")
OVMF_CODE = ["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd"]
OVMF_VARS = ["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd"]
ROOT_PASSWORD = "e2e-root"
USER = "tester"
LIVE = "/run/initramfs/live"


def say(msg):
    print(f"e2e-install: {msg}", flush=True)


def fail(msg):
    say(f"FAILED: {msg} (the whole console is in {LOG})")
    # The end of the console, in the job's own output too (escapes shown).
    try:
        with open(LOG, "rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(0, f.tell() - 6000))
            tail = f.read().decode(errors="replace")
        print("---- the end of the console ----")
        print(re.sub(r"[\x00-\x08\x0b-\x1f\x7f]", lambda m: f"<{ord(m.group()):02x}>", tail))
        print("--------------------------------")
    except OSError:
        pass
    sys.exit(1)


def first(paths):
    for p in paths:
        if os.path.exists(p):
            return p
    fail(f"none of these exist: {' '.join(paths)} (install ovmf)")


def accel():
    if os.access("/dev/kvm", os.R_OK | os.W_OK):
        return ["-accel", "kvm", "-cpu", "host"]
    say("no usable /dev/kvm: running without hardware virtualisation (slow)")
    return ["-accel", "tcg", "-cpu", "max"]


def password_hash(pw):
    return subprocess.run(["openssl", "passwd", "-6", pw], check=True,
                          capture_output=True, text=True).stdout.strip()


class VM:
    """One QEMU run on a serial console, typed into like a terminal."""

    def __init__(self, tmp, disk, vars_fd, iso=None):
        argv = [
            "-machine", "q35", *accel(), "-smp", "2", "-m", "4096", "-nographic",
            "-drive", f"if=pflash,format=raw,readonly=on,file={first(OVMF_CODE)}",
            "-drive", f"if=pflash,format=raw,file={vars_fd}",
            "-drive", f"file={disk},format=qcow2,if=virtio",
            "-netdev", "user,id=net", "-device", "virtio-net-pci,netdev=net",
        ]
        if iso:
            argv += ["-drive", f"file={iso},media=cdrom,readonly=on"]
        self.log = open(LOG, "ab")
        self.p = pexpect.spawn("qemu-system-x86_64", argv, logfile=self.log,
                               timeout=60, dimensions=(50, 200))

    def expect(self, pattern, timeout, what):
        try:
            return self.p.expect(pattern, timeout=timeout)
        except pexpect.TIMEOUT:
            fail(f"timed out waiting for {what}")
        except pexpect.EOF:
            fail(f"the VM stopped while waiting for {what}")

    def sh(self, cmd, timeout=120):
        """Runs a shell command; returns (exit status, output). The end
        marker is typed with quotes inside, so the typed line never matches."""
        self.p.sendline(f'{cmd}; echo "@@E""ND $?"')
        # The serial console ends lines with one or more \r before the \n.
        self.expect(r"@@END (\d+)\r*\n", timeout, f"'{cmd}'")
        out = self.p.before.decode(errors="replace")
        # Terminal codes (ash asks for the cursor position) and \r are noise.
        out = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", out).replace("\r", "")
        # Drop the echo of the typed line itself, up to its end marker.
        i = out.rfind('@@E""ND $?')
        out = out[i:].split("\n", 1)[1] if i >= 0 and "\n" in out[i:] else ""
        return int(self.p.match.group(1)), out.strip()

    def check(self, what, cmd, timeout=120, want=None):
        rc, out = self.sh(cmd, timeout)
        if rc != 0 or (want is not None and not re.search(want, out, re.M)):
            print(out)
            fail(f"{what}: '{cmd}' exited {rc}")
        say(f"ok: {what}")
        return out

    def login(self, timeout):
        self.expect(r"login: ", timeout, "the login prompt")
        self.p.sendline("root")
        self.expect(r"[Pp]assword: ", 30, "the password prompt")
        self.p.sendline(ROOT_PASSWORD)
        self.expect(r"# ", 60, "a root shell")
        self.sh("stty cols 1000 rows 50; export PS1='# '")

    def stop(self, cmd, timeout=300):
        self.p.sendline(cmd)
        self.expect(pexpect.EOF, timeout, f"the VM to stop after {cmd}")
        self.log.close()


def install(tmp, iso, disk, vars_fd):
    say("boot 1: the ISO, with UEFI firmware")
    vm = VM(tmp, disk, vars_fd, iso)
    # The installer starts on the serial console; ctrl+c closes it to a shell.
    end = time.monotonic() + 600
    while True:
        try:
            vm.p.expect("The installer closed", timeout=5)
            break
        except pexpect.TIMEOUT:
            if time.monotonic() > end:
                fail("the installer never started (or ctrl+c did not close it)")
            vm.p.send("\x03")
        except pexpect.EOF:
            fail("the VM stopped during the live boot")
    say("the installer started on the serial console and closed on ctrl+c")
    vm.expect(r"# ", 30, "the live system's shell")
    # A ctrl+c typed after the installer closed may still be on its way; give
    # the shell a moment, then start from a clean line with a sane terminal.
    time.sleep(3)
    vm.p.sendline("")
    vm.sh("stty sane; stty cols 1000 rows 50; export PS1='# '")
    vm.check("the boot medium is bound", f"mountpoint {LIVE} && ls {LIVE}/apks/x86_64/APKINDEX.tar.gz")
    choices = {
        "VOID_DISK": "/dev/vda", "VOID_STRATEGY": "whole", "VOID_ESP_MIB": "512",
        "VOID_SWAP_GIB": "1", "VOID_WIPE_CONFIRMED": "1", "VOID_HOSTNAME": "e2e",
        "VOID_TIMEZONE": "UTC", "VOID_LOCALE": "en_US.UTF-8", "VOID_EXTRA_LOCALES": "",
        "VOID_KEYMAP": "us", "VOID_XKB_LAYOUT": "us", "VOID_XKB_VARIANT": "",
        "VOID_XKB_OPTIONS": "", "VOID_USERNAME": USER, "VOID_FULLNAME": "Test User",
        "VOID_PASSWORD_HASH": password_hash("e2e-user"), "VOID_ROOT_MODE": "password",
        "VOID_ROOT_PASSWORD_HASH": password_hash(ROOT_PASSWORD),
        "VOID_OFFLINE_REPO": f"{LIVE}/apks", "VOID_ONLINE": "0",
        "VOID_DOTFILES_URL": "https://github.com/itsgjohn/dotfiles",
        "VOID_BOXES": "default", "VOID_SERIAL_CONSOLE": "1",
    }
    for k, v in choices.items():
        vm.sh(f"export {k}='{v}'")
    say("running the install backend (offline, whole disk)")
    t0 = time.monotonic()
    rc, out = vm.sh(f"sh {LIVE}/universal/backend/void-install-backend 2>&1 | tail -n 40", 3600)
    # The pipe hides the backend's status; its last line says it.
    if "@@DONE" not in out:
        print(out)
        fail("the install backend did not finish")
    say(f"installed in {int(time.monotonic() - t0)} s")
    vm.stop("poweroff")


def check_installed(tmp, disk, vars_fd):
    say("boot 2: the installed disk")
    vm = VM(tmp, disk, vars_fd)
    vm.login(600)
    vm.check("Alpine", "cat /etc/alpine-release")
    vm.check("the root is the Btrfs subvolume @", "findmnt -no SOURCE /", want=r"\[/@\]")
    vm.check("the login shell is BusyBox ash", f"getent passwd {USER} | cut -d: -f7", want=r"^/bin/(ash|sh)$")
    for s in ("udev", "dbus", "networkmanager", "seatd", "zram", "media", "automount"):
        vm.check(f"service {s} runs", f"rc-service {s} status")
    vm.check("zram swap", "grep -q zram /proc/swaps")
    vm.check("boxes and its templates", "ls /usr/local/bin/boxes /etc/boxes/templates/cli.box /etc/boxes/templates/desktop.box")
    vm.check("the dotfiles are a root-owned clone",
             "test -d /usr/local/share/dotfiles/.git && stat -c %u /usr/local/share/dotfiles", want=r"^0$")
    vm.check("the first snapshot", "snap list", want=r"fresh install")
    vm.check("its GRUB entry", "grep -c '@snapshots/1/snapshot' /boot/grub/grub.cfg")
    rc, images = vm.sh(f"su -l {USER} -c 'podman images --format {{{{.Repository}}}}:{{{{.Tag}}}}'", 300)
    say(f"boxes images {USER} sees: {images.split() if rc == 0 else 'podman failed: ' + images}")
    if rc != 0:
        fail("podman images failed for the administrator")
    if images.split():
        # A container from the shared store, as an account, writes its /etc.
        img = images.split()[0]
        vm.check(f"{USER} runs a container from the shared store",
                 f"su -l {USER} -c 'podman run --rm --network none {img} sh -c \"touch /etc/e2e && echo ran\"'",
                 600, want=r"^ran$")
    vm.check("a network connection (NetworkManager, DHCP)",
             "for i in $(seq 60); do ip -4 route | grep -q default && break; sleep 1; done; ip -4 route | grep default")
    # Boxes from the shared store, as the administrator: sudo works, and a
    # package installs (from Fedora's mirrors). The desktop box is made with
    # no question asked (this console is a terminal, so a question would
    # wait here), and says whose it is.
    vm.check(f"{USER} is in the boxes group", f"id -nG {USER}", want=r"\bboxes\b")
    if images.split():
        u = f"su -l {USER} -c"
        vm.check("make a cli box", f"{u} 'boxes create cli e2e --mine'", 900, want=r"yours only")
        vm.check("sudo works in the cli box", f"{u} 'boxes run e2e sudo -n true'")
        vm.check("sudo dnf installs a package in the cli box",
                 f"{u} 'boxes run e2e sudo dnf install -y -q --setopt=install_weak_deps=False tree'", 900)
        vm.check("the package runs", f"{u} 'boxes run e2e tree --version'")
        vm.check("make a shared cli box", f"{u} 'boxes create cli e2es --shared'", 900, want=r"shared with everyone")
        vm.check("sudo works in the shared box", f"{u} 'boxes run e2es sudo -n true'")
        vm.check("make the desktop box, with no question", f"{u} 'boxes create desktop desktop'", 900, want=r"yours only")
        vm.check("sudo works in the desktop box", f"{u} 'boxes run desktop sudo -n true'")
    vm.check("apk adds a package from Alpine's repositories", "apk add --no-progress tree", 600)
    vm.check("apk took a snapshot first", "snap list", want=r"apk: ")
    vm.check("the GRUB menu lists snapshot 2", "grep -c '@snapshots/2/snapshot' /boot/grub/grub.cfg")
    title = vm.check("snapshot 1's menu title",
                     "sed -n \"s/^[[:space:]]*menuentry '\\(Snapshot 1,[^']*\\)'.*/\\1/p\" /boot/grub/grub.cfg",
                     want=r"Snapshot 1,").splitlines()[-1]
    vm.check("next boot: snapshot 1", f"grub-reboot \"Snapshots (read-only)>{title}\"")
    vm.p.sendline("reboot")
    vm.log.flush()

    say("boot 3: snapshot 1, read-only")
    vm.login(600)
    vm.check("booted from snapshot 1", "cat /proc/cmdline", want=r"subvol=@snapshots/1/snapshot")
    vm.check("snap list marks it", "snap list", want=r"running now")
    vm.check("changes go to RAM", "touch /e2e-ram && ls /e2e-ram")
    vm.check("tree is not in snapshot 1", "! apk info -e tree")
    rc, _ = vm.sh("snap take 'should refuse'")
    if rc == 0:
        fail("snap take ran in a snapshot boot")
    say("ok: snap take refuses in a snapshot boot")
    vm.check("rollback to snapshot 1", "snap rollback 1", 300)
    vm.p.sendline("reboot")

    say("boot 4: after the rollback")
    vm.login(600)
    vm.check("booted from @ again", "cat /proc/cmdline", want=r"subvol=/?@( |$)")
    vm.check("tree is gone (rolled back)", "! apk info -e tree")
    vm.check("the system before the rollback is kept", "snap list", want=r"before rollback to 1")
    vm.check("the RAM change is gone", "! test -e /e2e-ram")
    vm.stop("poweroff")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    iso = os.path.abspath(sys.argv[1])
    if not os.path.isfile(iso):
        fail(f"no ISO at {iso}")
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    open(LOG, "wb").close()
    tmp = tempfile.mkdtemp(prefix="e2e-", dir=os.path.dirname(iso))
    try:
        disk = os.path.join(tmp, "disk.qcow2")
        subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2", disk, "24G"], check=True)
        vars_fd = os.path.join(tmp, "OVMF_VARS.fd")
        shutil.copy(first(OVMF_VARS), vars_fd)
        install(tmp, iso, disk, vars_fd)
        check_installed(tmp, disk, vars_fd)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    say("passed")


if __name__ == "__main__":
    main()
