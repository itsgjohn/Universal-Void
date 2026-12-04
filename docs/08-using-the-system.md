# Using the installed system

## Logging in

There is no graphical login screen. Log in on **screen 1** (the first text
screen) and Mango with Noctalia starts by itself. When Mango quits, you get a
fish shell. Logging in on any other screen (Ctrl+Alt+F2…) or over ssh gives a
normal shell.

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

## When something breaks

- **The desktop doesn't start:** log in on screen 2 and read `~/.mango.log`. A
  red bar at the top of Mango means a line in its config is wrong.
- **Logins or the desktop broke after an update:** see "Updates can undo two
  fixes" in [06-known-issues.md](06-known-issues.md).

## Your dotfiles

If the install had internet, the installer cloned your dotfiles repository
into `~/.dotfiles` and ran its `link.sh`. That script links each file into
your home folder. Editing `~/.config/...` therefore edits the repository, and
`git -C ~/.dotfiles diff` shows what you changed. Without internet, the
installer leaves instructions in `~/DOTFILES.txt` instead.
