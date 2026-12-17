# Void installer TUI

The full-screen installer on the Void live USB. It collects the install choices
and hands them to a POSIX sh backend. Written in Zig 0.17.1 with no third-party
packages; a fork of Ryoku's installer front-end (see `NOTICE`, GPL-3.0 in
`LICENSE`), first adapted in Go (`../installer-tui/`, kept as reference).

**Status: working installer.** The backend partitions the disk, makes a btrfs
root with subvolumes, installs Void from the package repository on the live USB
(`system/packages.txt`), applies `system/` (the files of
the Universal-Void project), sets up accounts and GRUB, and clones the
dotfiles when online. `iso/` builds the live USB.

## Run it

```
cd Universal-Installer
sh dev/demo.sh                 # the wizard against a disk image (development)
zig build run --cache-dir /tmp/zig-cache --prefix /tmp/zig-out -- snapshot
zig fmt --check . && zig build test --cache-dir /tmp/zig-cache
sh dev/test-backend.sh         # backend functions (also SH=dash)
zig build -Doptimize=ReleaseSafe --cache-dir /tmp/zig-cache --prefix /tmp/zig-out
```

Always pass `--cache-dir`, or `.zig-cache/` is created here. The result is
`/tmp/zig-out/bin/void-installer`, a static x86_64 binary that needs no libc.
`snapshot` renders every screen to stdout.
The tests compare frames with `testdata/golden/`. After an intended screen
change, `VOID_UPDATE_GOLDEN=1 zig build test --cache-dir /tmp/zig-cache`
rewrites them; review the difference.

### The demo

`dev/demo.sh` creates a sparse 64 GiB image at `../.demo/disk.img`, puts
stand-in `lsblk`, `blockdev` and `blkid` commands on `PATH` that report only that
image (and a `curl` that reports "online" without sending anything), then builds
and runs the installer against `dev/fake-backend`, which only prints the real
stages (`VOID_BACKEND` is set for you). `cfdisk` is the real one. `../.demo` is deleted on exit.
A failed demo install saves its log to `/var/log/void-install.log`.

Running the binary directly is for the live system: `cfdisk` acts on whatever
disk you picked. In development, only ever point it at a disk image.

| Variable | Effect |
| --- | --- |
| `VOID_BACKEND` | Backend to run. Default: `backend/void-install-backend` under the current directory, else `void-install-backend` on `PATH`. |
| `VOID_DEV_UEFI=1` | Treat the machine as UEFI. For containers, which hide `/sys/firmware/efi`. |
| `VOID_HOOK_DELAY` | `dev/fake-backend`: seconds each stage pauses (default 1). |
| `VOID_FAKE_FAIL` | `dev/fake-backend`: a stage id to fail at, to see the failure screen. |
| `VOID_ASCII=1` | Plain ASCII glyphs. |
| `VOID_SESSION=graphical`, `VOID_XKB`, `VOID_KB_PRESET` | Used by a Wayland kiosk session to relaunch under the chosen keyboard layout (see Keyboard relaunch). |
| `ZIG_CACHE_DIR`, `ZIG_PREFIX` | `dev/demo.sh` only: build directories (default `/tmp/zig-cache`, `/tmp/zig-out`). |

## Files

All sources are in `src/`.

