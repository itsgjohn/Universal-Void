# Void installer ISO

A live USB that installs a plain, understandable **Void Linux** system: glibc,
runit, Btrfs with snapshots and rollback (`snap`), and the Mango window
manager with the Noctalia shell. It uses under 500 MB of RAM when idle.

Flash the ISO to a USB stick and boot it. The installer starts by itself and
installs **without internet**: every package is on the stick.

## Get the ISO

GitHub builds it on every push to `main`. Open the **Actions** tab → the
newest green **Build ISO** run → **Artifacts** → `void-installer-iso`.

## Already running Void?

`void-sync` brings an existing Void system (runit) up to what the installer
sets up, without reinstalling and without touching disks, Btrfs or the
bootloader. From a checkout of this repository:

    sh void-sync --dry-run    # shows what it would change
    sudo sh void-sync         # asks before each part

See [docs/09-update-an-existing-void.md](docs/09-update-an-existing-void.md).

## Documentation

Start at [docs/README.md](docs/README.md).

## Layout

| Folder | Contents |
| --- | --- |
| `installer/` | The installer program (Zig), the install scripts (`backend/`), the ISO build (`iso/`) |
| `system/` | What the installed system is made of: package list, `snap`, system files |
| `void-sync` | Brings an existing Void system up to what the installer sets up |
| `docs/` | How everything works and how to change it |
| `.github/workflows/` | The automatic ISO build |

The installer is a fork of Ryoku's installer front-end, licensed GPL-3.0
(`installer/LICENSE`, `installer/NOTICE`).
