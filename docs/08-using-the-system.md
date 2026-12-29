# Using the installed system

## Logging in

There is no graphical login screen. Log in on a text screen (Ctrl+Alt+F1 to
F6). The login starts your boxes and opens a console in the **desktop box**,
whose shell opens a tmux session picker. Start your compositor from there,
or from your own fish config: the desktop box has only the Wayland plumbing,
and you install the compositor and the rest in it.

Leaving the desktop box brings you back to the host shell, BusyBox `ash`.
The host has no fish, tmux or other terminal tools: they live in the boxes.
To stay on the host shell at login, create `~/.config/boxes/no-desktop`.
Root, logins over ssh and the serial console always get the host shell.

## Boxes

`boxes` makes Podman containers from templates. Every box is rootless: it runs
as you, and `sudo` inside it needs no password.

```sh
boxes cli work          # a box from the cli template, named work
boxes enter work        # a shell in it
boxes list              # your boxes and the shared ones
boxes templates         # the templates you can use
```

Every box has your real home. Only `~/.config` and `~/.local` are its own:
its changes there sit on top of yours and the system's defaults.

| Template | What the box gets |
| --- | --- |
| `cli` | The base image. No disks, screen or GPU. |
| `gui` | `/media`, the screen and sound, the GPU. |
| `vm` | What `gui` has, plus `/dev/kvm` and the `vm` command (QEMU). |
| `desktop` | What `gui` has, plus keyboards, mice and seatd. The login starts it. |

A box can be **yours** (the default) or **shared** (`--shared`): shared boxes
run as the `boxes` account, and everyone can use them: every account is in
the `boxes` group, including ones added later. `boxes create` ends by saying
whose the box is. The desktop box is always yours, so login never asks. The
images live in one read-only store, `/usr/lib/containers/storage`, that every
account reads. The full list of commands and template keys is in
`/usr/local/share/boxes/README.md` (in this repository:
`system/boxes/README.md`).

In a `vm` box, `vm start <name>` opens the VM in a window and draws its screen
with your GPU when it can, and on the CPU when it can't (`--gpu off` always
uses the CPU).

Root's settings are in `/etc/boxes/boxes.conf` (the image each template uses).
You can add templates of your own in `~/.config/boxes/templates`.

## Your settings in a box

In every box, `~/.config` and `~/.local` are three layers, top first:

1. the box's own changes (kept in `~/.boxes/<name>/`),
2. your own `~/.config` and `~/.local` on the host,
3. the system's defaults: the dotfiles in `/usr/local/share/dotfiles`.

So a change you make in one box stays in that box, a file you put in your
host `~/.config` reaches every box, and the dotfiles fill in the rest.
`boxes create … --defaults=no` leaves out the third layer.

The dotfiles are a normal git clone, owned by root. To change them for
everyone:

```sh
doas git -C /usr/local/share/dotfiles pull
doas git -C /usr/local/share/dotfiles commit -am "…"
doas git -C /usr/local/share/dotfiles push
```

## Drives and phones

The `automount` service mounts drives under `/media/<label>` as they are
plugged in, internal ones included, and unmounts them when they go.
Partitions the system uses (in `/etc/fstab`, EFI, Windows recovery) are left
alone. FAT, exFAT and NTFS drives belong to the `storage` group. iPhones
(unlock and tap Trust) and Android phones (choose File transfer) are mounted
there too. `gui`, `vm` and `desktop` boxes see `/media`.

## Disk layout

| Part (subvolume) | Mounted at | Undone by `snap rollback`? |
| --- | --- | --- |
| `@` | `/` | **yes**, this is the system |
| `@home` | `/home` | no, your files never roll back |
| `@snapshots` | `/.snapshots` | no, it holds the snapshots |
| `@log` | `/var/log` | no, so you can still read what went wrong |
| `@cache` | `/var/cache` | no |
| `@swap` | `/swap` | only exists if you chose a swapfile |

## Updates and snapshots with `snap`

Update with apk as usual: `doas apk upgrade`. Before apk changes anything, it
takes a snapshot of `/` by itself, named after the change ("apk: …").

| Command | What it does |
| --- | --- |
| `snap list` | Lists the snapshots, newest last, with their date and note. |
| `doas snap take "note"` | Takes a snapshot now. |
| `doas snap rollback <n>` | Makes snapshot n the system from the next boot. |
| `doas snap prune` | Deletes the snapshots no longer kept. |

It keeps the newest 3 snapshots, and every snapshot from the last 3 days,
whichever is more. Each kept snapshot has an entry in the GRUB menu, under
**Snapshots (read-only)**.

**If the system doesn't boot,** pick an older snapshot there. It starts
read-only, with any changes kept only in memory. Look around, then run
`doas snap rollback <n>` from it and reboot. The rollback first takes one more
snapshot ("before rollback to n"), and keeps the system you left as
`@old-<time>` until the next boot, when it is deleted.

## Programs

- On the host: `doas apk add <name>`, `doas apk del <name>`,
  `apk search <word>`. Keep the host small; most programs belong in a box.
- In a box: use the box's own package manager (`sudo dnf install …` in the
  Fedora image).
- To have a host program on **every future install** too, add it to
  `system/packages.txt` in this repository.

## Services (programs that run in the background)

```sh
rc-status                         # what's running
doas rc-update add bluetooth      # turn one on at boot
doas rc-service bluetooth start   # start it now
doas rc-update del bluetooth      # turn it off at boot
```

Turned on by the installer: udev, dbus, seatd, networkmanager, chronyd,
zram, media, automount and local (and the base Alpine services).

## Network

NetworkManager runs the network. From the host shell:
`doas nmcli device wifi connect <name> --ask`.

## Your PATH

Your login adds `~/.local/bin` (with the commands that `boxes export-bin`
exports) to `PATH`, after the system folders, through
`/etc/profile.d/10-user-bin.sh`.
