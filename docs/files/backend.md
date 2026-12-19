# `installer/backend/`: the scripts that really install

All of these are POSIX shell. They **erase disks**: only run them on the live
USB or in a VM. They read your answers only from `VOID_…` variables. The full
table is in `installer/README.md`, section "Environment".

To read the backend, start with `void-install-backend`, then read the hooks in
number order. Each hook is short and reads top to bottom. The only thing one
hook passes to the next is what it wrote to the disk under `/mnt`.

### `void-install-backend`
- **What:** POSIX shell script, the entry point.
- **Does:** Runs every `hooks/NN-*.sh` in number order and stops at the first
  failure. Before each hook it prints `@@STEP <name>`, which moves the
  installer's progress bar, and at the end `@@DONE`.
- **Learn:** POSIX sh.
- **Related:** `installer/src/install.zig` and `stream.zig` (start it and
  read its output).
- **Easy change:** None needed.

### `lib.sh`
- **What:** POSIX shell, a library of functions every hook loads first
  (`. lib.sh`).
- **Does:** Shared helpers: `say`/`warn`/`die` (print, or stop with an
  error), `in_target` (run a command inside the new system), `setup_dir`
  (where `system/` is), `package_list`, `subvolumes` (the list of Btrfs
  parts), `fstab_lines`, `exec_files` (which system files are programs),
  `runlevels` (the services and when they start), `initramfs_features`,
  `grub_cmdline`, `groups_for` (an account's groups), `boxes_conf`, name and
  URL checks, and more. Each function has a comment above it.
- **Learn:** POSIX sh functions.
- **Related:** every hook; tested by `installer/dev/test-backend.sh`.
- **Easy change:** `runlevels` (services), `groups_for` (which groups new
  accounts get), `BTRFS_OPTS` (mount options).

### The hooks (`hooks/`)

| Hook | Does | Easy change |
| --- | --- | --- |
| `10-preflight.sh` | Checks everything and **changes nothing**: the chosen strategy and the typed `ERASE`, the disk and partitions, UEFI, that the package repository and list exist, that the tools are there. Unmounts a failed earlier attempt. | The EFI partition minimum (256 MiB) |
| `20-partition.sh` | "Whole disk": wipes the disk and writes a new GPT partition table with a 512 MiB EFI partition and a root partition using the rest. "Custom": does nothing. | ESP size via `VOID_ESP_MIB` |
| `30-filesystems.sh` | FAT32 on the EFI partition, Btrfs on root, then the subvolumes `@`, `@home`, `@snapshots`, `@log`, `@cache` (and `@swap`). | Add a subvolume: one more `'@name /mount/point'` entry in `subvolumes` in `lib.sh`. Hooks 30 and 40 and `/etc/fstab` all follow that list |
| `40-mount.sh` | Mounts all of these under `/mnt`, plus the EFI partition at `/mnt/boot/efi`. Creates the swapfile if one was chosen. | Mount options: `BTRFS_OPTS` in `lib.sh` |
| `50-install-packages.sh` | `apk add` into `/mnt`: `system/packages.txt`, from the ISO's repository (and Alpine's when online). Then writes the new system's repository list. | Nothing: edit `system/packages.txt` instead |
| `60-configure.sh` | Host name, time zone, console keymap, language and keyboard layouts, copies `system/files/` and `snap`, the kernel modules containers need, `/etc/fstab`, **turns on the services** (`runlevels` in `lib.sh`), copies the Wi-Fi connection if online, builds the boot image (initramfs). | `runlevels` in `lib.sh` |
| `65-boxes.sh` | Installs boxes from `system/boxes/`, writes `/etc/boxes/boxes.conf` for your image choice, sets up the shared image store and loads the images from the ISO (or pulls your own image when online). Never fails the install over an image. | The messages it prints |
| `70-accounts.sh` | Creates the `storage` and `boxes` groups and the `boxes` service account, your administrator account and the other people, sets their passwords (already encrypted by the installer), locks root or sets its password. | `groups_for` in `lib.sh` |
| `80-bootloader.sh` | Installs GRUB onto the EFI partition (also as the fallback `EFI/BOOT/BOOTX64.EFI` on a whole disk), turns on os-prober so Windows shows in the menu, writes its settings. | GRUB settings it writes to `/etc/default/grub` |
| `90-finish.sh` | Dotfiles: clones your dotfiles repository to `/usr/local/share/dotfiles` when online; offline it uses the copy on the ISO if it came from the same address. Takes the first snapshot "fresh install", writes the GRUB menu (with the snapshot in it), unmounts. | The warning it prints when there are no dotfiles |

**Learn (for all hooks):** POSIX sh, then partitioning (`sfdisk`), Btrfs,
apk, OpenRC and GRUB as you go. When you add or rename a hook, the same name
must also be added to `stages` in `installer/src/install.zig`. The tests
check that the two match.
