# Using the installed system

## Logging in

There is no graphical login screen. Log in on **screen 1** (the first text
screen) and Mango with Noctalia starts by itself. When Mango quits, you get a
bash shell. Logging in on any other screen (Ctrl+Alt+F2…) or over ssh gives a
normal bash shell. bash is the login and script shell; fish, tmux, helix,
yazi and the other terminal tools live in your boxes, not on the system.

## The terminal

**Alt+Return** opens a terminal that asks what to open:

1. **cli**: the `cli` box, your terminal tools with the whole system visible.
2. **boxes**: one of your boxes, from a list.
3. **host**: plain bash on this computer, outside any box.

Type `d1` (or `d2`, `d3`) to open that choice and make it the default: from
then on Alt+Return opens it straight away. **Alt+Ctrl+Return** always shows
the choices, and `c` there clears the default. The default is kept in
`~/.config/void-term/default`.

## Boxes

`boxes` makes Podman containers for your account from templates (`cli`, `gui`,
`vm`); `boxes help` lists the commands, and `/usr/local/share/boxes/README.md`
explains them. The image is shared by every account (in
`/usr/lib/containers/storage`); each account has its own boxes. The installer
writes your image choice to `/etc/boxes/boxes.conf`; change the `image` line
there to switch, or set `image = none` to have no image. Boxes are started at
every login (`boxes start`), so they see the new desktop and sound.

## Drives and phones

Disks inside the computer and plugged-in drives are mounted under
`/media/<you>` when you log in or plug them in, and a notification says where.
Partitions the system uses (in `/etc/fstab`, EFI, Windows recovery) are left
alone. iPhones (unlock and tap Trust) and Android phones (choose File
transfer) are mounted there too, and unmounted when you unplug them. Running
boxes see new drives as they appear.

## Disk layout

| Part (subvolume) | Mounted at | Undone by `snap rollback`? |
| --- | --- | --- |
| `@` | `/` | **yes**, this is the system |
| `@home` | `/home` | no, your files never roll back |
| `@snapshots` | `/.snapshots` | no, it holds the snapshots |
| `@log` | `/var/log` | no, so you can still read what went wrong |
| `@cache` | `/var/cache/xbps` | no (downloaded packages) |
| `@swap` | `/swap` | only exists if you chose a swapfile |

## Snapshots and updates with `snap`

Run it with `sudo`.

| Command | What it does |
| --- | --- |
| `snap update` | **The way to update.** Checks there's 2 GB free, takes a snapshot "before update", updates everything, keeps the newest 10 snapshots. |
| `snap list` | Lists all snapshots. "(booted)" marks the one running. |
| `snap new "note"` | Takes a snapshot now. |
| `snap del <n>` | Deletes snapshot n. |
| `snap rollback <n>` | Makes snapshot n the system again and reboots. |

A rollback keeps the system you left as `@old-<date>`, so you can undo the
rollback too. These are never deleted automatically. To remove one:

```sh
sudo mount -o subvolid=5 /dev/<root partition> /mnt
sudo btrfs subvolume list /mnt
sudo btrfs subvolume delete /mnt/@old-20261203-101500
sudo umount /mnt
```

**If the system doesn't boot:** in the GRUB menu, open "Void snapshots" and
pick an older snapshot. Then run `sudo snap rollback <n>` from it. (This path
is untested.) Otherwise, boot the live USB and look at the disk.

## Programs

- Install: `sudo xbps-install <name>`. Remove: `sudo xbps-remove -R <name>`.
  Search: `xbps-query -Rs <word>`.
- To have a program on **every future install** too, add it to
  `system/packages.txt` in this repository.

## Services (programs that run in the background)

```sh
sudo sv status /var/service/*                  # what's running
sudo ln -s /etc/sv/bluetoothd /var/service/    # turn one on
sudo rm /var/service/bluetoothd                # turn it off
```

Turned on by the installer: `udevd dbus elogind polkitd NetworkManager
usbmuxd zram grub-btrfs`.

## Firmware

The installer prunes firmware to save space (a few hundred MiB less than a
plain install). It removes firmware only for **internal PCI hardware this
machine doesn't have** (for example `amdgpu/` on an Intel laptop). It keeps
firmware for the devices present, for every driver that can drive a USB
device (so a Wi-Fi dongle still works), and for files no driver claims (CPU
microcode). It ties files to drivers using the module declarations and
linux-firmware's `WHENCE` file. When unsure, it keeps the file. The install
log shows `firmware-prune: pruned N files (X MiB)`.
`/etc/xbps.d/90-firmware-prune.conf` stops updates from unpacking the pruned
files again.

```sh
sudo firmware-prune -n      # after a hardware change: show what would happen
sudo firmware-prune         # prune again; restores files now needed
sudo firmware-prune --all   # undo everything: removes the conf, reinstalls
                            # every linux-firmware* package (needs a repo)
```

If you add an internal card (a new graphics card, say), run
`sudo firmware-prune` once so its firmware comes back. Restoring needs a
package repository, so be online.

## When something breaks

- **The desktop doesn't start:** log in on screen 2 and read `~/.mango.log`. A
  red bar at the top of Mango means a line in its config is wrong.
- **Logins or the desktop broke after an update:** see "Updates can undo two
  fixes" in [06-known-issues.md](06-known-issues.md).

## Your dotfiles

If the install had internet, the installer checked your dotfiles repository
out over your home folder with `void-dotfiles`, as a bare repository: git's
data is in `~/.config/dotfiles.git`, and the files are in their real places
(`~/.config/...`, `~/.local/...`). There is no `.git` in `~`, so use
`git --git-dir=$HOME/.config/dotfiles.git --work-tree=$HOME` (your dotfiles'
`dot` command) in place of `git`: `dot status` lists only your dotfiles, and
`dot diff` shows what you changed. A file that was already there and that the
repository replaced is kept next to it as `NAME.bak`. Without internet, the
installer leaves `~/DOTFILES.txt`, which says to run `void-dotfiles <url>`
once you are online.

Your login adds `~/.local/bin` (your dotfiles' scripts and the commands that
`boxes export-bin` exports) to `PATH`, after the system folders, through
`/etc/profile.d/void-user-bin.sh`.
