# Universal installer ISO

A live USB that installs a small, understandable **Alpine Linux** host: apk,
OpenRC, Btrfs with snapshots and rollback (`snap`), Podman, and `boxes`. The
host stays CLI only. Apps, the terminal tools and the desktop itself run in
boxes (Podman containers made from templates).

Flash the ISO to a USB stick and boot it. The installer starts by itself and
installs **without internet**: every package and the default box images are on
the stick.

## Get the ISO

GitHub builds it on every push to `main`. Open the **Actions** tab → the
newest green **Build ISO** run → **Artifacts** → `universal-installer-iso`.
The same run boots the ISO in a virtual machine, installs it and checks the
installed system, its first snapshot and a rollback.

## Documentation

Start at [docs/README.md](docs/README.md). `boxes` has its own page:
[system/boxes/README.md](system/boxes/README.md).

## Layout

| Folder | Contents |
| --- | --- |
| `installer/` | The installer program (Zig), the install scripts (`backend/`), the ISO build (`iso/`) |
| `system/` | What the installed system is made of: package list, `snap`, `boxes`, system files |
| `docs/` | How everything works and how to change it |
| `.github/workflows/` | The automatic ISO build and its checks |

The installer is a fork of Ryoku's installer front-end, licensed GPL-3.0
(`installer/LICENSE`, `installer/NOTICE`). Names in the code still say "void"
(`void-installer`, `VOID_*` variables) from when it installed Void Linux.
