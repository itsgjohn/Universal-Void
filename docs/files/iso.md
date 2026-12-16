# `installer/iso/`: building the live ISO

### `get-stock-iso.sh`
- **What:** POSIX shell script.
- **Does:** Downloads Void's newest official live ISO (x86_64, glibc,
  "base", about 1 GB) into `build/cache/`, and checks its SHA-256 against
  Void's list. If the file is already there, it only checks it again. This
  ISO is the helper system the build boots.
- **Learn:** POSIX sh, `curl`, checksums.
- **Related:** `build-iso.py` (needs the file), the GitHub workflow (runs it).
- **Easy change:** The mirror URL on line 13, if Void's main mirror is slow
  for you.

### `get-boxes-image.sh`
- **What:** A POSIX shell script, run by the build workflow before
  `build-iso.py`.
- **Does:** Copies `system/` to `build/system` and saves the default boxes
  image (`BOXES_IMAGE`) there with `skopeo`, so an offline install can preload
  it. If the image can't be saved (not published yet), it carries on without
  it. The workflow then builds with `--system build/system`.
- **Learn:** skopeo, OCI archives.
- **Related:** `installer/backend/hooks/65-boxes.sh`.
- **Easy change:** `BOXES_IMAGE` in `.github/workflows/build-iso.yml`.

### `build-iso.py`
- **What:** Python 3 script, run on your PC or on GitHub.
- **Does:** Builds the ISO in four steps. (1) It compiles the installer with
  Zig and downloads the newest void-mklive. (2) It packs everything the build
  needs into one tar file: the installer, `backend/`, `system/`,
  the scripts and `overlay/` here, and the licences. (3) It
  boots a helper VM from the stock ISO, logs in, and runs `guest-build.sh`
  inside it. (4) It saves the result as `build/void-installer.iso`. Prints
  `ISO BUILD: pass` or `fail`, and the full log goes to `build/iso-build.log`.
  `--keep` keeps the downloaded packages for the next build.
