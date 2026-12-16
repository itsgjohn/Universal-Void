#!/usr/bin/env python3
"""Checks a built installer ISO.

    python3 installer/iso/smoke-iso.py build/void-installer.iso

1. Contents: the live system carries boxes (setup/boxes/install.sh) and, when
   the build saved one, the boxes image (setup/images/).
2. Boot: starts the ISO in QEMU on a serial console, where the installer runs
   by itself, and steps through it (welcome, keyboard, locale, time zone,
   network, dotfiles) until the Boxes step shows its image choices. Nothing
   is installed: it stops there.

Needs xorriso, qemu-system-x86_64, python3-pexpect, python3-pyte and root or sudo (it
loop-mounts the live system read-only). The serial output goes to build/iso-smoke.log.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

import pexpect
import pyte

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LOG = os.path.join(ROOT, "build", "iso-smoke.log")
SETUP = "/usr/lib/void-installer/backend/setup"

def say(msg):
    print(f"smoke-iso: {msg}", flush=True)


SCREEN = None  # the Screen being read, to show its end when a check fails


def fail(msg):
    say(f"FAILED: {msg}")
    if SCREEN is not None:
        print("---- the screen ----")
        print(SCREEN.text())
        print("--------------------")
    sys.exit(1)


def run(argv, **kw):
    return subprocess.run(argv, check=True, capture_output=True, text=True, **kw).stdout


def extract(iso, inside, dest):
    run(["xorriso", "-osirrox", "on", "-indev", iso, "-extract", inside, dest])


# ── 1. contents ──────────────────────────────────────────────────────────────

def sudo(argv):
    return run(argv if os.geteuid() == 0 else ["sudo", *argv])


def check_contents(iso, tmp):
    """Mounts the live system read-only (loop devices, so root or sudo) and
    looks for boxes and its image."""
    os.makedirs(tmp, exist_ok=True)
    sq = os.path.join(tmp, "squashfs.img")
    extract(iso, "/LiveOS/squashfs.img", sq)
    outer = os.path.join(tmp, "outer")
    inner = os.path.join(tmp, "inner")
    os.makedirs(outer)
    os.makedirs(inner)
    mounted = []
    try:
        sudo(["mount", "-o", "loop,ro", sq, outer])
        mounted.append(outer)
        root = outer
        if not os.path.isdir(os.path.join(outer, "usr")):
            # dracut's live layout: a filesystem image (ext3fs.img or
            # rootfs.img) inside the squashfs.
            imgs = sorted(glob.glob(os.path.join(outer, "LiveOS", "*.img")))
            if not imgs:
                fail(f"no system in the squashfs; it holds: {' '.join(sorted(os.listdir(outer)))}")
            sudo(["mount", "-o", "loop,ro", imgs[0], inner])
            mounted.append(inner)
            root = inner
        setup = root + SETUP
        if not os.path.isdir(setup):
            found = subprocess.run(["sudo", "find", root, "-maxdepth", "6", "-name", "setup",
                                    "-path", "*void-installer*"], capture_output=True, text=True).stdout
            fail(f"the live system has no {SETUP}; setup folders found: {found.strip() or 'none'}")
        for name in ("install.sh", "boxes", "boxes.conf", "templates/cli.box", "helpers/vm"):
            if not os.path.exists(os.path.join(setup, "boxes", name)):
                fail(f"the live system has no {SETUP}/boxes/{name}; "
                     f"setup holds: {' '.join(sorted(os.listdir(setup)))}")
        say(f"boxes is on the ISO ({SETUP}/boxes)")
        tar = os.path.join(setup, "images", "podman-image.oci.tar")
        if os.path.exists(tar):
            with open(os.path.join(setup, "images", "podman-image.ref")) as f:
                ref = f.read().strip()
            mib = os.path.getsize(tar) // (1024 * 1024)
            say(f"the boxes image is on the ISO: {ref} ({mib} MiB)")
        else:
            say("the ISO carries no boxes image (installs download it later)")
    finally:
        for m in reversed(mounted):
            subprocess.run(["sudo", "umount", m])
        os.remove(sq)


# ── 2. boot to the Boxes step ────────────────────────────────────────────────

def accel():
    if os.access("/dev/kvm", os.R_OK | os.W_OK):
        return ["-accel", "kvm", "-cpu", "host"]
    say("no usable /dev/kvm: booting without hardware virtualisation (slow)")
    return ["-accel", "tcg", "-cpu", "max"]


class Screen:
    """The VM's serial console as a terminal (pyte), read as output comes.
    The installer sees no size on a serial line and draws 80x24."""

    def __init__(self, vm):
        self.vm = vm
        self.data = b""
        self.term = pyte.Screen(80, 24)
        self.stream = pyte.ByteStream(self.term)

    def pump(self, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            try:
                got = self.vm.read_nonblocking(65536, timeout=0.5)
            except pexpect.TIMEOUT:
                continue
            except pexpect.EOF:
                fail("the VM stopped")
            self.data += got
            self.stream.feed(got)

    def text(self):
        return "\n".join(line.rstrip() for line in self.term.display)

    def shows(self, text):
        flat_screen = re.sub(r"\s+", " ", self.text())
        return re.sub(r"\s+", " ", text) in flat_screen

    def wait(self, text, seconds, poke=None, every=5):
        """Waits until the screen shows text; sends poke every few seconds
        while waiting."""
        end = time.monotonic() + seconds
        last = time.monotonic()
        while time.monotonic() < end:
            self.pump(1)
            if self.shows(text):
                return True
            if poke is not None and time.monotonic() - last >= every:
                self.vm.send(poke)
                last = time.monotonic()
        return False

    def press(self, key):
        self.vm.send(key)
        self.pump(1)


def boot(iso, tmp):
    kernel = os.path.join(tmp, "vmlinuz")
    initrd = os.path.join(tmp, "initrd")
    extract(iso, "/boot/vmlinuz", kernel)
    extract(iso, "/boot/initrd", initrd)
    label = "VOID_LIVE"
    for line in run(["xorriso", "-indev", iso, "-pvd_info"]).splitlines():
        if line.startswith("Volume Id"):
            label = line.split(":", 1)[1].strip()
    disk = os.path.join(tmp, "disk.qcow2")
    run(["qemu-img", "create", "-q", "-f", "qcow2", disk, "20G"])
    argv = [
        "-machine", "q35", *accel(), "-smp", "2", "-m", "4096", "-nographic",
        "-kernel", kernel, "-initrd", initrd,
        "-append", f"root=live:CDLABEL={label} ro init=/sbin/init rd.luks=0 rd.md=0 rd.dm=0 "
                   "loglevel=4 vconsole.keymap=us locale.LANG=en_US.UTF-8 console=ttyS0,115200",
        "-drive", f"file={iso},media=cdrom,readonly=on",
        "-drive", f"file={disk},format=qcow2,if=virtio",
        "-netdev", "user,id=net", "-device", "virtio-net-pci,netdev=net",
    ]
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    log = open(LOG, "wb")
    say("booting the ISO; the installer starts on the serial console")
    vm = pexpect.spawn("qemu-system-x86_64", argv, logfile=log, dimensions=(30, 112))
    global SCREEN
    s = SCREEN = Screen(vm)
    try:
        # The intro animation ends on a key; then the welcome box.
        if not s.wait("Thank you for installing Void", 600, poke="x"):
            fail("the installer's welcome screen never showed")
        say("welcome screen")
        s.pump(3)
        # enter continues; pressed again if the welcome was still moving in.
        s.press("\r")
        if not s.wait("Keyboard layout", 60, poke="\r", every=10):
            fail("the 'Keyboard layout' step never showed")
        for title, nxt in [
            ("Keyboard layout", "System locale"),
            ("System locale", "Time zone"),
            ("Time zone", "Network"),
            ("Network", "Dotfiles"),
            ("Dotfiles", "Pick the image"),
        ]:
            say(f"step: {title}")
            s.pump(1)
            s.press("\r")
            if s.wait(nxt, 20):
                continue
            if title == "Network":
                s.press("s")  # not connected: continue without a network
                if s.wait(nxt, 20):
                    continue
            fail(f"enter on '{title}' did not lead to '{nxt}'")
        if not s.shows("Default image"):
            fail("the Boxes step shows no default image choice")
        say("step: Boxes")
        print(s.text())
        # 2 picks "My own image"; enter opens its text box; esc goes back.
        s.press("2")
        if not s.wait("▸ My own image", 10):
            fail("2 did not pick 'My own image'")
        s.press("\r")
        if not s.wait("Image name, for example", 10):
            fail("enter on 'My own image' did not ask for an image name")
        print(s.text())
        s.press("\x1b")
        if not s.wait("▸ My own image", 10):
            fail("esc did not go back to the image choices")
        say("own image: asks for a name, and esc goes back")
        say("the Boxes step reached; stopping before anything is installed")
    finally:
        vm.terminate(force=True)
        log.close()


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    iso = os.path.abspath(sys.argv[1])
    if not os.path.isfile(iso):
        fail(f"no ISO at {iso}")
    tmp = tempfile.mkdtemp(prefix="smoke-iso-", dir=os.path.dirname(iso))
    try:
        check_contents(iso, os.path.join(tmp, "contents"))
        boot(iso, tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    say("passed")


if __name__ == "__main__":
    main()
