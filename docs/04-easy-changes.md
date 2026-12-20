# Easy changes (no code knowledge needed)

Each entry says **where** the setting is, **what to type**, and **what to run
afterwards**. Line numbers can drift a little as files change. If a line
moved, search the file for the name shown in `code`.

After any change: commit and push, and GitHub builds a new ISO. The steps are
in [03-github.md](03-github.md). Changes to the screens also need the quick
checks (see [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md)).

---

## What gets installed

### Add or remove a program on the host

**File:** `system/packages.txt`. One package name per line. `#` starts a
comment. A package from Alpine's testing repository is written
`name@testing`.

```
htop          ← add a line like this
```

- The host is meant to stay small: most programs belong in a box (see
  [08-using-the-system.md](08-using-the-system.md)), or in your box image.
- Check that the name exists first: search on <https://pkgs.alpinelinux.org/>
  (branch v3.25). A wrong name makes the ISO build fail, and the build output
  names the bad package.
- If the program is a **service** (it runs in the background), also add it to
  `runlevels` in `installer/backend/lib.sh` (`name runlevel`, for example
  `bluetooth default`). Otherwise it is installed but never started.

### Add a tool to the live USB only (used while installing)

**File:** `installer/iso/live-packages.txt`. Same format.

### Fonts and icons

There is no Fonts screen: every install gets the font and icon packages at
the end of `system/packages.txt`. They are installed on the host and mounted
read-only into every box. To add one, add its package there.

---

## The installed system's behaviour

### Size of the compressed RAM swap (zram)

**File:** `system/files/usr/lib/universal/zram.sh`: `ZRAM_MAX_MIB=8192` (the
upper limit; by default it uses half the RAM).

On an already-installed machine you don't need a new ISO. Write `size=4096`
(MiB) into `/etc/zram.conf`.

### How many snapshots `snap` keeps

**File:** `system/bin/snap`:

```sh
KEEP=${SNAP_KEEP:-3}    # the newest 3 snapshots …
DAYS=${SNAP_DAYS:-3}    # … and every one from the last 3 days, whichever is more
```

### What happens when you log in on a screen

**File:** `system/files/etc/profile.d/90-desktop.sh`. It starts your boxes and
opens a console in the desktop box. To stay on the host shell instead, a user
creates `~/.config/boxes/no-desktop`.

### The images boxes start from

**File:** `system/boxes/boxes.conf` (`image = …`, and `image.TEMPLATE = …` for
one template). The templates are `system/boxes/templates/*.box`; their keys
are explained in [system/boxes/README.md](../system/boxes/README.md).

### Any other system file

Put it under `system/files/` at the same path it should have on the system.
For example, `system/files/etc/foo.conf` becomes `/etc/foo.conf`. It is
copied automatically. If it must be executable, add its path to
`exec_files` in `installer/backend/lib.sh`; the backend tests fail until you
do.

---

## The installer's look and defaults

### The product name shown in the installer

**File:** `installer/src/ui.zig:16`: `pub const product_name = "Alpine";`

The block letters at the top of each screen are drawn by hand in
`installer/src/banner.zig` (a big set for the welcome screen, a small set for
the rest), so redraw them too.
Run the tests afterwards. Some will fail because the screens changed, so
update the saved screens with
`VOID_UPDATE_GOLDEN=1 zig build test --cache-dir /tmp/zig-cache`.

### The installer's colours

**File:** `installer/src/ui.zig:19-28`. Each colour is a hex code, like on a
web page:

```zig
pub const c_bg    = style.rgb(0x060607);   // background
pub const c_text  = style.rgb(0xeae2d5);   // normal text
pub const c_brand = style.rgb(0xc75d2b);   // the orange accent
```

Change the hex digits after `0x`. Then update the saved screens (see the
product name entry above).

### The dotfiles repository the installer suggests

**File:** `installer/src/model.zig:86`:

```zig
pub const default_dotfiles = "https://github.com/itsgjohn/dotfiles";
```

Use `""` (empty) to suggest none. Some tests contain the URL too: run the
tests and update the saved screens. The repository must be public. It is
cloned to `/usr/local/share/dotfiles` and used as the default settings of
every box. The ISO carries a copy from `DOTFILES_URL` in
`installer/iso/build-iso.sh`, for installs without internet.

### The smallest disk the installer accepts

**File:** `installer/src/target.zig:56-57`:

```zig
pub const min_disk_gib = 4; // whole disk
pub const min_root_gib = 3; // root partition (Custom)
```

The box images need room too, so 20 GB or more is comfortable in practice.

### The name pre-filled in the Username field

**File:** `installer/src/screens/administrator.zig:22` and `:153` (the `"you"`).

---

## The live USB

### Don't start the installer by itself

**File:** `installer/iso/live/etc/inittab`. Replace the `tty1` line with a
normal one (`tty1::respawn:/sbin/getty 38400 tty1`). You then log in as root
and type `live-installer` yourself.

### What runs instead of a login on screen 1

**File:** `installer/iso/live/usr/local/bin/live-installer`. It starts the
installer, then a root shell when the installer closes.

---

## How to check a change worked

- Changes to the screens: `sh installer/dev/demo.sh` (run it from the
  repository root; it's safe, with a fake disk).
- Everything else: push and let GitHub build and install the ISO in a VM, or
  build it yourself and try it (see "Step 4" in
  [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md)).
