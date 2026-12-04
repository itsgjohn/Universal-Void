# Make a change and build a new ISO

The loop is always the same:

```
edit a file  →  run the quick checks  →  get a new ISO  →  try it  →  flash it
```

You can get the new ISO in two ways:

- **Let GitHub build it** (easiest): push your change, wait about an hour,
  download the ISO. Your own PC only needs `git`. See [03-github.md](03-github.md).
- **Build it on your own PC**: needs the setup below, about 15 GB of free
  space, and 30 to 60 minutes.

The quick checks take a minute or two. Run them before you push, so you find
mistakes before GitHub spends an hour on them. GitHub runs them too, so
nothing broken gets built either way.

---

## One-time setup on your PC (Fedora)

### 1. Packages

```sh
sudo dnf install git python3 python3-pexpect qemu-system-x86-core qemu-img \
    xorriso ShellCheck dash curl
```

| Package | Why |
| --- | --- |
| `git` | Version history, and sending changes to GitHub |
| `python3`, `python3-pexpect` | `build-iso.py` is Python; pexpect types into the helper VM's console |
| `qemu-system-x86-core`, `qemu-img` | Runs the helper VM, and to try the ISO yourself |
| `xorriso` | Reads files out of ISO images |
| `ShellCheck`, `dash` | Check shell scripts for mistakes |

### 2. Hardware virtualisation (KVM)

Check with `ls -l /dev/kvm`. If it's missing, turn on virtualisation (VT-x or
AMD-V) in your BIOS settings. Then add yourself to the `kvm` group:
`sudo usermod -aG kvm $USER`, and log out and back in.

### 3. Zig 0.17.1

The installer only compiles with **exactly** Zig 0.17.1. Zig changes a lot
between versions.

```sh
curl -LO https://ziglang.org/download/0.17.1/zig-x86_64-linux-0.17.1.tar.xz
echo "3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a  zig-x86_64-linux-0.17.1.tar.xz" | sha256sum -c -
sudo tar -xf zig-x86_64-linux-0.17.1.tar.xz -C /opt
sudo ln -sf /opt/zig-x86_64-linux-0.17.1/zig /usr/local/bin/zig
zig version          # must print 0.17.1
```

### 4. Get the code

If it's already on GitHub: `git clone https://github.com/<you>/<repo>.git`.

---

## Step 1: edit

Open the file you want in any text editor.
[04-easy-changes.md](04-easy-changes.md) lists the common changes, and
[files/](files/README.md) explains every file.

## Step 2: the quick checks

Run these from the `installer/` folder:

```sh
cd installer
zig fmt --check .                               # Zig code layout (fix: zig fmt .)
zig build test --cache-dir /tmp/zig-cache       # ~155 installer tests
sh dev/test-backend.sh                          # backend tests
SH=dash sh dev/test-backend.sh                  # the same, with a stricter shell
```

If you changed a shell script, also check it:

```sh
shellcheck -s sh path/to/script.sh
dash -n path/to/script.sh
```

**Always add `--cache-dir /tmp/zig-cache`** to Zig commands. Without it, Zig
leaves a `.zig-cache/` folder inside the project. Git ignores it, but it's
clutter.

### When a test fails because you changed a screen on purpose

Some tests compare whole screens with saved copies in
`installer/testdata/golden/`. If you changed how a screen looks on purpose,
those tests fail. Save the new look as the expected one:

```sh
VOID_UPDATE_GOLDEN=1 zig build test --cache-dir /tmp/zig-cache
git diff testdata/golden          # check that only what you meant changed
```

### See your screen change without installing anything

```sh
sh dev/demo.sh
```

This runs the real installer against a **fake** disk file, with a fake
backend that only pretends to install. It's safe on your own PC. Quit with
`q`. To print every screen as text instead:

```sh
zig build run --cache-dir /tmp/zig-cache --prefix /tmp/zig-out -- snapshot | less -R
```

⚠️ Never run the built `void-installer` program directly on your own PC. It
would see your real disks.

## Step 3a: build the ISO on GitHub

Commit and push (see [03-github.md](03-github.md)):

```sh
git add -A
git commit -m "Add htop to the installed system"
git push
```

Then download the ISO from the Actions tab when the run turns green.

## Step 3b: or build the ISO on your PC

