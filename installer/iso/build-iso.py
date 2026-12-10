#!/usr/bin/env python3
"""build-iso.py: builds the installer's live ISO, build/void-installer.iso.

Run it from the repository root (the folder holding installer/ and system/),
after `sh installer/iso/get-stock-iso.sh`:

    python3 installer/iso/build-iso.py [--keep] [--system DIR]

The four steps:
  1. Compile the installer (Zig, ReleaseSafe) and download the newest
     void-mklive.
  2. Pack everything the build needs into one tar file: the installer,
     backend/, system/, the scripts and overlay/ here, the
     licences and void-mklive.
  3. Boot a helper VM from Void's stock live ISO, log in on its serial
     console, unpack the tar and run guest-build.sh (download every package,
     make the repository, run mklive).
  4. Save the ISO the VM wrote out as build/void-installer.iso.

It prints "ISO BUILD: pass <iso> <size> MiB" or "ISO BUILD: fail <why>"; the
VM's whole console goes to build/iso-build.log. The download disk
build/cache/iso-build.qcow2 is deleted after a good build (unless --keep) and
kept after a failed one, so a retry does not download everything again.

VOID_BUILD_DIR=/some/folder puts build/ elsewhere. VOID_BUILD_TIMEOUT sets how
many seconds the VM may take (default 7200; without KVM it is much slower).
"""
import argparse
import glob
import io
import os
import shutil
import subprocess
import sys
import tarfile
import time
import urllib.request

import pexpect

HERE = os.path.dirname(os.path.abspath(__file__))
INSTALLER = os.path.dirname(HERE)
ROOT = os.path.dirname(INSTALLER)
MKLIVE_URL = "https://github.com/void-linux/void-mklive/archive/refs/heads/master.tar.gz"
PASSWORD = "voidlinux"  # the stock live ISO's root password
PROMPT = "#__VOIDBUILD__# "


class BuildError(Exception):
    pass


def say(msg):
    print(f"build-iso: {msg}", flush=True)


def run(argv, cwd=None):
    """Runs a command, its output going to the log; fails the build on error."""
    with open(LOG, "ab") as log:
        log.write(f"\n$ {' '.join(argv)}\n".encode())
        log.flush()
        r = subprocess.run(argv, cwd=cwd, stdout=log, stderr=subprocess.STDOUT)
    if r.returncode != 0:
        raise BuildError(f"{argv[0]} failed (exit {r.returncode}); see {LOG}")


# ── step 1 ──

def build_installer(build):
    say("compiling the installer (zig, ReleaseSafe)")
    prefix = os.path.join(build, "zig-out")
    run(["zig", "build", "-Doptimize=ReleaseSafe", "--cache-dir", "/tmp/zig-cache",
         "--prefix", prefix], cwd=INSTALLER)
    return os.path.join(prefix, "bin", "void-installer")


def fetch_mklive(cache):
    say("downloading the newest void-mklive")
    path = os.path.join(cache, "void-mklive.tar.gz")
    with urllib.request.urlopen(MKLIVE_URL, timeout=120) as r, open(path + ".part", "wb") as f:
        shutil.copyfileobj(r, f)
    os.replace(path + ".part", path)
    return path


# ── step 2 ──

