# Words used in these docs

| Word | Meaning |
| --- | --- |
| **ISO** | A file holding a whole bootable disc image. You write it to a USB stick. |
| **Live system** | A Linux that runs straight from the USB stick without being installed. |
| **Offline repository** | The folder of packages on the ISO (`apks/`), so installing needs no internet. |
| **apkovl** | Alpine's file of settings for its live system (`universal.apkovl.tar.gz` on the ISO). |
| **TUI** | Text user interface: a full-screen program in a terminal. Here, the installer's screens. |
| **Backend** | The shell scripts that really install (`installer/backend/`). |
| **Hook** | One of the numbered backend scripts, run in order. |
| **`VOID_…` variables** | How the TUI passes your answers to the backend. (The name is left from when it installed Void.) |
| **Install plan** | Everything the installer has decided from your answers, in one place (`plan.zig`): whether wiping the disk is allowed, and the `VOID_…` variables sent to the backend. |
| **Disk target** | The disk choice and its rules (`target.zig`): whole disk or custom, the boot partition, and why a choice is refused. |
| **Install attempt** | One run of the install (`attempt.zig`): its steps, log, failure and retry. |
| **Zig** | The programming language the TUI is written in. |
| **POSIX sh** | The plain, portable shell language. Every script here uses it, not bash. |
| **Alpine Linux** | The distribution the host is built from: small, with musl and BusyBox. |
| **apk** | Alpine's package manager (`apk add`, `apk del`, `apk upgrade`, `apk search`). |
| **OpenRC** | Alpine's service manager. A service is a script in `/etc/init.d/`, turned on with `rc-update add`. |
| **mkimage** | Alpine's own tool for building ISOs (`mkimage.sh` in Alpine's aports repository). |
| **doas** | Runs a command as root, like `sudo`. |
| **Podman** | Runs containers without a background daemon, and without root. |
| **Box** | A Podman container made by `boxes` from a template. Your apps run in boxes. |
| **Template** | A small `.box` file that says what a box gets: image, home folder, disks, screen, GPU. |
| **Image** | What a box starts from: a packed set of files, here from the Podman-Image repository. |
| **seatd** | Gives the desktop box the screen, keyboard and mouse. |
| **VM, QEMU, KVM** | A virtual machine; the program that runs it; Linux's hardware support that makes it fast. |
| **UEFI, ESP** | The modern PC firmware, and the small FAT partition ("EFI system partition") it starts boot loaders from. |
| **OVMF** | UEFI firmware for QEMU virtual machines. |
| **Secure Boot** | A UEFI feature that only starts signed boot loaders. It must be off for this system. |
| **GRUB** | The boot loader: the menu before Linux starts. |
| **Btrfs** | The filesystem used on the installed system. |
| **Subvolume** | A part of a Btrfs disk that can be mounted and snapshotted on its own (`@`, `@home`, …). |
| **Snapshot** | A frozen copy of a subvolume at one moment. It costs almost no space until files change. |
| **Rollback** | Making an older snapshot the running system again. |
| **zram** | Compressed swap kept in RAM, instead of a swap partition. |
| **Dotfiles** | Config files (their names start with a dot). Here, the default settings every box starts with. |
| **Golden frame** | A saved copy of how a screen should look. Tests compare against it. |
| **GitHub Actions, workflow** | GitHub's build service, and the recipe file it follows. |
| **Artifact** | A file a GitHub Actions run saves for download, here the ISO. |
| **Commit, push** | Save a set of changes in git; send them to GitHub. |
