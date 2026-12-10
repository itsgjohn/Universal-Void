# Known issues and open items

None of these stop the system from working. They are things not done or not
tested yet.

## Not tested yet

- **Real hardware.** Everything was tested in virtual machines only. Wi-Fi in
  the installer and NVIDIA graphics are the most likely trouble spots (only
  `mesa` drivers are installed).
- **An install with internet:** cloning the dotfiles, copying the Wi-Fi
  connection to the new system, and the time zone set to "auto".
- **Booting a snapshot from the GRUB menu** ("Void snapshots"). It may need
  grub-btrfs's overlayfs hook to work.
- **The GitHub build itself.** It uses the same `build-iso.py` that passed
  here, but the first run on GitHub happens after your first push. If it
  fails, see "When a build fails" in [03-github.md](03-github.md).

## Your dotfiles (github.com/itsgjohn/dotfiles)

- `foot.ini` includes `~/.config/foot/themes/noctalia`. That file doesn't
  exist on a fresh install, so every new terminal shows a red "failed to open"
  line. Fix: remove that `include=` line, or commit the theme file.
- Your `mango/config.conf` replaces the system one completely. That means the
  keyboard layout picked in the installer is ignored, and `hardware.conf` sets
  `xkb_rules_layout=us` instead.
- `apps.conf` binds Super+Space to `rofi` and Super+S to `firefox`. Neither is
  installed: add them to `system/packages.txt`, or change the keys.
- The repository must stay **public**, and its `link.sh` must stay
  executable, or the installer can't use it.

## Updates can undo two fixes

`system/files/` replaces a few files that belong to packages:
`usr/libexec/elogind/elogind.wrapper` and `etc/sv/agetty-generic/run`. An
update of `elogind` or `runit-void` can put the originals back. If logins or
the desktop break after an update, copy those two files back from this
repository.

## Smaller things

- **RAM:** idle use measured 465-476 MiB, against a goal of 500. Not much room
  left. Noctalia (~250 MB) and Mango (~160 MB) use most of it.
- grub-btrfs names snapshots by their path, not by `snap`'s note.
- On the plain Linux console, only part of the big welcome logo shows (its dim
  colours turn black).
- The Username field starts filled with `you`.
- The keymap, locale and time zone lists haven't been clicked through on the
  real ISO.
- `snap`'s `@old-*` subvolumes (left by a rollback) are never deleted
  automatically. See [08-using-the-system.md](08-using-the-system.md).

## Left out on purpose, for now

- Disk encryption (the screen exists but is hidden in
  `installer/src/model.zig`, in `steps()`).
- UPower and BlueZ services, so Noctalia shows no battery or Bluetooth
  information.
- Xwayland, so old X11 programs won't run.
- `intel-ucode` and `wireless-regdb`.
- JetBrains Mono (Void only ships it inside very large font packs; there is
  no font choice any more).
- Size limits for home folders.

## Licence note

The installer is a fork of Ryoku's installer, under GPL-3.0. Keep
`installer/LICENSE`, `installer/NOTICE` and `installer/licenses/`. If you give
the ISO to others, they must be able to get the installer's source code. A
public GitHub repository covers that.

`installer/licenses/MIT.txt` has one line (colorprofile, x/ansi) without
copyright years. Fill those in before you hand the ISO to anyone.