| Files | Contents |
| --- | --- |
| `main.zig`, `update.zig` | The event loop (keyboard, signals, timers, backend output) and what each event does. |
| `model.zig`, `layout.zig`, `install.zig` | Wizard state, the step list (`model.steps`) and picks keys (`model.pickKey`), layout math, the install stage list. |
| `target.zig` | Disk target: `Strategy` (whole or custom), the ESP and size constants, and `blockReason`, the one place that says why a target is refused. |
| `plan.zig` | Install plan: `fromModel(m)`, the wipe rule (`wipeOf`) and `Plan.env()`, the one place that builds every `VOID_*` variable. |
| `attempt.zig` | Install attempt: one run's steps, progress, log, failure, retry and the double ctrl+c abort window (`m.attempt`). |
| `screen.zig`, `screens/<id>.zig` | `StepId` and the dispatch to one file per wizard step (see Wizard steps). `screens/list.zig` and `common.zig` are shared helpers. |
| `ui.zig`, `banner.zig`, `picker.zig`, `views.zig`, `part_view.zig` | Palette, widgets, the frame, rail and install screens, and the disk step bodies. `ui.product_name` is the product name; the block-art wordmarks in `banner.zig` spell it too. |
| `custom.zig` | Custom partitioning domain: scan, rows, state and the Review lines (keys and drawing are in `screens/custom.zig`). |
| `lists.zig`, `xkb.zig` | Keymap, locale and time zone lists; XKB rules, the console to XKB mapping and the relaunch file. |
| `disks.zig`, `net.zig`, `hardware.zig` | Disk and backend probes; Wi-Fi and connectivity; the hardware probe and reboot or power-off. |
| `strings.zig` | Text helpers shared by the files above. |
| `app.zig` | Commands, files and environment, where tests replace the outside world. |
| `stream.zig` | The backend's process group and its output (parses `@@STEP`/`@@DONE`). |
| `accounts.zig`, `password.zig` | Accounts domain (names, hash checks, the other-accounts TSV; the screens are `screens/administrator.zig`, `root_account.zig`, `other_people.zig`); in-process sha512-crypt. |
| `term.zig`, `keys.zig`, `color.zig` | Raw mode, drawing, input, and colour reduction for the console. |
| `style.zig`, `width.zig`, `width_table.zig`, `spring.zig`, `fuzzy.zig` | The small libraries the screens use. |
| `snapshot.zig` | Fixture frames for `snapshot`. |
| `i18n.zig` | English-only shim; strings stay wrapped for later translation. |
| `*_test.zig`, `testing.zig`, `tests.zig` | Tests and their setup. |

Elsewhere: `backend/` is the backend and its stage hooks. `testdata/golden/` holds the frames and library outputs the
tests compare against, first recorded from the Go version
(`dev/goref/main.go` shows how). `dev/test-backend.sh` tests the functions in
`backend/lib.sh`, preflight's refusals and that `dev/fake-backend` matches the
hooks. `dev/gen-width-table.sh` regenerates `src/width_table.zig`.

## Wizard steps

Each step's behaviour is in `src/screens/<id>.zig`: how it loads, handles keys,
draws its card and footer, when it is active, and its own fields (`State`, kept
at `m.screens.<id>`). The header of `src/screen.zig` lists these and their
defaults. A step shares data with others only through `m.picks` and the probe
results on `Model`.

To change a step, edit its file. To add one:

1. `screen.zig`: add it to `StepId` and to the `Screen` switch.
2. `screens/<id>.zig`: at least `icon`, `key`, `body` and `hints`.
3. `model.zig`: add its entry to `steps()`, in flow order.
4. `screens/review.zig`: add it to `review_order` and give it a row in `rows`.
   Nothing checks this: a step left out has no Review row.
5. If the backend needs the choice, add it in `install.zig`.

## Flow

welcome → keyboard → switch key (2+ layouts) → locale → time zone →
network → dotfiles → boxes → hardware → target disk → where to install → disk
layout *or* custom partition → hostname → administrator → root account →
other people → review → install → done

The network step is optional: `s` continues without it. Everything installs
from the live USB's repository; a connection only lets the dotfiles be cloned
and keeps the Wi-Fi on the new system. The dotfiles step takes a git URL
(default `https://github.com/itsgjohn/dotfiles`) or `none`. The boxes step
picks the image boxes start from: the default
(`ghcr.io/itsgjohn/podman-image`, preloaded from the ISO), your own image (a
name such as `ghcr.io/you/image:tag`, pulled when online, else by boxes
later), or none (boxes is installed with `image = none` until you set one in
`/etc/boxes/boxes.conf`). The encryption step
is still in the code but left out of the flow.

On Review, `↑↓` or `j`/`k` moves over the rows and `enter` edits the step under
the cursor while No is selected. `←→` or `y` selects Yes, and `enter` then
installs; moving the cursor selects No again.

## Keyboard and languages

Only what is chosen here is installed: the chosen locales are enabled in
`/etc/default/libc-locales`, the layouts go into Mango's config. Fonts are not
chosen: every install gets the packages `system/packages.txt` lists.

- **Keyboard**: `enter` picks the main layout, which is also the console keymap.
  `tab` (or `space` outside a search) adds more layouts. With two or more
  distinct XKB layouts, the next step, "Switch key", asks for the keys that
  switch between them: Super+Space (default), Alt+Shift, Ctrl+Shift or Caps
  Lock. `esc` there returns to the layouts. With one layout the step is left out
  and nothing is sent.