def pack(build, exe, system, mklive):
    """The tar the helper VM unpacks at /in (see guest-build.sh)."""
    say("packing the build input")
    path = os.path.join(build, "iso-input.tar")

    def clean(info):
        info.uid = info.gid = 0
        info.uname = info.gname = "root"
        if info.isdir():
            info.mode = 0o755
        else:
            info.mode = 0o755 if info.mode & 0o111 else 0o644
        return info

    with tarfile.open(path, "w", format=tarfile.GNU_FORMAT) as tar:
        tar.add(exe, "void-installer", filter=clean)
        tar.add(os.path.join(INSTALLER, "backend"), "backend", filter=clean)
        tar.add(system, "system", filter=clean)
        for name in ("LICENSE", "NOTICE", "licenses"):
            tar.add(os.path.join(INSTALLER, name), name, filter=clean)
        for name in ("guest-build.sh", "postsetup.sh", "live-packages.txt", "overlay"):
            tar.add(os.path.join(HERE, name), "iso/" + name, filter=clean)
        # void-mklive, its top folder renamed to void-mklive/.
        with tarfile.open(mklive, "r:gz") as src:
            for m in src.getmembers():
                parts = m.name.split("/", 1)
                if len(parts) < 2 or not parts[1] or m.issym() or m.islnk():
                    if m.issym() and len(parts) == 2:
                        m = clean(m)
                        m.name = "void-mklive/" + parts[1]
                        tar.addfile(m)
                    continue
                data = src.extractfile(m) if m.isfile() else None
                m.name = "void-mklive/" + parts[1]
                tar.addfile(clean(m), data)
    # A disk image must be a whole number of sectors; tar already is.
    return path


# ── step 3 ──

def stock_iso(cache):
    isos = sorted(glob.glob(os.path.join(cache, "void-live-x86_64-*-base.iso")))
    if not isos:
        raise BuildError("no stock ISO in build/cache; run: sh installer/iso/get-stock-iso.sh")
    return isos[-1]


def helper_boot(cache, iso):
    """The stock ISO's kernel, initrd and volume label, for -kernel/-initrd."""
    kernel = os.path.join(cache, "helper-vmlinuz")
    initrd = os.path.join(cache, "helper-initrd")
    for f in (kernel, initrd):
        if os.path.exists(f):
            os.remove(f)
    run(["xorriso", "-osirrox", "on", "-indev", iso,
         "-extract", "/boot/vmlinuz", kernel, "-extract", "/boot/initrd", initrd])
    out = subprocess.run(["xorriso", "-indev", iso, "-pvd_info"], capture_output=True, text=True).stdout
    label = "VOID_LIVE"
    for line in out.splitlines():
        if line.startswith("Volume Id"):
            label = line.split(":", 1)[1].strip()
    return kernel, initrd, label


def accel():
    if os.access("/dev/kvm", os.R_OK | os.W_OK):
        return ["-accel", "kvm", "-cpu", "host"]
    say("no usable /dev/kvm: the helper VM runs without hardware virtualisation (much slower)")
    return ["-accel", "tcg", "-cpu", "max"]


def helper_argv(kernel, initrd, label, iso, work, tar, out):
    """QEMU's arguments: the stock ISO on a serial console, the three disks."""
    smp = str(min(4, os.cpu_count() or 1))
    return [
        "-machine", "q35", *accel(), "-smp", smp, "-m", "6144", "-nographic",
        "-kernel", kernel, "-initrd", initrd,
        "-append", f"root=live:CDLABEL={label} ro init=/sbin/init rd.luks=0 rd.md=0 rd.dm=0 "
                   "loglevel=4 vconsole.keymap=us locale.LANG=en_US.UTF-8 console=ttyS0,115200",
        "-drive", f"file={iso},media=cdrom,readonly=on",
        "-drive", f"file={work},format=qcow2,if=none,id=work,discard=unmap",
        "-device", "virtio-blk-pci,drive=work,serial=voidwork",
        "-drive", f"file={tar},format=raw,if=none,id=input,readonly=on",
        "-device", "virtio-blk-pci,drive=input,serial=voidinput",
        "-drive", f"file={out},format=raw,if=none,id=out",
        "-device", "virtio-blk-pci,drive=out,serial=voidout",
        "-netdev", "user,id=net", "-device", "virtio-net-pci,netdev=net",
    ]


