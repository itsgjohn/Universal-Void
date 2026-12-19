# The installer

The full-screen installer on the live USB. It installs an Alpine Linux host
(apk, OpenRC, Btrfs with snapshots, Podman and boxes). Names in the code still
say "void" (`void-installer`, `VOID_*` variables) from when it installed Void;
they are only names.

The installer It collects the install choices
and hands them to a POSIX sh backend. Written in Zig 0.17.1 with no third-party
packages; a fork of Ryoku's installer front-end (see `NOTICE`, GPL-3.0 in
`LICENSE`), first adapted in Go (`../installer-tui/`, kept as reference).

**Status: working installer.** The backend partitions the disk, makes a btrfs
root with subvolumes, installs Alpine from the package repository on the live
USB (`system/packages.txt`), applies `system/` (the files of the
Universal-Void project), sets up accounts, boxes and GRUB, puts the dotfiles in
`/usr/local/share/dotfiles` and takes the first snapshot. `iso/` builds the
live USB.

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

The main locale becomes `LANG` (`/etc/profile.d/00-lang.sh`); musl needs
nothing installed per language. The layouts go into `/etc/profile.d/30-keyboard.sh`
(`XKB_DEFAULT_*`), which the desktop box reads. Fonts are not chosen: every
install gets the packages `system/packages.txt` lists.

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
| Console keymaps | `/usr/share/keymaps/**/*.map.gz` (kbd) | `localectl list-keymaps` |
| XKB layouts and variants | `/usr/share/X11/xkb/rules/base.lst` | `localectl` |
| Locales (UTF-8) | `/usr/share/i18n/SUPPORTED` (the ISO writes it from musl-locales) | `locale -a` |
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
- `install-packages`: `apk add` from `VOID_OFFLINE_REPO` (and Alpine's
  repositories when online), with the list from `system/packages.txt`; then
  writes the new system's own repository list.
- `configure`: copies `system/files/` into the target and installs `snap`;
  writes the host name, time zone, language, keymap and keyboard layouts,
  fstab, the OpenRC services and the initramfs.
- `boxes`: installs boxes from `system/boxes/` with its `install.sh`, writes
  `/etc/boxes/boxes.conf`, points every account's Podman at the shared
  read-only image store `/usr/lib/containers/storage`, and loads the default
  image there from the ISO (or leaves it to the `boxes-load` service at the
  first boot).
- `bootloader`: GRUB in `EFI/alpine` (and the fallback `EFI/BOOT` on a whole
  disk), with os-prober.
- `finish`: clones the dotfiles to `/usr/local/share/dotfiles`, owned by root,
  when online; offline it uses the copy on the ISO if it came from the same
  URL. Then takes snapshot 1 ("fresh install") and writes the GRUB menu.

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
| `VOID_OFFLINE_REPO` | The live USB's repository (`/run/initramfs/live/apks`); required. |
| `VOID_ONLINE` | `1` when connected: clone the dotfiles, keep the Wi-Fi, detect an `auto` time zone. |
| `VOID_DOTFILES_URL` | Git URL cloned to `/usr/local/share/dotfiles`; empty for none. |
| `VOID_BOXES` | `default`, `own` or `none`: the boxes image. |
| `VOID_BOXES_IMAGE` | own only: the image name. |
| `VOID_SERIAL_CONSOLE=1` | Set by hand: a login and GRUB on `ttyS0` as well. |
| `VOID_TARGET`, `VOID_SETUP_DIR`, `VOID_PACKAGES_FILE` | Overrides for testing: mount point (`/mnt`), `system/` folder, package list. |

## Test images

While this branch is tested, boxes and the ISO use the Podman-Image test
tags (`:test`, `:test-gui`, `:test-vm`, `:test-desktop`). Before merging, put
back the release tags in these places (`grep -rn TEST-TAGS` finds them all):

- `system/boxes/boxes.conf` and `installer/backend/lib.sh`
  (`BOXES_DEFAULT_IMAGE`): the base image
- `system/boxes/templates/{gui,vm,desktop}.box`: the `image` lines
- `installer/iso/get-boxes-image.sh` and `.github/workflows/build-iso.yml`:
  the images put on the ISO
- `.github/workflows/{build-iso,check-iso,test-boxes}.yml`: take
  `claude/access-check` out of the push branches

`installer/dev/test-boxes.sh` tests boxes end to end with the real images
(the Test boxes workflow runs it with rootless Podman).
`installer/iso/smoke-iso.py` boots a built ISO in QEMU and checks that boxes
and its image are on it and that the installer reaches the Boxes step (the
Check ISO workflow runs it on the newest ISO).

## Live USB (`iso/`)

```
sh iso/build-iso.sh [--system DIR]          # from the repository root
python3 iso/smoke-iso.py build/universal-installer.iso
python3 iso/e2e-install.py build/universal-installer.iso
```

`build-iso.sh` compiles the installer, puts it with `backend/`, `system/` (as
`backend/setup/`), a copy of the dotfiles and the licences in
`build/payload`, then runs `iso/alpine/alpine-build.sh` in an `alpine:3.25`
container (Podman or Docker; `CONTAINER_ENGINE` picks). That runs Alpine's
own image tool, `mkimage.sh` from aports, with the profile
`iso/alpine/mkimg.universal.sh`:

- `apks/` on the ISO: a signed repository with every package of
  `system/packages.txt` and `live-packages.txt`, with their dependencies;
- `universal.apkovl.tar.gz`: the live system's settings, made by
  `iso/alpine/genapkovl-universal.sh` from `live/` (tty1 and the serial
  console start `live-installer`, which starts the installer);
- `universal/`: the installer, its backend and the system files.

`--system DIR` uses DIR in place of `system/`: the Build ISO workflow passes
a copy with the boxes images in it (`iso/get-boxes-image.sh`). The result is
`build/universal-installer.iso`. The build needs Alpine's package mirror.

`smoke-iso.py` boots the ISO in QEMU and walks the installer to the Boxes
step. `e2e-install.py` installs offline onto a UEFI VM disk, then boots the
installed system, its first snapshot and a rollback. Both write the console
to `build/*.log`.
