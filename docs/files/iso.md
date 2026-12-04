# `installer/iso/`: building the live ISO

### `get-stock-iso.sh`
- **What:** POSIX shell script.
- **Does:** Downloads Void's newest official live ISO (x86_64, glibc,
  "base", about 1 GB) into `build/cache/`, and checks its SHA-256 against
  Void's list. If the file is already there, it only checks it again. This
  ISO is the helper system the build boots.
- **Learn:** POSIX sh, `curl`, checksums.
- **Related:** `build-iso.py` (needs the file), the GitHub workflow (runs it).
- **Easy change:** The mirror URL on line 12, if Void's main mirror is slow
  for you.

### `build-iso.py`
- **What:** Python 3 script, run on your PC or on GitHub.
- **Does:** Builds the ISO in four steps. (1) It compiles the installer with
  Zig and downloads the newest void-mklive. (2) It packs everything the build
  needs into one tar file: the installer, `backend/`, `system/`,
  `data/fonts.tsv`, the scripts and `overlay/` here, and the licences. (3) It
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
  `packages.txt` and every font in `fonts.tsv`, with all their dependencies
  (about 540). (3) Downloads them from Void and the Universal repository; a
  stalled download is retried up to 8 times. (4) Turns them into a package
  repository. (5) Runs `mklive.sh` to build the live system. (6) Writes the
  ISO out to a virtual disk.
- **Learn:** POSIX sh, xbps (`xbps-install`, `xbps-rindex`), void-mklive's
  options.
- **Related:** `postsetup.sh`, `live-packages.txt`, `overlay/`.
- **Easy change:** The `mklive.sh` line near the end: `-T "Void installer"`
  is the boot menu title, and `-S "dbus NetworkManager"` lists the services
  the live system starts.

### `postsetup.sh`
- **What:** POSIX shell script; void-mklive runs it on the finished live
  system just before packing.
- **Does:** Puts the package repository on the ISO as `/void/repo` (the live
  system sees it at `/run/initramfs/live/void/repo`), adds the repository
  signing keys, and makes the installer start command executable.
- **Learn:** POSIX sh.
- **Related:** `guest-build.sh`, `installer/src/app.zig` (where the installer
  looks for the repository).
- **Easy change:** Rarely needed.

### `live-packages.txt`
- **What:** Package list, like `system/packages.txt`.
- **Does:** Extra packages of the **live USB** (not of the installed system):
  disk tools, NetworkManager, keyboard data, firmware for Wi-Fi and graphics.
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

### `overlay/usr/bin/void-live-installer`
- **What:** POSIX shell script, on the live USB.
- **Does:** Sets up a clean environment, runs the installer
  (`/usr/lib/void-installer/void-installer`), and gives you a root shell when
  it closes. Typing `void-live-installer` starts it again.
- **Learn:** POSIX sh.
- **Related:** the file above, `installer/backend/void-install-backend`.
- **Easy change:** The message shown after the installer closes.
