# Update a Void system you already have

`void-sync` brings a Void Linux system that is already installed (with runit)
up to what the installer sets up, without reinstalling. Use it on a machine
that runs an older version of this setup, or on any other Void install you
want to try it on.

## Run it

From a checkout of this repository:

    git pull                  # the newest installer, each time
    sh void-sync --dry-run    # shows every change; needs no root
    sudo sh void-sync         # asks before each part

Other options:

- `--yes`: takes every default answer without asking.
- `--user NAME`: only this account (repeat it for more). Without it, the
  account that ran `sudo` is used; as plain root it asks about each account.

A second run changes nothing. What a real run prints is also kept in
`/var/log/void-sync.log`.

## What it never does

- It never touches disks, partitions, Btrfs subvolumes, the kernel, dracut or
  the bootloader. Those packages are left out of the package list.
- It never installs fish (or tmux, helix...) on the host. Those live in boxes.
- It never deletes a file. Every file it replaces is kept as `NAME.bak` (or
  `NAME.bak.1`, ...), and it shows each one before asking.
- It leaves the network setup as it is.

## The parts, in order

Each part shows what it would add or replace, then asks. The default answer
is in capitals: `[Y/n]` means Enter says yes.

| Part | What it does | Default |
| --- | --- | --- |
| Snapshot | `snap new "before void-sync"` when `snap` exists and `/` is Btrfs | yes |
| Repository | Adds the Universal repository, where Noctalia comes from | yes |
| Packages | Installs what `system/packages.txt` lists and is missing (not the kernel, firmware or boot packages). A package your repositories don't have is skipped with a warning | yes |
| Session files | `void-session`, `~/.local/bin` on `PATH`, `void-dotfiles` | yes |
| Terminal chooser | `void-term` | yes |
| Automount | Disks and phones under `/media/<you>`, from the next boot | yes |
| Fonts | Noto first | yes |
| Fixes | The installer's fixes for elogind and the login prompts. They replace package files, so a package update puts the originals back | no |
| Services | `/etc/shells`, then udevd, dbus, elogind, polkitd and usbmuxd. It warns when seatd is on | yes |
| zram | Compressed swap in RAM. It warns when another zram service is on | yes |
| sudo | Lets the wheel group use sudo, only when sudo is installed and no wheel rule exists | yes |
| Boxes | `boxes`, `/etc/boxes/boxes.conf` (yours is kept), the shared image store, and downloading the image | yes |
| Mango | Launcher, terminal chooser, Noctalia and `boxes start` in `/etc/mango/config.conf` (not the keyboard) | yes |
| Each account | Groups (never wheel), id ranges for boxes, `void-session` as the login shell (it warns about a display manager), the same Mango changes in your own config (default no), and dotfiles (asks for a repository; empty skips) | yes |
| Old host tools | Offers to remove fish, tmux, helix, yazi and the other terminal tools from the host | no |

## Undoing it

- If it took a snapshot: `snap list`, then `sudo snap rollback <id>`.
- Otherwise put a `NAME.bak` back over `NAME`, turn a service off with
  `sudo rm /var/service/<name>`, and change a login shell back with
  `sudo usermod -s /bin/bash <you>`.

## Keeping it in step with the installer

`void-sync` loads the installer's own functions (`installer/backend/lib.sh`)
and files (`system/`), so a change to the installer reaches it with
`git pull`. `system/sync.list` says which part brings each system file; the
tests fail when a file is missing from it.