- **Learn:** Python basics, QEMU options, the `pexpect` library (it types
  into the VM's console and waits for answers).
- **Related:** `guest-build.sh`, `get-stock-iso.sh`, everything in
  `system/`.
- **Easy change:** `"-m", "6144"`: the helper VM's RAM in MiB. Set
  `VOID_BUILD_DIR=/some/folder` before the command to put the output
  elsewhere.

### `guest-build.sh`
- **What:** POSIX shell script that runs **inside** the helper VM as root.
- **Does:** (1) Waits for network. (2) Works out every package in
  `packages.txt` with all its dependencies. (3) Downloads them from Void and the Universal repository; a
  stalled download is retried up to 8 times. (4) Turns them into a package
  repository, and writes `firmware-manifest.tsv` into it (every file of
  every `linux-firmware*` package, with the package it comes from). (5) Runs
  `mklive.sh` to build the live system; its `-g` option keeps the
  `linux-firmware*` packages out of the live system, although `linux-base`
  depends on them. (6) Writes the ISO out to a virtual disk.
- **Learn:** POSIX sh, xbps (`xbps-install`, `xbps-rindex`), void-mklive's
  options.
- **Related:** `postsetup.sh`, `live-packages.txt`, `overlay/`.
- **Easy change:** The `mklive.sh` line near the end: `-T "Void installer"`
  is the boot menu title, and `-S "dbus NetworkManager"` lists the services
  the live system starts. The `live-firmware` service is not in `-S`:
  mklive checks `-S` before it copies `overlay/`, so `postsetup.sh` enables
  it with a symlink instead.

### `postsetup.sh`
- **What:** POSIX shell script; void-mklive runs it on the finished live
  system just before packing.
- **Does:** Puts the package repository on the ISO as `/void/repo` (the live
  system sees it at `/run/initramfs/live/void/repo`), adds the repository
  signing keys, copies `firmware.sh` from the packed `system/files` (one source, shared with
  the installed system), checks that the firmware manifest is there, enables
  the `live-firmware` service, and makes the installer start command
  executable.
- **Learn:** POSIX sh.
- **Related:** `guest-build.sh`, `installer/src/app.zig` (where the installer
  looks for the repository).
- **Easy change:** Rarely needed.

### `live-packages.txt`
- **What:** Package list, like `system/packages.txt`.
- **Does:** Extra packages of the **live USB** (not of the installed system):
  disk tools, NetworkManager, keyboard data, `zstd`. It holds **no**
  `linux-firmware*` packages: they are already in the offline repository,
  and `void-live-firmware` unpacks what is needed (see below).
- **Learn:** Nothing special.
- **Related:** `guest-build.sh` (passes it to mklive).
- **Easy change:** Add a tool you want on the USB stick while installing.

### `overlay/etc/sv/agetty-tty1/conf`
- **What:** Settings file of the console login on screen 1 (a shell
  snippet).
- **Does:** On screen 1 only, skips the login prompt and runs
  `void-live-installer` as root. That is why **the installer starts by
  itself** when you boot the USB.
- **Learn:** runit's agetty services.
- **Related:** `overlay/usr/bin/void-live-installer`.
- **Easy change:** See "Don't start the installer by itself" in
  [../04-easy-changes.md](../04-easy-changes.md).

### `overlay/etc/sv/agetty-ttyS0/conf`
- **What:** Settings file of the login on the serial console (a shell
  snippet).
- **Does:** Makes the serial console behave like screen 1: no login, the
  installer starts by itself. Serial consoles are what virtual machines and
  headless tests show. It also sets `TERM=xterm-256color`. With Void's
  default (`vt100`) the installer would fall back to plain ASCII and draw
  its bars with `#`.
- **Learn:** runit's agetty services, what `TERM` tells a program.
- **Related:** `overlay/etc/sv/agetty-tty1/conf`.
- **Easy change:** Remove the `GETTY_ARGS` line to get a normal login
  prompt on the serial console again.

### `overlay/usr/bin/void-live-installer`
- **What:** POSIX shell script, on the live USB.
- **Does:** Sets up a clean environment, runs the installer
  (`/usr/lib/void-installer/void-installer`), and gives you a root shell when
  it closes. Typing `void-live-installer` starts it again.
- **Learn:** POSIX sh.
- **Related:** the file above, `installer/backend/void-install-backend`.
- **Easy change:** The message shown after the installer closes.

### `overlay/usr/bin/void-live-firmware`
- **What:** POSIX shell script, on the live USB. `-n` is a dry run; names given
  as arguments are unpacked by force (used for timing tests).
- **Does:** Loads Wi-Fi and Bluetooth firmware on demand, because the live
  USB carries no `linux-firmware*` packages. It finds the present PCI and USB
  devices whose drivers live in `drivers/net` or `drivers/bluetooth`, takes
  the firmware they declare that is missing from `/usr/lib/firmware`, looks
  it up in `firmware-manifest.tsv` and unpacks only those files from the
  offline repository's `.xbps` files into the live system's RAM-backed root.
  Because some drivers ask for names they never declare, it also unpacks the
  files with the same name prefix, the whole chip directory (for example
  `ath11k/WCN6855/hw2.0/`) and the directory named after the module. Then it
  reloads the drivers (`modprobe -r` of the module and its users, then
  `modprobe`; if that fails, sysfs `unbind`/`bind`), and NetworkManager sees
  the Wi-Fi device by itself. It logs one summary line with the seconds it
  took, does nothing when nothing is missing, and always exits 0, so it can
  never break boot or the installer. Uses `firmware.sh`.
- **Learn:** POSIX sh, `modprobe`, `tar` and `zstd`.
- **Related:** `overlay/etc/sv/live-firmware/run`,
  `overlay/usr/lib/udev/rules.d/90-live-firmware.rules`,
  `dev/test-live-firmware.sh`, `guest-build.sh` (the manifest).
- **Easy change:** Rarely needed. The log is `/var/log/live-firmware.log`.

### `overlay/etc/sv/live-firmware/run`
- **What:** A runit service script.
- **Does:** A one-shot: runs `void-live-firmware` in the background beside
  the installer on tty1 (it blocks nothing), logs to
  `/var/log/live-firmware.log`, then `pause`s so runit does not restart it.
- **Learn:** runit.
- **Related:** `postsetup.sh` (enables it).
- **Easy change:** None.

### `overlay/usr/lib/udev/rules.d/90-live-firmware.rules`
- **What:** A udev rule.
- **Does:** When a USB interface is added, starts `void-live-firmware` in the
  background (`setsid -f`), so a Wi-Fi dongle plugged in later gets its
  firmware too. The script takes a lock, so runs happen one at a time.
- **Learn:** udev rules.
- **Related:** `void-live-firmware`.
- **Easy change:** None.