- **Locale**: `enter` picks the main language, `tab` or `space` keeps extras.
- In both lists `/` searches, and kept entries move to the top.

### Where the lists come from

| List | Read from | Fallback |
| --- | --- | --- |
| Console keymaps | `/usr/share/kbd/keymaps/**/*.map.gz` | `localectl list-keymaps` |
| XKB layouts and variants | `/usr/share/X11/xkb/rules/base.lst` | `localectl` |
| Locales (UTF-8) | `/usr/share/i18n/SUPPORTED`, then `/etc/default/libc-locales` | `locale -a` |
| Time zones | `/usr/share/zoneinfo` | `timedatectl list-timezones` |

The paths are in `app.paths` (`src/app.zig`).

### Keyboard relaunch

A kiosk session (`VOID_SESSION=graphical`) cannot change layout while running.
If the main layout differs from the active one (`VOID_XKB`), the installer
writes `/tmp/void-xkb` and exits. The file has one value per line: console
keymap, XKB layout, XKB variant, extra keymaps (space list) and switch key. The
session reads the first three, relaunches with that layout and sets
`VOID_KB_PRESET` to the console keymap; the installer then reads the last two
back, skips the keyboard step and, with two or more layouts, starts at the
switch key. The saved switch key is the default (or an earlier pick), because
the relaunch happens before that step.

## Where to install

- **Whole disk**: a new GPT with a 512 MiB ESP and btrfs on the rest. The
  layout screen sets only the swapfile size (default none; zram
  swaps in memory).
- **Custom partition**: run `cfdisk`, then pick
  - the EFI partition: must have the EFI System type, and a FAT filesystem
    unless "Format EFI" (off by default) is on;
  - the root partition: always reformatted; at least 3 GiB; not an ESP and not
    the EFI partition.

  A selection is cleared if `cfdisk` changed that partition.

## Safety gates

- UEFI only: a BIOS boot cannot get past the hardware screen. Secure Boot only
  shows a note.
- The disk the live system booted from is hidden.
- A populated whole disk and any custom install require typing `ERASE` on
  Review.
- Preflight refuses an unknown strategy, a disk that is not a block device and
  a missing repository before anything is written.
- During the install, `ctrl+c` must be pressed twice to abort.

## Backend contract

The TUI runs the backend with the choices in its environment. The backend prints
a log; `@@STEP <id>` advances the progress panel and `@@DONE` ends the log. A
non-zero exit shows the failure screen, and the log is saved to
`/var/log/void-install.log`.

Stages, run in order from `backend/hooks/NN-<id>.sh`: `preflight`, `partition`,
`filesystems`, `mount`, `install-packages`, `configure`, `boxes`, `accounts`,
`bootloader`, `finish`. The ids must match `stages` in `src/install.zig` (a
test checks it). Each hook runs in its own shell, so state is passed through
files or the mount tree, not variables. Hooks source `backend/lib.sh`;
`log_env` masks secrets.

- `filesystems`: btrfs subvolumes `@`, `@home`, `@snapshots`, `@log`, `@cache`
  (and `@swap` with a swapfile), mounted `noatime,compress=zstd:1`.
- `install-packages`: `xbps-install` from `VOID_OFFLINE_REPO` only, with the
  list from `system/packages.txt`.
- `configure`: copies `system/files/` into the target and installs `snap`;
  writes the host name, time zone, locales, keymap and Mango keyboard settings.
- `boxes`: installs boxes from `system/boxes/` with its `install.sh`, writes
  `/etc/boxes/boxes.conf`, points every account's Podman at the shared
  read-only image store `/usr/lib/containers/storage`, and loads the default
  image there from the ISO (or leaves it to the `boxes-load` service at the
  first boot).
- `finish`: checks the dotfiles out over the home folder with `void-dotfiles`
  when online (a bare clone in `~/.config/dotfiles.git`; a file it replaces is
  kept as `NAME.bak`), or leaves a note in the home folder to run it later.

The live USB carries `system/` as `backend/setup/` (`VOID_SETUP_DIR`
overrides it).

### Environment

The Install plan (`src/plan.zig`) builds this list; every name it sends
is written there.