def run_helper(build, cache, iso, tar, keep_disk):
    kernel, initrd, label = helper_boot(cache, iso)
    work = os.path.join(cache, "iso-build.qcow2")
    if not os.path.exists(work):
        run(["qemu-img", "create", "-q", "-f", "qcow2", work, "40G"])
    out = os.path.join(build, "iso-out.img")
    with open(out, "wb") as f:
        f.truncate(6 * 1024 ** 3)  # sparse; the ISO is about 3 GB
    argv = helper_argv(kernel, initrd, label, iso, work, tar, out)
    timeout = int(os.environ.get("VOID_BUILD_TIMEOUT", "7200"))
    say(f"booting the helper VM ({os.path.basename(iso)}); this takes a while")
    log = open(LOG, "ab")
    vm = pexpect.spawn("qemu-system-x86_64", argv, timeout=600, logfile=log)
    try:
        vm.expect("login:", timeout=900)
        vm.sendline("root")
        vm.expect("assword:")
        vm.sendline(PASSWORD)
        vm.expect("#")
        vm.sendline(f"PS1='{PROMPT}'")
        vm.expect_exact(PROMPT)
        say("logged in; running guest-build.sh (downloads, repository, mklive)")
        vm.sendline("mkdir -p /in && tar -xf /dev/disk/by-id/virtio-voidinput -C /in && "
                    "sh /in/iso/guest-build.sh 2>&1")
        started = time.monotonic()
        i = vm.expect([r"@@ISO_OK (\d+)\r*\n", r"@@ISO_FAIL ([^\r\n]*)\r*\n"], timeout=timeout)
        if i == 1:
            raise BuildError("guest-build.sh: " + vm.match.group(1).decode(errors="replace"))
        size = int(vm.match.group(1))
        say(f"the VM built the ISO in {int(time.monotonic() - started) // 60} min")
        vm.expect_exact(PROMPT)
        vm.sendline("poweroff")
        vm.expect(pexpect.EOF, timeout=300)
    except pexpect.TIMEOUT:
        raise BuildError(f"the helper VM timed out; see {LOG}")
    except pexpect.EOF:
        raise BuildError(f"the helper VM stopped unexpectedly; see {LOG}")
    finally:
        if vm.isalive():
            vm.terminate(force=True)
        log.close()
    # ── step 4 ──
    iso_out = os.path.join(build, "void-installer.iso")
    with open(out, "r+b") as f:
        f.truncate(size)
    os.replace(out, iso_out)
    if not keep_disk:
        os.remove(work)
    return iso_out


def main():
    global LOG
    ap = argparse.ArgumentParser(description="Build the installer's live ISO.")
    ap.add_argument("--keep", action="store_true",
                    help="keep the downloaded packages (build/cache/iso-build.qcow2) for the next build")
    ap.add_argument("--system", default=os.path.join(ROOT, "system"),
                    help="the system/ folder to put on the ISO (default: system/ beside installer/)")
    args = ap.parse_args()

    build = os.environ.get("VOID_BUILD_DIR") or os.path.join(ROOT, "build")
    cache = os.path.join(build, "cache")
    os.makedirs(cache, exist_ok=True)
    LOG = os.path.join(build, "iso-build.log")
    open(LOG, "wb").close()
    tar = None
    try:
        system = os.path.abspath(args.system)
        if not os.path.isfile(os.path.join(system, "packages.txt")):
            raise BuildError(f"{system} is not a system/ folder (no packages.txt); use --system")
        for tool in ("zig", "qemu-system-x86_64", "qemu-img", "xorriso"):
            if not shutil.which(tool):
                raise BuildError(f"{tool} is not installed (see docs/02-make-a-change-and-build-an-iso.md)")
        iso = stock_iso(cache)
        exe = build_installer(build)
        mklive = fetch_mklive(cache)
        tar = pack(build, exe, system, mklive)
        out = run_helper(build, cache, iso, tar, args.keep)
        print(f"ISO BUILD: pass {os.path.relpath(out)} {os.path.getsize(out) // 1024 ** 2} MiB")
        return 0
    except BuildError as e:
        print(f"ISO BUILD: fail {e}")
        return 1
    finally:
        if tar and os.path.exists(tar):
            os.remove(tar)
        leftover = os.path.join(build, "iso-out.img")
        if os.path.exists(leftover):
            os.remove(leftover)


LOG = None

if __name__ == "__main__":
    sys.exit(main())
