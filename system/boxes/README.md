# boxes

`boxes` makes Podman containers ("boxes") from templates, so apps run in boxes
instead of on the host. It is rootless: a box runs as you, and `sudo` inside it
needs no password. Every script here is POSIX sh.

```
boxes create <template> <name> [options]   make a box (also: boxes <template> <name>)
    -p HOST:BOX     publish a port (only with network = private)
    --shared        a box for the boxes group, run by the boxes account
    --mine          a box of your own (the default)
    --suite=no      don't add the tool suite to an image that lacks it
    --defaults=no   no system dotfiles under this box's ~/.config and ~/.local
    -- FLAGS...     extra podman create flags
boxes enter <name>                          open a shell in a box (fish, else bash, else sh)
boxes run <name> <command...>               run one command in a box
boxes start [name...]                       start boxes; at login it also starts the helpers
boxes stop <name...>                        stop boxes
boxes exists <name>                         exit 0 if you have that box
boxes list                                  your boxes, and the shared ones
boxes rm [--purge] <name...>                remove boxes; --purge also deletes their files
boxes templates                             the templates you can use
boxes upgrade <name...>                     pull the newer image and remake the box
boxes export <name> <app>                   add a box's app to your app menu
boxes export-bin <name> <command>           make a box's command runnable outside it
boxes unexport <name> <app-or-command>      remove an exported app or command
```

`enter` and `run` start in the folder you are in when the box can see it, and
in your home otherwise. `upgrade` remakes the box from a freshly pulled
image: what was installed inside it with the package manager is gone, its
files and layers stay. `rm` keeps a box's files in `~/.boxes/<name>` (a new
box with that name uses them); `rm --purge` deletes them, also
later, after the box itself was removed.

## Templates

Every box has your real home. Only `~/.config` and `~/.local` are its own
(see the layers below).

Root's templates are in `/etc/boxes/templates` and can't be changed by users.
You can add your own in `~/.config/boxes/templates`, but not with the name of
one of root's.

| template | what the box gets |
|---|---|
| `cli` | The base image. No disks, desktop or GPU. |
| `gui` | The Helium image. `/media` (disks and phones), the runtime folder (Wayland, PipeWire, D-Bus), the GPU. |
| `vm` | Everything `gui` has, plus `/dev/kvm` and the `vm` command (QEMU). |
| `desktop` | The desktop image: what `gui` has, plus keyboards and mice, seatd, your Podman socket and the system D-Bus. The login script starts it. |

A template is a `<name>.box` file of `key = value` lines; `#` starts a comment.