| Variable | Value |
| --- | --- |
| `VOID_DISK` | Target disk. |
| `VOID_STRATEGY` | `whole` or `custom`. Anything else is refused. |
| `VOID_EFI_PART`, `VOID_ROOT_PART` | custom only: partition devices. |
| `VOID_EFI_FORMAT` | custom only: `1` to format the ESP. |
| `VOID_ESP_MIB`, `VOID_SWAP_GIB` | whole only: ESP size (512) and swapfile size (0 = none). |
| `VOID_WIPE_CONFIRMED=1` | `ERASE` was typed (whole, custom), or a retry of a blank disk. |
| `VOID_HOSTNAME`, `VOID_TIMEZONE` | System settings. Time zone may be `auto`. |
| `VOID_LOCALE` | Main locale. |
| `VOID_EXTRA_LOCALES` | Other locales to keep, space list; may be empty. |
| `VOID_KEYMAP` | Console keymap (the main layout). |
| `VOID_XKB_LAYOUT`, `VOID_XKB_VARIANT` | Comma lists, main layout first, one variant slot per layout. |
| `VOID_XKB_OPTIONS` | The switch key (`grp:…`); empty with one layout. |
| `VOID_USERNAME`, `VOID_FULLNAME`, `VOID_PASSWORD_HASH` | Administrator. |
| `VOID_ROOT_MODE`, `VOID_ROOT_PASSWORD_HASH` | `locked` or `password`. |
| `VOID_EXTRA_USERS_FILE` | Private TSV of other accounts. |
| `VOID_HOME_LIMIT_BYTES` | Optional; no screen sets it yet. |
| `VOID_OFFLINE_REPO` | The live USB's repository (`/run/initramfs/live/void/repo`); required. |
| `VOID_ONLINE` | `1` when connected: clone the dotfiles, keep the Wi-Fi, detect an `auto` time zone. |
| `VOID_DOTFILES_URL` | Git URL to clone into the administrator's home; empty for none. |
| `VOID_BOXES` | `default`, `own` or `none`: the boxes image. |
| `VOID_BOXES_IMAGE` | own only: the image name. |
| `VOID_SERIAL_CONSOLE=1` | Set by hand: a login and GRUB on `ttyS0` as well. |
| `VOID_TARGET`, `VOID_SETUP_DIR`, `VOID_PACKAGES_FILE` | Overrides for testing: mount point (`/mnt`), `system/` folder, package list. |

## Test images

While this branch is tested, boxes and the ISO use the Podman-Image test
tags (`:test`, `:test-gui`, `:test-vm`). Before merging, put back `:latest`,
`:gui` and `:vm` in these places (`grep -rn TEST-TAGS` finds them all):

- `system/boxes/boxes.conf`: the `image`, `image.gui` and `image.vm` lines
- `.github/workflows/build-iso.yml`: `BOXES_IMAGE`
- `installer/iso/get-boxes-image.sh`: the default image
- `installer/backend/lib.sh`: `BOXES_DEFAULT_IMAGE`
- `system/files/etc/sv/boxes-load/run`: the fallback name
- `.github/workflows/build-iso.yml`: take `claude/access-check` out of the
  push branches
- `.github/workflows/test-boxes.yml`: the same
- `.github/workflows/check-iso.yml`: the same

`installer/dev/test-boxes.sh` tests boxes end to end with the real images
(the Test boxes workflow runs it with rootless Podman).
`installer/iso/smoke-iso.py` boots a built ISO in QEMU and checks that boxes
and its image are on it and that the installer reaches the Boxes step (the
Check ISO workflow runs it on the newest ISO).

## Live USB (`iso/`)

```
sh iso/get-stock-iso.sh                     # Void's stock live ISO, checked
python3 iso/build-iso.py [--keep] [--system DIR]
```

`build-iso.py` compiles the installer, packs it with `backend/`, `system/`,
the scripts here and the newest void-mklive, and boots the stock ISO in a
headless QEMU VM. There `guest-build.sh` downloads every package
`system/packages.txt` can need into a repository, then runs
mklive with `live-packages.txt`, `overlay/` (tty1 starts the installer) and
`postsetup.sh` (puts the repository on the ISO). The result is
`build/void-installer.iso`; the VM's console goes to `build/iso-build.log`.
It needs about 15 GB of free space and is much faster with `/dev/kvm`.
