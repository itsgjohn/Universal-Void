# Void installer ISO

A live USB that installs a plain, understandable **Void Linux** system: glibc,
runit, Btrfs with snapshots and rollback (`snap`), and the Mango window
manager with the Noctalia shell. It uses under 500 MB of RAM when idle.

Flash the ISO to a USB stick and boot it. The installer starts by itself and
installs **without internet**: every package is on the stick.

## Get the ISO

GitHub builds it on every push to `main`. Open the **Actions** tab → the
newest green **Build ISO** run → **Artifacts** → `void-installer-iso`.

## Documentation

Start at [docs/README.md](docs/README.md).

## Layout

| Folder | Contents |
| --- | --- |
| `installer/` | The installer program (Zig), the install scripts (`backend/`), the ISO build (`iso/`) |
| `system/` | What the installed system is made of: package list, `snap`, system files |
| `docs/` | How everything works and how to change it |
| `.github/workflows/` | The automatic ISO build |

The installer is a fork of Ryoku's installer front-end, licensed GPL-3.0
(`installer/LICENSE`, `installer/NOTICE`).