From the repository root (the folder that contains `installer/` and `system/`):

```sh
sh installer/iso/get-stock-iso.sh                 # once: Void's official ISO (1 GB)
timeout 7500 python3 installer/iso/build-iso.py   # 30-60 minutes, needs internet
```

It ends with `ISO BUILD: pass build/void-installer.iso 2784 MiB`, or with
`ISO BUILD: fail`. If it fails, read the end of `build/iso-build.log`. The
usual causes:

- **A package name was wrong or was removed from Void.** The log names it.
  Fix `system/packages.txt`.
- **The network was slow or down.** Run it again. Add `--keep` to reuse what
  was already downloaded.
- **Void's ISO tool changed.** Read the error near the end of the log.

Nothing is pinned to old versions: every build takes the newest Void packages,
the newest void-mklive and the newest Noctalia. That's usually what you want,
but it means a build can break because something upstream changed.

The download disk `build/cache/iso-build.qcow2` is deleted after a good build
and kept after a failed one. Delete `build/` whenever you like; it only holds
generated files.

## Step 4: try it in a VM first (recommended)

This catches mistakes before you touch a real computer.

```sh
qemu-img create -f qcow2 /tmp/test-disk.qcow2 20G
cp /usr/share/edk2/ovmf/OVMF_VARS.fd /tmp/vars.fd
qemu-system-x86_64 -accel kvm -machine q35 -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=/tmp/vars.fd \
  -drive file=/tmp/test-disk.qcow2,if=virtio \
  -cdrom build/void-installer.iso -vga virtio
```

(Needs `sudo dnf install edk2-ovmf qemu-ui-gtk qemu-device-display-virtio-vga`
for the UEFI firmware and the window.) After the install, run the same command
without the `-cdrom …` line to boot the new system. GNOME Boxes works too:
choose the ISO and make sure the firmware is **UEFI**.

## Step 5: flash it to a USB stick

- **Easiest:** Fedora Media Writer → "Select .iso file" → pick the ISO → your
  stick.
- **Terminal:** first find your stick with `lsblk`. **Check twice:** writing to
  the wrong device erases it.

  ```sh
  sudo dd if=void-installer.iso of=/dev/sdX bs=4M status=progress oflag=sync
  ```

Then boot the computer from the stick:

1. Open the boot menu (often F12, F11 or Esc while the computer starts).
2. Choose the USB stick's **UEFI** entry. The installer refuses old BIOS mode.
3. **Secure Boot must be off**, or GRUB won't start.
4. The installer appears by itself. Answer the questions. On Review choose
   Yes. If the disk isn't empty, type `ERASE` when asked.
5. When it says done, remove the stick and reboot.
6. Log in on the text screen. Mango and Noctalia start by themselves.

"Whole disk" erases the chosen disk completely. "Custom" keeps your existing
partitions (for example Windows). You pick an EFI partition and a root
partition, and only the root partition is formatted.

## Running the backend by hand (advanced)

On the live USB, on screen 2 (Ctrl+Alt+F2, user `root`, password `voidlinux`),
you can run the install without the screens. **This erases the disk you
name.**

```sh
export VOID_DISK=/dev/sda VOID_STRATEGY=whole VOID_WIPE_CONFIRMED=1 \
  VOID_HOSTNAME=test VOID_TIMEZONE=Europe/Berlin VOID_KEYMAP=us \
  VOID_LOCALE=en_US.UTF-8 VOID_XKB_LAYOUT=us \
  VOID_USERNAME=me VOID_FULLNAME="Me" \
  VOID_PASSWORD_HASH="$(openssl passwd -6 mypassword)" VOID_ROOT_MODE=locked \
  VOID_OFFLINE_REPO=/run/initramfs/live/void/repo VOID_ONLINE=0 \
  VOID_FONT_PACKAGES=dejavu-fonts-ttf VOID_DOTFILES_URL=
/usr/lib/void-installer/backend/void-install-backend 2>&1 | tee /tmp/install.log
```

The full list of `VOID_…` variables is in `installer/README.md`.

## When an install fails

The installer shows the error and saves the log to
`/var/log/void-install.log` on the live system. Switch to screen 2 to read it.
The line before the error names the step, for example
`[configure] error: …`. That tells you which `backend/hooks/` file to look at.
