# `system/`: what the installed system is made of

The backend copies this folder onto the new system. On the ISO it is
`universal/backend/setup/`.

### `system/packages.txt`
- **What:** A plain list of Alpine package names, one per line, `#` for
  comments. `name@testing` comes from Alpine's testing repository.
- **Does:** Everything installed on the host. The ISO carries all of them and
  their dependencies.
- **Learn:** apk.
- **Related:** `installer/backend/hooks/50-install-packages.sh`,
  `installer/iso/alpine/alpine-build.sh`.
- **Easy change:** Add or remove a line. Keep the host small: apps go in
  boxes.

### `system/bin/snap`
- **What:** POSIX shell script, installed as `/usr/local/sbin/snap`.
- **Does:** Read-only snapshots of `/` (subvolume `@`) in `/.snapshots`, a
  GRUB entry for each, and rollback. Commands: `list`, `take`, `rollback`,
  `prune`, `grub`, `grub-update`. Keeps the newest 3, and all from the last
  3 days, whichever is more. Needs only btrfs-progs.
- **Learn:** Btrfs subvolumes, GRUB.
- **Related:** `files/etc/apk/commit_hooks.d/snap.pre-commit`,
  `files/etc/grub.d/41_snapshots`, `files/etc/local.d/snap.start`, the test
  `installer/dev/test-snap.sh`.
- **Easy change:** `KEEP` and `DAYS` near the top.

### `system/boxes/`
- **What:** The `boxes` command (POSIX sh), its settings, templates and
  helpers. Explained in [system/boxes/README.md](../../system/boxes/README.md).
- **Does:** `install.sh` installs it: `boxes` to `/usr/local/bin`,
  `boxes.conf` and `templates/` to `/etc/boxes`, `helpers/` (the `vm` command)
  to `/usr/local/share/boxes/helpers`.
- **Related:** `installer/backend/hooks/65-boxes.sh`,
  `installer/dev/test-boxes.sh`.
- **Easy change:** The `image` lines in `boxes.conf`; the templates.

### `system/files/`
Copied over the new system as it is: `system/files/etc/foo` becomes
`/etc/foo`. Programs must be listed in `exec_files` in
`installer/backend/lib.sh`.

| File | Does |
| --- | --- |
| `etc/apk/commit_hooks.d/snap.pre-commit` | apk runs it before every change: a snapshot of `/` noted with what apk was asked to do. Never stops apk. |
| `etc/grub.d/41_snapshots` | Adds the "Snapshots (read-only)" submenu to GRUB, with an entry for each kept snapshot. |
| `etc/local.d/snap.start` | At the boot after a rollback: deletes what is no longer kept and rewrites the GRUB menu. |
| `etc/init.d/zram`, `usr/lib/universal/zram.sh`, `etc/sysctl.d/10-zram.conf` | Compressed swap in RAM: half the RAM, at most 8 GiB. Settings in `/etc/zram.conf`. |
| `etc/init.d/media` | At boot: makes `/` a shared mount (so boxes see new drives), `/media`, and each account's `/run/user/<uid>`. |
| `etc/init.d/automount`, `usr/libexec/universal/automount` | Mounts drives and phones under `/media` as they come and go. |
| `etc/init.d/boxes-load`, `usr/libexec/boxes/load-image` | Loads box images into the shared store; the service does it at the first boot when the installer couldn't. |
| `etc/containers/containers.conf.d/50-universal.conf` | Podman without systemd: cgroups directly, events to a file. |
| `etc/fuse.conf` | Lets boxes read FUSE mounts (config layers, phones). |
| `etc/doas.d/20-wheel.conf` | Administrators (group `wheel`) may use `doas`. |
| `etc/doas.d/30-boxes.conf` | Members of `boxes` may run `boxes` as the `boxes` account, for shared boxes. |
| `etc/profile.d/10-user-bin.sh` | Adds `~/.local/bin` to `PATH`, after the system folders. |
| `etc/profile.d/20-runtime-dir.sh` | Sets `XDG_RUNTIME_DIR` (there is no logind). |
| `etc/profile.d/90-desktop.sh` | A login on a screen starts the boxes and enters the desktop box. |

- **Easy change:** Any file you understand; add new ones at the path they
  should have.