| key | value | default |
|---|---|---|
| `from` | a template to start from (root's templates start only from root's) | none |
| `image` | the image (root's `/etc/boxes/boxes.conf` can override it) | `image` in boxes.conf |
| `network` | `host`, `private` (a network for your boxes, with ports) or `none` | `host` |
| `port` | `HOST:BOX`, only with `network = private` | none |
| `media` | `yes`: `/media`, where disks and phones are mounted | `no` |
| `session` | `yes`: your whole runtime folder, so Wayland, sound and D-Bus work | `no` |
| `gpu` | `yes`: `/dev/dri`, and NVIDIA when the host has its driver | `no` |
| `mount` | `path`, `path:ro`, `path:/inside` or `path:/inside:ro` | none |
| `device` | a device such as `/dev/kvm`; `*` is allowed | none |
| `env` | `NAME=value`, or `NAME` to pass on the value you have when you enter | none |
| `helper` | a script from `/usr/local/share/boxes/helpers` put in the box | none |
| `suite` | `no`: never add the tool suite | `yes` |
| `defaults` | `no`: no system dotfiles in the layers | `yes` |

Only root's templates can use these; in yours they are ignored with a warning,
and a template of yours that starts from one of root's loses them:

| key | value |
|---|---|
| `input` | `yes`: `/dev/input` and the udev database |
| `seat` | `yes`: seatd's socket (`/run/seatd.sock`) |
| `podman` | `yes`: your Podman socket, as `CONTAINER_HOST` |
| `sysbus` | `yes`: the system D-Bus |

The host's fonts (`/usr/share/fonts`) and icons (`/usr/share/icons`) are in
every box, read-only, under `/usr/local/share`.

## ~/.config and ~/.local

Each box has its own `~/.config` and `~/.local`, in three layers:

1. on top, the box's own changes (`~/.boxes/<name>/{config,local}/upper` on the host)
2. your `~/.config` and `~/.local` on the host
3. at the bottom, the system dotfiles in `/usr/local/share/dotfiles`

A file in a higher layer hides the same file below it. What a box writes goes
only into its own top layer, so boxes share nothing with each other (fish
history and zoxide are per box), and your host folders are never changed from a
box. Changes you make on the host show up in every box at once. A folder you
make on the host while a box already shows the same folder from the dotfiles
appears once the box restarts.

`~/.local/bin` comes first on `PATH` in every box. To leave out the system
dotfiles: `--defaults=no` for one box, or create `~/.config/boxes/no-defaults`
for all of them.

The layers are made with fuse-overlayfs on the host when a box starts; they
need `user_allow_other` in `/etc/fuse.conf`, and `/` mounted shared, which the
`media` service does at boot.

## The tool suite

Boxes have the tool suite (tmux, fish, helix, yazi, ripgrep, fd, fzf, zoxide,
bat, eza, file, git, sudo, less, socat). The Podman-Image images have it
already. An image from another distribution (Fedora, Debian, Ubuntu, Arch,
Alpine, openSUSE, Void) gets it once, through its own package manager, kept as
`localhost/boxes-suite:<image id>`; a package the distribution doesn't have is
skipped. `--suite=no` or `suite = no` makes the box from the plain image.

## Shared boxes

Every account is in the `boxes` group: the installer puts everyone it makes
there, `useradd` adds new accounts to it (`/etc/default/useradd`), and at boot
`/etc/local.d/boxes-users.start` adds any account that is missing (uid 1000 and
up, with a login shell) and gives it subuid and subgid ranges.

Members can make a box with `--shared` (they are asked when they give neither
`--shared` nor `--mine`; never for the desktop box, which is always yours).
When a box is ready, `boxes create` says whose it is: "'NAME' is ready, and it
is yours only" or "'NAME' is ready, shared with everyone in the boxes group".
A shared box belongs to the
`boxes` account: every member can enter it, run in it, stop, upgrade and
remove it, and `boxes list` shows it as shared. Its home is `/var/lib/boxes`,
not yours, and it gets no desktop sockets, so the desktop box can't be shared.
`/etc/doas.d/30-boxes.conf` lets members run only `/usr/local/bin/boxes` as
that account.

## Images

Images are kept once, read-only, in `/usr/lib/containers/storage`
(`additionalimagestores` in `/etc/containers/storage.conf`); every account
reads them from there. Root owns those files, and root isn't mapped in your
boxes, so the store keeps each file's real owner and mode in an xattr
(`force_mask = "shared"`, read through fuse-overlayfs): in a box, `sudo` is
root's and setuid, and `sudo dnf install` works. The installer puts the base and desktop images there;
the others are pulled into your own store when first used. Root picks the
images in `/etc/boxes/boxes.conf`:

```
image = ghcr.io/itsgjohn/podman-image:test           templates without an image of their own
image.gui = ghcr.io/itsgjohn/podman-image:test-gui   one template
```

## Boxes inside boxes

In a box with `session = yes` (gui, vm, desktop), `boxes` works too: it hands
the command to the host through a socket in your runtime folder, on a real
terminal, so `boxes enter` from a terminal in your desktop opens a shell in
another box. The host only ever runs `boxes` itself this way. `boxes start`
starts that helper and your Podman socket; the login script runs it. Since
these boxes see your whole runtime folder, they can reach everything in it:
they are for your own apps, not a sandbox for untrusted ones.

## NVIDIA

With `gpu = yes`, when the host has the NVIDIA driver loaded, the box gets
its devices and libraries (or the CDI spec, when nvidia-container-toolkit made
one). Nothing happens on computers without it.

## The GPU in virtual machines

`vm` boxes have the GPU (they take everything from `gui`). `vm start` uses it
for the guest's screen: QEMU's `virtio-vga-gl` with an OpenGL window (virgl),
so the guest's OpenGL is drawn by your real GPU. It does this when the box can
open a render node (`/dev/dri/renderD*`) and QEMU has `virtio-vga-gl`.
Otherwise, and when QEMU stops at start with it, the guest gets the plain
`virtio-vga` screen drawn on the CPU, and `vm start` says so.

| `vm start` | |
|---|---|
| `--gpu auto` (default; or `VM_GPU=auto`) | the GPU when it works, the CPU otherwise |
| `--gpu on` | the GPU, or an error |
| `--gpu off` | always the CPU |
| `--headless` | no window, so no GPU |

The guest needs the virtio-gpu driver (Linux has it; Windows needs a
virtio-gpu 3D driver, and gets the plain screen without one). Give 3D only to
guests you trust: QEMU warns that it widens what a guest can reach.

With NVIDIA's own driver, virgl is not supported by NVIDIA: QEMU often stops
at start with `eglInitialize failed`, and then `vm start` falls back to the
CPU. Where it does start, people report drawing errors with some driver
releases; use `--gpu off` if you see them.

