# `system/`: what the installed system is made of

Nothing in this folder runs on your PC. The backend copies it onto the newly
installed system. It is the easiest part of the project to change.

### `system/packages.txt`
- **What:** A plain list: one package name per line, `#` for comments.
- **Does:** Every package the installed system gets. The ISO build downloads
  all of them, plus everything they depend on, onto the ISO. The backend then
  installs them. Noctalia comes from the Universal repository, everything else
  from Void's own.
- **Learn:** xbps basics: what a package is, how to search for one.
- **Related:** `installer/iso/guest-build.sh` (downloads them),
  `installer/backend/hooks/50-install-packages.sh` (installs them),
  `installer/backend/hooks/60-configure.sh` (enables services).
- **Easy change:** Add or remove lines. Check the name on
  <https://voidlinux.org/packages/> first.

### `system/bin/snap`
- **What:** A POSIX shell script, about 100 lines. Installed as
  `/usr/bin/snap`.
- **Does:** The snapshot tool. `new`, `list`, `del`, `update` (snapshot, then
  update everything, then delete old snapshots) and `rollback` (make a
  snapshot the system again, then reboot). How it works: `/` is the Btrfs
  subvolume `@`, and snapshots are read-only copies in `/.snapshots/<number>`
  with a `<number>.info` note next to them. A rollback renames `@` to
  `@old-<date>` and turns the chosen snapshot into a new writable `@`.
- **Learn:** POSIX sh, Btrfs subvolumes, xbps.
- **Related:** `installer/backend/hooks/90-finish.sh` (takes the first
  snapshot), `grub-btrfs` (shows snapshots in the boot menu).
- **Easy change:** Lines 8-9: how many snapshots to keep (`SNAP_KEEP`,
  10) and the free space `update` needs (`SNAP_MIN_FREE_MB`, 2048).

### `system/files/`
Every file in here is copied onto the new system at the same path. For
example, `system/files/etc/sysctl.d/10-zram.conf` becomes
`/etc/sysctl.d/10-zram.conf`. Done by
`installer/backend/hooks/60-configure.sh`.

#### `files/etc/sv/zram/run`, `files/etc/sv/zram/finish`, `files/usr/lib/void/zram.sh`
- **What:** A runit service (`run` starts it, `finish` stops it) plus the
  shell script that does the work.
- **Does:** Creates compressed swap in RAM at boot: half the RAM, at most
  8 GiB, compressed with zstd. This replaces a swap partition.
- **Learn:** runit services, POSIX sh.
- **Related:** `files/etc/sysctl.d/10-zram.conf`; enabled by the `for sv in`
  line in `60-configure.sh`.
- **Easy change:** `zram.sh:12` `ZRAM_MAX_MIB=8192`. On an installed
  machine, put `size=<MiB>`, `algorithm=<name>` or `disabled=yes` in
  `/var/lib/void/zram.conf` instead.

#### `files/etc/sysctl.d/10-zram.conf`
- **What:** Kernel settings, in `name = value` lines.
- **Does:** Tells the kernel to use the zram swap readily (good with
  compressed RAM).
- **Learn:** Nothing much: each line has a comment.
- **Related:** the zram service above.
- **Easy change:** The values, if you know what you want.

#### `files/usr/bin/void-session`
- **What:** A POSIX shell script. It is every account's login shell.
- **Does:** On screen 1, it loads your language settings, starts PipeWire
  (sound), WirePlumber and `void-automount`, then Mango. Mango starts
  Noctalia. When Mango quits, you get fish. On other screens or over ssh, it
  just runs fish (or sh).
- **Learn:** POSIX sh, a little about Wayland sessions.
- **Related:** `installer/backend/hooks/70-accounts.sh` (sets it as login
  shell), `void-automount`.
- **Easy change:** Add a program to start at every login, next to the
  PipeWire lines.

#### `files/usr/bin/void-automount`
- **What:** A POSIX shell script.
- **Does:** Mounts USB drives and phones when you plug them in, for the
  logged-in user.
- **Learn:** POSIX sh, `udisks`-style mounting basics.
- **Related:** started by `void-session`.
- **Easy change:** Rarely needed.

#### `files/usr/libexec/elogind/elogind.wrapper`
- **What:** A fixed copy of a start script from the `elogind` package.
- **Does:** Starts elogind (the login manager Mango needs) correctly on runit.
- **Learn:** runit, elogind.
- **Related:** `files/etc/sv/agetty-generic/run`.
- **Easy change:** None. Note that an `elogind` update can overwrite it (see
  known issues).

#### `files/etc/sv/agetty-generic/run`
- **What:** A replacement for the package's console login service.
- **Does:** Makes the text-screen logins wait until dbus and elogind are
  ready, so logging in on screen 1 always gets a proper desktop session.
- **Learn:** runit.
- **Related:** `elogind.wrapper`.
- **Easy change:** None. A `runit-void` update can overwrite it.

#### `files/etc/xbps.d/10-universalrepository.conf`
- **What:** One line of xbps config.
- **Does:** Adds the Universal repository, so Noctalia gets updates.
- **Learn:** xbps repositories.
- **Related:** `installer/iso/guest-build.sh` (uses the same URL to download
  Noctalia for the ISO).
- **Easy change:** Add more `repository=<url>` lines, or more files like it.
