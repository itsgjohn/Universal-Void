# boxes

`boxes` makes Podman containers ("boxes") for your user from templates, so apps
run in boxes instead of being installed on the host. Every script here is
POSIX sh.

```
boxes <template> <name> [-p HOST:BOX]...   make a box from a template
boxes enter <name>                          open a shell in a box (fish, else bash, else sh)
boxes run <name> <command...>               run one command in a box
boxes list                                  list your boxes
boxes rm <name>...                          remove boxes (your files stay)
boxes templates                             list the templates you can use
boxes upgrade <name>...                     pull the newer image and remake the box
boxes start [name...]                       run at login: start boxes, reconnect sockets
boxes export <name> <app>                   add a box's app to your app menu
boxes export-bin <name> <command>           make a box's command runnable on the host
boxes unexport <name> <app-or-command>      remove an exported app or command
```

`enter` and `run` start in the folder you are in when the box can see it, and
in your home otherwise. `upgrade` remakes the box from the same template and a
freshly pulled image: your home is untouched, but anything you installed inside
the box with dnf is gone. `rm` also removes what you exported from that box.

Images are shared by every user on the computer; boxes are per user.

## Shipped templates

| template | what the box sees |
|---|---|
| `cli` | The whole host: its `/` at `/run/host`, and `/tmp`, `/media`, `/mnt`, your home and your runtime folder at their real paths. Privileged, host processes and network, full D-Bus. `on-host <command>` runs a command on the host (for example `on-host sudo hx /etc/fstab`). |
| `gui` | Only your home and `/media/$USER`. Wayland, PipeWire/Pulse sound, GPU (`/dev/dri`), the host's fonts and icons read-only, filtered D-Bus (notifications, tray icons, portals, media keys). Its own private runtime folder. |
| `vm` | Everything `gui` has, plus `/dev/kvm`, and the `vm` command (below). |

## Template files

A template is a `<name>.box` file of `key = value` lines; lines starting with `#`
are comments. Templates are looked up in three folders, and a file in a later
folder replaces one with the same name in an earlier folder:

1. shipped: `/usr/local/share/boxes/templates/`
2. system: `/etc/boxes/templates/`
3. yours: `~/.config/boxes/templates/`

| key | value | default |
|---|---|---|
| `from` | another template to start from; this file's lines are added on top | none |
| `image` | image for this template (boxes.conf can override it, see below) | from boxes.conf |
| `host` | `yes`: the whole host, as in `cli` | `no` |
| `network` | `host` (share the host's network), `boxes` (a private network for your boxes) or `none` | `host` |
| `port` | `HOST:BOX`, `IP:HOST:BOX` or `HOST:BOX/udp`; only with `network = boxes` | none |
| `mount` | `path`, `path:ro`, `path:/inside` or `path:/inside:ro` | none |
| `device` | a device such as `/dev/kvm`; `*` is allowed (`/dev/video*`) | none |
| `wayland` | `yes`: Wayland socket (and X11 if `DISPLAY` is set) | `no` |
| `sound` | `yes`: PipeWire and Pulse sockets | `no` |
| `gpu` | `yes`: `/dev/dri`, and NVIDIA when the host has it | `no` |
| `fonts` | `yes`: host `/usr/share/fonts` and `/usr/share/icons`, read-only | `no` |
| `dbus` | `full`, `filtered` (needs `xdg-dbus-proxy` on the host) or `none` | `none` |
| `env` | `NAME=value` | none |
| `helper` | a script from `share/boxes/helpers` copied into the box's `/usr/local/bin` | none |
| `flag` | one raw `podman create` argument per line, such as `--cap-add=SYS_PTRACE` | none |

`mount`, `device`, `port`, `env`, `helper` and `flag` can be given many times;
for the other keys the last line wins. Only `$HOME`, `$USER`, `$UID`,
`$XDG_RUNTIME_DIR` and a leading `~` are filled in; nothing in a template is run.
Your home is always mounted at its own path. Mounted folders follow new mounts
below them (`rslave`), so disks plugged in later show up.

A template can start from its own name to change the shipped one. For example
`~/.config/boxes/templates/gui.box`:

```
from  = gui
mount = ~/Music
```

or a new template, `~/.config/boxes/templates/dev.box`:

```
from  = cli
image = ghcr.io/you/dev:latest
env   = EDITOR=hx
```

A template can't be named after a command (`enter`, `run`, `list`, `rm`,
`templates`, `upgrade`, `start`, `export`, `export-bin`, `unexport`, `help`).

