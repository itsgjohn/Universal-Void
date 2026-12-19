# `installer/iso/`: building the live ISO

The ISO is built with Alpine's own tool, `mkimage.sh` (from Alpine's aports
repository), inside an Alpine container. The files here only add this
project's part: a profile, the live system's settings and the payload.

### `build-iso.sh`
- **What:** POSIX shell script, run from the repository root on your PC or
  on GitHub: `sh installer/iso/build-iso.sh [--system DIR]`.
- **Does:** Compiles the installer with Zig, then puts the payload together in
  `build/payload/universal/`: the installer, `backend/`, `system/` (as
  `backend/setup/`), the licences, and a copy of the dotfiles repository
  (`dotfiles.bundle`, with its address in `dotfiles.url`). Then it runs
  `alpine/alpine-build.sh` in an `alpine:3.25` container with Podman or
  Docker. The result is `build/universal-installer.iso`.
- **Learn:** POSIX sh, containers.
- **Related:** `alpine/`, `get-boxes-image.sh` (makes the `--system` folder
  with the box images).
- **Easy change:** `DOTFILES_URL`, `CONTAINER_ENGINE` and `VOID_BUILD_DIR`
  (environment variables).

### `alpine/alpine-build.sh`
- **What:** POSIX shell script that runs inside the container, started by
  `build-iso.sh`.
- **Does:** Installs Alpine's build tools, makes a signing key, fetches
  `mkimage.sh` from aports (branch 3.25-stable), writes the list of
  languages, and runs `mkimage.sh` with the `universal` profile and the
  package lists. mkimage runs as an ordinary user `build`, because apk
  refuses some of its options as root.
- **Learn:** Alpine's mkimage (see the learning list).
- **Related:** `alpine/mkimg.universal.sh`, `alpine/genapkovl-universal.sh`.
- **Easy change:** `ALPINE_MIRROR` (environment variable), the repositories
  passed to mkimage.

### `alpine/mkimg.universal.sh`
- **What:** An mkimage profile (shell functions that `mkimage.sh` loads).
- **Does:** Starts from Alpine's `standard` profile and changes it: the ISO's
  name, CPU microcode, the serial console, the packages for the repository on
  the ISO (`apks/`), the live settings (`genapkovl-universal.sh`), and copies
  the payload to `universal/` on the ISO.
- **Related:** `alpine-build.sh` sets the `UNIVERSAL_*` variables it reads.
- **Easy change:** `kernel_cmdline`.

### `alpine/genapkovl-universal.sh`
- **What:** POSIX shell script that mkimage runs.
- **Does:** Makes `universal.apkovl.tar.gz`, the live system's settings:
  the files in `live/`, the host name, the live packages (`/etc/apk/world`),
  the language list and which OpenRC services start.
- **Related:** `live/`, `live-packages.txt`.
- **Easy change:** The services in `rc_add` lines.

### `live-packages.txt`
- **What:** A plain list of package names, one per line.
- **Does:** What the live system has while you install: disk and network
  tools, git, keyboard maps, languages.
- **Easy change:** Add a tool you want on the live USB.

### `live/`
- **What:** Files copied into the live system, at the same paths.
- **Does:**
  - `etc/inittab`: tty1 and the serial console run `live-installer` instead
    of a login; tty2 to tty6 ask for a login (`root`, no password).
  - `usr/local/bin/live-installer`: starts the installer, then a root shell
    when it closes. Type `live-installer` to start it again.
  - `etc/local.d/live.start`: makes the USB stick's files reachable at
    `/run/initramfs/live` (read-only), where the installer looks for the
    repository (`apks/`) and the payload (`universal/`).
  - `etc/NetworkManager/conf.d/live.conf`: NetworkManager manages every
    network device.
- **Easy change:** See "The live USB" in `docs/04-easy-changes.md`.

### `get-boxes-image.sh`
- **What:** POSIX shell script, run by the build workflow before
  `build-iso.sh`.
- **Does:** Copies `system/` to `build/system` and saves the base and desktop
  box images there with `skopeo` (`images/oci` and `images/refs`), so an
  offline install can load them. If an image can't be saved, it carries on
  without it. The workflow then builds with `--system build/system`.
- **Learn:** skopeo, OCI archives.
- **Related:** `installer/backend/hooks/65-boxes.sh`.
- **Easy change:** `BOXES_IMAGE` in `.github/workflows/build-iso.yml`.

### `smoke-iso.py`
- **What:** Python 3 script: `python3 smoke-iso.py ISO`.
- **Does:** Checks what is on the ISO (the repository, the live settings, the
  installer, boxes and its images, the dotfiles), then boots it in QEMU on a
  serial console and walks the installer's screens up to the Boxes step.
  Nothing is installed.
- **Learn:** Python, the `pexpect` and `pyte` libraries.
- **Related:** `.github/workflows/check-iso.yml`.

### `e2e-install.py`
- **What:** Python 3 script: `python3 e2e-install.py ISO`.
- **Does:** Boots the ISO in a UEFI VM, closes the installer and runs the
  backend from its shell to install onto an empty virtual disk, without
  internet. Then boots the installed system and checks it (Alpine, the
  subvolumes, the services, zram, boxes and its images, the dotfiles, `snap`
  and the GRUB menu, an `apk add`); boots its first snapshot from the GRUB
  menu (read-only, changes kept in memory); rolls back to it; and checks the
  system after the rollback. The VM's console goes to
  `build/e2e-install.log`.
- **Related:** `.github/workflows/check-iso.yml`.
