# Known issues and open items

These are things not done or not tested yet.

## Tested, and how

- The installer's screens, its backend functions, `snap` (on a Btrfs image)
  and `boxes` (with the real images and rootless Podman) have automatic tests
  that run on every push.
- GitHub builds the ISO, boots it in a UEFI virtual machine and installs it
  without internet. It then boots the installed system and checks its
  services, zram, boxes, the dotfiles and `snap`; boots the first snapshot
  from the GRUB menu; rolls back to it; and checks the rollback
  (`installer/iso/e2e-install.py`).

## Not tested yet

- **Real hardware.** Everything was tested in virtual machines only. Wi-Fi in
  the installer, NVIDIA graphics (the driver is mounted into boxes when the
  host has it) and drives and phones under `/media` are the most likely
  trouble spots.
- **The desktop box on a real screen:** seatd, keyboards and mice, and a
  compositor you install in it.
- **An install with internet:** cloning the dotfiles, copying the Wi-Fi
  connection to the new system, and the time zone set to "auto".

## Smaller things

- The installer still calls the system "Void" on its screens (the product
  name and the big welcome letters), and its program is `void-installer`. See
  "The product name" in [04-easy-changes.md](04-easy-changes.md).
- The ISO's offline copy of the dotfiles is taken from the dotfiles
  repository's default branch.
- On the plain Linux console, only part of the big welcome logo shows (its dim
  colours turn black).
- The Username field starts filled with `you`.
- Only root controls NetworkManager from the host shell (`doas nmcli …`).
- The `gui` template has no D-Bus filtering: a `gui` box sees your whole
  session bus.

## Left out on purpose, for now

- Disk encryption (the screen exists but is hidden in
  `installer/src/model.zig`, in `steps()`).
- Size limits for home folders.
- Image tags that name the release (such as `fedora-44`), recipes for box
  images, and rebuilding boxes in place of upgrading inside them: planned for
  later.

## Licence note

The installer is a fork of Ryoku's installer, under GPL-3.0. Keep
`installer/LICENSE`, `installer/NOTICE` and `installer/licenses/`. If you give
the ISO to others, they must be able to get the installer's source code. A
public GitHub repository covers that.

`installer/licenses/MIT.txt` has one line (colorprofile, x/ansi) without
copyright years. Fill those in before you hand the ISO to anyone.
