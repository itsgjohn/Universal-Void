# How it fits together

## The short version

```
 your edits                      GitHub (or your own PC)                USB stick
 ──────────                      ───────────────────────                ─────────
 installer/src/      ──┐
 installer/backend/  ──┤  build-iso.sh  ──>  universal-installer.iso ──> boot it
 installer/iso/      ──┤                                                  │
 system/             ──┘                                                  ▼
                                                         installer starts by itself
                                                                          │
                                                                          ▼
                                                  Alpine + Podman + boxes on disk
```

There are three stages. Each one lives in its own folder.

## Stage 1: building the ISO (`installer/iso/`)

`installer/iso/build-iso.sh` makes the ISO. Here is what it does:

1. It compiles the installer program (Zig code in `installer/src/`).
2. It puts the installer, the install scripts (`installer/backend/`), the
   system files (`system/`) and a copy of your dotfiles together in
   `build/payload/`.
3. It starts an Alpine container (Podman or Docker) and runs
   `installer/iso/alpine/alpine-build.sh` in it. That uses Alpine's **own**
   ISO tool, `mkimage.sh`, with this project's profile
   (`installer/iso/alpine/mkimg.universal.sh`).
4. `mkimage.sh` downloads **every package** the finished system will need into
   a signed repository on the ISO. That is why the install works without
   internet.

The result is `build/universal-installer.iso`. On GitHub, the default box
images are put on it too (`installer/iso/get-boxes-image.sh`).

## Stage 2: the live USB (`installer/iso/live/`)

When you boot the stick, Alpine loads its live system into memory, with the
settings from `installer/iso/live/`:

- **Screen 1 (tty1)** and the serial console log in as root by themselves and
  start the installer (`/usr/local/bin/live-installer`).
- If the installer closes, you get a root shell. Type `live-installer` to
  start it again.
- The other screens (Ctrl+Alt+F2 to F6) ask for a login: user `root`, no
  password.

So: **you just flash the ISO and boot it.** There is no `install.sh` to run.

## Stage 3: the install itself

Two different programs share the work. Keeping them apart in your head makes
everything easier:

| | The **TUI** (`installer/src/`) | The **backend** (`installer/backend/`) |
| --- | --- | --- |
| Language | Zig | POSIX shell (`sh`) |
| Job | Asks the questions and draws the screens | Does the real work on the disk |
| Touches the disk? | No | Yes: partitions, formats, installs |
| Talks to the other | Hands every answer over as `VOID_…` variables | Reads only those `VOID_…` variables |

When you confirm on the Review screen, the TUI starts
`backend/void-install-backend`. That script runs small scripts in order,
`backend/hooks/10-preflight.sh` up to `90-finish.sh`. Each one does one job
(check, partition, format, mount, install packages, configure, boxes,
accounts, bootloader, finish).

**How to tell where a problem is:**

- A question that is asked wrongly → the TUI (`installer/src/`).
- Something done wrongly on the disk → the backend (`installer/backend/`).
- Something wrong in the installed system → `system/` (the files the backend
  copies) or `backend/hooks/60-configure.sh`.

## What ends up on the disk (`system/`)

- `system/packages.txt`: every package that gets installed.
- `system/files/`: files copied over the new system as they are. The folders
  inside mirror `/`, so `system/files/etc/init.d/zram` becomes
  `/etc/init.d/zram`.
- `system/bin/snap`: the snapshot tool, installed as `/usr/local/sbin/snap`.
- `system/boxes/`: the `boxes` command, its templates and settings.

The new system uses Btrfs. The system lives in a part called `@`, and your
files live in `@home`. `snap` takes a read-only copy of `@` before every
`apk` change, so a broken update can be undone. See
[08-using-the-system.md](08-using-the-system.md).

## The host and the boxes

The host is kept small on purpose: kernel, firmware, OpenRC, udev, seatd,
D-Bus, NetworkManager, Btrfs, zram, Podman, git, doas, fonts and icons. Your
apps, your terminal tools and your desktop run in **boxes**, which are Podman
containers made from templates (`cli`, `gui`, `vm`, `desktop`). Logging in on
a screen starts the desktop box and opens a console in it.

Your default settings come from your dotfiles repository, cloned to
`/usr/local/share/dotfiles`. Every box sees them as the bottom layer of its
`~/.config` and `~/.local`, under your own files and the box's own changes.

## The automatic build (`.github/workflows/`)

When you push to GitHub, GitHub rents you a Linux machine for free. On it,
`build-iso.yml` runs the same checks and the same `build-iso.sh` you would run
at home, then offers the ISO for download. It then runs `check-iso.yml`,
which boots the ISO in a virtual machine twice: once to walk the installer's
screens, once for a full install, a boot from the first snapshot and a
rollback. See [03-github.md](03-github.md).
