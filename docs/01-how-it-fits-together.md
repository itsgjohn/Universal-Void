# How it fits together

## The short version

```
 your edits                      GitHub (or your own PC)            USB stick
 ──────────                      ───────────────────────            ─────────
 installer/src/      ──┐
 installer/backend/  ──┤  build-iso.py  ──>  void-installer.iso  ──> boot it
 installer/iso/      ──┤                                              │
 system/             ──┘                                              ▼
                                                     installer starts by itself
                                                                      │
                                                                      ▼
                                               Void + Mango + Noctalia on disk
```

There are three stages. Each one lives in its own folder.

## Stage 1: building the ISO (`installer/iso/`)

`installer/iso/build-iso.py` makes the ISO. Here is what it does:

1. It compiles the installer program (Zig code in `installer/src/`).
2. It starts a small **helper virtual machine** from Void's own official ISO.
   This is needed because Void's ISO tool (`void-mklive`) has to mount disks,
   and that is easiest inside a throw-away Linux machine.
3. Inside that VM, `guest-build.sh` downloads **every package** the finished
   system will need (about 540 packages, 1.6 GB) and stores them on the ISO.
   That is why the install works without internet.
4. `void-mklive` packs the live system, the installer and those packages into
   one ISO file.

The result is `build/void-installer.iso`, about 2.8 GB.

## Stage 2: the live USB (`installer/iso/overlay/`)

When you boot the stick:

- **Screen 1 (tty1)** logs in as root by itself and starts the installer. Two
  small files make this happen:
  `installer/iso/overlay/etc/sv/agetty-tty1/conf` and
  `installer/iso/overlay/usr/bin/void-live-installer`.
- If the installer closes, you get a root shell. Type `void-live-installer`
  to start it again.
- The other screens (Ctrl+Alt+F2 to F6) ask for a login: user `root`,
  password `voidlinux`.

So yes: **you just flash the ISO and boot it.** There is no `install.sh` to
run.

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
`backend/void-install-backend`. That script runs nine small scripts in order,
`backend/hooks/10-preflight.sh` up to `90-finish.sh`. Each one does one job
(check, partition, format, mount, install packages, configure, accounts,
bootloader, finish).

**How to tell where a problem is:**

- A question that is asked wrongly → the TUI (`installer/src/`).
- Something done wrongly on the disk → the backend (`installer/backend/`).
- Something wrong in the installed system → `system/` (the files the backend
  copies) or `backend/hooks/60-configure.sh`.

## What ends up on the disk (`system/`)

- `system/packages.txt`: every package that gets installed.
- `system/files/`: files copied over the new system as they are. The folders
  inside mirror `/`, so `system/files/usr/bin/void-session` becomes
  `/usr/bin/void-session`.
- `system/bin/snap`: the snapshot tool, installed as `/usr/bin/snap`.

The new system uses Btrfs. The system lives in a part called `@`, and your
files live in `@home`. `snap` copies `@` before every update, so a broken
update can be undone. See [08-using-the-system.md](08-using-the-system.md).

## The automatic build (`.github/workflows/build-iso.yml`)

When you push to GitHub, GitHub rents you a Linux machine for free. On it, it
runs the same checks and the same `build-iso.py` you would run at home, then
offers the ISO for download. See [03-github.md](03-github.md).
