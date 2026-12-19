# Make a change and build a new ISO

The loop is always the same:

```
edit a file  →  run the quick checks  →  get a new ISO  →  try it  →  flash it
```

You can get the new ISO in two ways:

- **Let GitHub build it** (easiest): push your change, wait, download the
  ISO. GitHub also installs it in a virtual machine and tells you whether the
  installed system works. Your own PC only needs `git`. See
  [03-github.md](03-github.md).
- **Build it on your own PC**: needs the setup below and Podman (or Docker).

The quick checks take a few minutes. Run them before you push, so you find
mistakes early. GitHub runs them too, so nothing broken gets built either way.

---

## One-time setup on your PC (Fedora)

### 1. Packages

```sh
sudo dnf install git podman python3 python3-pexpect python3-pyte \
    qemu-system-x86-core qemu-img edk2-ovmf xorriso ShellCheck dash \
    btrfs-progs openssl curl
```

| Package | Why |
| --- | --- |
| `git` | Version history, and sending changes to GitHub |
| `podman` | Runs the Alpine container the ISO is built in |
| `python3`, `python3-pexpect`, `python3-pyte` | The VM tests type into the installer and read its screen |
| `qemu-system-x86-core`, `qemu-img`, `edk2-ovmf` | Run the ISO in a VM (UEFI) |
| `xorriso` | Reads files out of ISO images |
| `ShellCheck`, `dash` | Check shell scripts for mistakes |
| `btrfs-progs` | The snapshot tests |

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
zig build test --cache-dir /tmp/zig-cache       # the installer tests
sh dev/test-backend.sh                          # backend tests
SH=dash sh dev/test-backend.sh                  # the same, with a stricter shell
sudo sh dev/test-snap.sh                        # snapshots, on a Btrfs image file
```

If you changed a shell script, also check it:

```sh
shellcheck -s sh path/to/script.sh
dash -n path/to/script.sh
```

`dev/test-boxes.sh` tests `boxes` with the real images and rootless Podman;
the Test boxes workflow on GitHub runs it.

**Always add `--cache-dir /tmp/zig-cache`** to Zig commands. Without it, Zig
leaves a `.zig-cache/` folder inside the project.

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
sh installer/iso/build-iso.sh
```

It needs internet (Alpine's package mirror and GitHub). It ends with
`alpine-build: ISO: /…/build/universal-installer.iso (N MiB)`, or with an
`alpine-build: …` error. The usual causes:

- **A package name was wrong or was removed from Alpine.** The output names
  it. Fix `system/packages.txt` or `installer/iso/live-packages.txt`.
- **The network was slow or down.** Run it again.
- **Alpine's ISO tool changed.** Read the error near the end.

Options, as environment variables: `CONTAINER_ENGINE` (`docker` or
`podman`; default docker when it is installed), `DOTFILES_URL` (the dotfiles copied onto the ISO), `VOID_BUILD_DIR`
(default `build`). An ISO built this way has no box images on it; the
installed system pulls them at the first boot. To put them on, run
`sh installer/iso/get-boxes-image.sh build/system` first and build with
`--system build/system`.

Packages are not pinned: every build takes the newest Alpine 3.25 packages.
Delete `build/` whenever you like; it only holds generated files.

## Step 4: try it in a VM first (recommended)

The two tests GitHub runs work on your PC too:

```sh
python3 installer/iso/smoke-iso.py build/universal-installer.iso    # the screens
python3 installer/iso/e2e-install.py build/universal-installer.iso  # a full install
```

Or by hand, with a window:

```sh
qemu-img create -f qcow2 /tmp/test-disk.qcow2 24G
cp /usr/share/edk2/ovmf/OVMF_VARS.fd /tmp/vars.fd
qemu-system-x86_64 -accel kvm -machine q35 -m 4096 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=/tmp/vars.fd \
  -drive file=/tmp/test-disk.qcow2,if=virtio \
  -cdrom build/universal-installer.iso -vga virtio
```

(The window needs `qemu-ui-gtk qemu-device-display-virtio-vga`.) After the
install, run the same command without the `-cdrom …` line to boot the new
system. GNOME Boxes works too: choose the ISO and make sure the firmware is
**UEFI**.

## Step 5: flash it to a USB stick

- **Easiest:** Fedora Media Writer → "Select .iso file" → pick the ISO → your
  stick.
- **Terminal:** first find your stick with `lsblk`. **Check twice:** writing to
  the wrong device erases it.

  ```sh
  sudo dd if=universal-installer.iso of=/dev/sdX bs=4M status=progress oflag=sync
  ```

Then boot the computer from the stick:

1. Open the boot menu (often F12, F11 or Esc while the computer starts).
2. Choose the USB stick's **UEFI** entry. The installer refuses old BIOS mode.
3. **Secure Boot must be off**, or GRUB won't start.
4. The installer appears by itself. Answer the questions. On Review choose
   Yes. If the disk isn't empty, type `ERASE` when asked.
5. When it says done, remove the stick and reboot.
6. Log in on the text screen. The desktop box starts and opens a console.

"Whole disk" erases the chosen disk completely. "Custom" keeps your existing
partitions (for example Windows). You pick an EFI partition and a root
partition, and only the root partition is formatted.

## Running the backend by hand (advanced)

On the live USB, on screen 2 (Ctrl+Alt+F2, user `root`, no password), you can
run the install without the screens. **This erases the disk you name.**

```sh
export VOID_DISK=/dev/sda VOID_STRATEGY=whole VOID_WIPE_CONFIRMED=1 \
  VOID_HOSTNAME=test VOID_TIMEZONE=Europe/Berlin VOID_KEYMAP=us \
  VOID_LOCALE=en_US.UTF-8 VOID_XKB_LAYOUT=us \
  VOID_USERNAME=me VOID_FULLNAME="Me" \
  VOID_PASSWORD_HASH="$(openssl passwd -6 mypassword)" VOID_ROOT_MODE=locked \
  VOID_OFFLINE_REPO=/run/initramfs/live/apks VOID_ONLINE=0 \
  VOID_DOTFILES_URL= VOID_BOXES=default
/run/initramfs/live/universal/backend/void-install-backend 2>&1 | tee /tmp/install.log
```

The full list of `VOID_…` variables is in `installer/README.md`.
`installer/iso/e2e-install.py` does exactly this in a VM.

## When an install fails

The installer shows the error and saves the log to
`/var/log/void-install.log` on the live system. Switch to screen 2 to read it.
The line before the error names the step, for example
`[configure] error: …`. That tells you which `backend/hooks/` file to look at.