## Choosing images: boxes.conf

`boxes.conf` is read from the shipped folder, then `/etc/boxes/boxes.conf`, then
`~/.config/boxes/boxes.conf`; a later file wins.

```
image = <image>              every template that doesn't name its own image
image.<template> = <image>   one template
shell = fish                 the shell for `boxes enter`
```

A plain `image` line also replaces the `image.<template>` lines of the files
before it, so one line switches every template to your own image. `none` means
no image is set, and boxes then says so instead of making a box.

The image for a template is the first of: `image.<template>`, the template's own
`image` line, `image.<template it starts from>`, `image`.

Shipped defaults:

```
image     = ghcr.io/itsgjohn/podman-image:latest
image.gui = ghcr.io/itsgjohn/podman-image:gui
image.vm  = ghcr.io/itsgjohn/podman-image:vm
```

## Ports

All three shipped templates share the host's network, so whatever a box listens
on is on the host's `localhost`, and every other box reaches it there too.
For a box of its own, use `network = boxes` in a template: boxes on that network
reach each other by name, and `port` lines or `boxes <template> <name> -p 8080:80`
publish ports to the host.

## NVIDIA

When `/proc/driver/nvidia/version` exists on the host, boxes with `gpu = yes`
get the NVIDIA driver. If nvidia-container-toolkit has made a CDI spec
(`/etc/cdi/nvidia*.yaml`), boxes uses it. Otherwise it adds the `/dev/nvidia*`
devices and mounts the host's 64-bit NVIDIA libraries read-only in
`/usr/lib64/boxes-nvidia` (with `LD_LIBRARY_PATH`), plus the Vulkan, EGL and GBM
files and `nvidia-smi`. Without NVIDIA it adds nothing. Remake the box
(`boxes upgrade`) after a driver update.

## vm

Inside a `vm` box:

```
vm create <name> [--disk 40G] [--ram 4G] [--cpus 4] [--bios]
vm start <name> [--iso FILE] [--headless] [--display gtk|sdl]
vm list
vm stop <name> [--force]
vm rm <name> [-y]
```

Each VM lives in `~/VMs/<name>/` (`VM_DIR` changes this): `disk.qcow2`, `vm.conf`
and its UEFI settings. VMs run with plain `qemu-system-x86_64`, no libvirt and no
daemon: KVM when `/dev/kvm` works, UEFI (unless `--bios`), virtio disk and
network, and user-mode networking. Port 22 of the guest is on
`127.0.0.1:<ssh port>`, which `vm list` shows. `vm start` opens a window on your
Wayland desktop with whichever of gtk or sdl QEMU has; `--headless` runs it
without one. `vm stop` asks the guest to shut down as if you pressed its power
button and waits up to 60 seconds; `--force` cuts the power.

The vm image needs: `qemu-system-x86-core qemu-img edk2-ovmf socat` and one of
`qemu-ui-gtk` or `qemu-ui-sdl`.

## What the host needs

- `podman` with `crun` (needed for `--group-add keep-groups`), and subuid/subgid
  ranges for each user.
- `socat` for `on-host`; `xdg-dbus-proxy` for filtered D-Bus in `gui`.
- Your user in the `kvm` group for fast VMs.
- `/media/$USER` existing before a `gui` or `vm` box is made.
- A shared root mount (`mount --make-rshared /` at boot), so disks mounted later
  appear inside running boxes. Without systemd, `/` is private by default.
- `boxes start` run once at login, so boxes get the new Wayland and sound sockets.

## Install

```
sh install.sh [--prefix /usr/local] [--destdir DIR]
```
