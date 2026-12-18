# Easy changes (no code knowledge needed)

Each entry says **where** the setting is, **what to type**, and **what to run
afterwards**. Line numbers can drift a little as files change. If a line
moved, search the file for the name shown in `code`.

After any change: commit and push, and GitHub builds a new ISO. The steps are
in [03-github.md](03-github.md). Changes to the screens also need the quick
checks (see [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md)).

---

## What gets installed

### Add or remove a program in the installed system

**File:** `system/packages.txt`. One package name per line. `#` starts a
comment.

```
htop          ← add a line like this
```

- Check that the name exists first: search on <https://voidlinux.org/packages/>.
  A wrong name makes the ISO build fail. The build log names the bad
  package, so it's easy to spot.
- If the program is a **service** (it runs in the background, like
  `bluetoothd`), also add it to the list on
  `installer/backend/hooks/60-configure.sh:96`:
  `for sv in udevd dbus elogind … grub-btrfs; do`. Otherwise it is installed
  but never started.

### Add a tool to the live USB only (used while installing)

**File:** `installer/iso/live-packages.txt`. Same format.

### Change the default fonts

There is no Fonts screen: every install gets `dejavu-fonts-ttf`,
`noto-fonts-ttf` and `noto-fonts-emoji` (all in `system/packages.txt`).
**File:** `system/files/etc/fonts/local.conf` says which family is preferred
(Noto, with DejaVu as the fallback). To add a font, add its package to
`system/packages.txt`.

---

## The installed system's behaviour

### Size of the compressed RAM swap (zram)

**File:** `system/files/usr/lib/void/zram.sh:12`: `ZRAM_MAX_MIB=8192` (the
upper limit; by default it uses half the RAM).

On an already-installed machine you don't need a new ISO. Write
`size=4096` (MiB) into `/var/lib/void/zram.conf`.

### How many snapshots `snap update` keeps, and the free space it needs

**File:** `system/bin/snap:8-9`:

```sh
keep=${SNAP_KEEP:-10}               # change 10
min_free=${SNAP_MIN_FREE_MB:-2048}  # change 2048 (MiB)
```

### What happens when you log in on screen 1 (starts the desktop)

**File:** `system/files/usr/bin/void-session`. It starts PipeWire (sound) and
then Mango (line ~59). Add a program there to start it at every login, or
better: put an `exec_once=` line in your Mango config.

### Extra package repository (where Noctalia comes from)

**File:** `system/files/etc/xbps.d/10-universalrepository.conf`. To add
another repository, add another file next to it containing
`repository=<url>`.

### Any other system file

Put it under `system/files/` at the same path it should have on the system.
For example, `system/files/etc/foo.conf` becomes `/etc/foo.conf`. It is
copied automatically. If it must be executable, add its path to
`exec_files` in `installer/backend/lib.sh`. Then add a line for it to
`system/sync.list`, which says which part of `void-sync` brings it onto an
existing system (or `skip`); the backend tests fail until you do.

---

## The installer's look and defaults

### The product name shown in the installer

**File:** `installer/src/ui.zig:16`: `pub const product_name = "Void";`

The big block letters on the welcome screen are drawn by hand in
`installer/src/banner.zig`, so they still say "Void" until you redraw them.
Run the tests afterwards. Some will fail because the screens changed, so
update the saved screens with
`VOID_UPDATE_GOLDEN=1 zig build test --cache-dir /tmp/zig-cache`.

### The installer's colours

**File:** `installer/src/ui.zig:19-28`. Each colour is a hex code, like on a
web page:

```zig
pub const c_brand = style.rgb(0xc75d2b);   // the orange accent
pub const c_text  = style.rgb(0xeae2d5);   // normal text
pub const c_bg    = style.rgb(0x060607);   // background
```

Change the hex digits after `0x`. Then update the saved screens (see the
product name entry above).

### The dotfiles repository the installer suggests

**File:** `installer/src/model.zig:97`:

```zig
pub const default_dotfiles = "https://github.com/itsgjohn/dotfiles";
```

Use `""` (empty) to suggest none. Some tests contain the URL too: run the
tests and update the saved screens. The repository must be public. It is checked out
over your home folder, so its files sit where they go in `~` (for example
`.config/fish/config.fish` and `.local/bin/dot`), with no install or link
script.

### The smallest disk the installer accepts

**File:** `installer/src/model.zig:33-34`:

```zig
pub const min_disk_gib = 4;   // whole disk
pub const min_root_gib = 3;   // root partition (Custom)
```

The installed system takes about 1.7 GB, so 20 GB or more is comfortable in
practice.

### The name pre-filled in the Username field

**File:** `installer/src/screens/administrator.zig:22` and `:153` (the `"you"`).

### What the Mango launcher key opens

The installer rewrites a line in Mango's system config so the launcher key
opens Noctalia's launcher: `installer/backend/lib.sh:212`
(`mango_launcher`). Your own dotfiles' Mango config overrides this anyway.

---

## The live USB

### Don't start the installer by itself on screen 1

**File:** `installer/iso/overlay/etc/sv/agetty-tty1/conf`. Delete the
`if … fi` block and keep only `GETTY_ARGS="--noclear"`. You then get a normal
login and type `void-live-installer` yourself.

### What runs instead of a login on screen 1

**File:** `installer/iso/overlay/usr/bin/void-live-installer`. It starts the
installer, then a root shell when the installer closes.

---

## How to check a change worked

- Changes to the screens: `sh installer/dev/demo.sh` (run it from the
  repository root; it's safe, with a fake disk).
- Everything else: build the ISO (or let GitHub build it), install it in a VM
  (see "Step 4" in [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md)),
  and look.
