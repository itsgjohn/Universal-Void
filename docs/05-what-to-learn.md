# What to learn, and in what order

You don't need all of this at once. Learn each topic when a change needs it.
The list goes from "needed for almost everything" to "only for deep changes".

| # | Topic | What you need it for in this project | Where to learn |
| --- | --- | --- | --- |
| 1 | **git basics** (`add`, `commit`, `push`, `log`, `diff`, `restore`) | Saving changes and sending them to GitHub, which builds the ISO | <https://git-scm.com/book/en/v2> chapters 1-2 |
| 2 | **The Linux shell** (moving around, editing files, `sudo`) | Everything | <https://linuxcommand.org/lc3_learning_the_shell.php> |
| 3 | **xbps**, Void's package manager | `system/packages.txt`, updating the installed system | <https://docs.voidlinux.org/xbps/index.html> |
| 4 | **runit**, Void's service manager | Which programs start at boot (`/etc/sv`, `/var/service`, `sv`) | <https://docs.voidlinux.org/config/services/index.html> |
| 5 | **Btrfs and subvolumes** | How snapshots and `snap rollback` work | <https://btrfs.readthedocs.io/en/latest/Subvolumes.html> |
| 6 | **POSIX shell scripting** (`sh`, not bash) | Everything in `installer/backend/`, `system/bin/snap`, `system/files/` | <https://www.grymoire.com/Unix/Sh.html>, and run `shellcheck` on what you write |
| 7 | **Mango and Noctalia config** | Your desktop: keys, bar, colours (in your dotfiles repository) | The Mango and Noctalia project pages on GitHub |
| 8 | **GitHub Actions** | `.github/workflows/build-iso.yml` | <https://docs.github.com/en/actions/writing-workflows/quickstart> |
| 9 | **GRUB and UEFI boot** | Only if booting breaks (`backend/hooks/80-bootloader.sh`) | <https://docs.voidlinux.org/installation/guides/fde.html> (the GRUB parts), the Arch wiki's "GRUB" page |
| 10 | **void-mklive** | Only to change how the live ISO is made (`installer/iso/guest-build.sh`) | <https://github.com/void-linux/void-mklive> README |
| 11 | **Python basics** | Only to change `installer/iso/build-iso.py` | <https://docs.python.org/3/tutorial/> |
| 12 | **Zig** | Only to change the installer's screens (`installer/src/`) | <https://ziglang.org/learn/> and <https://zig.guide>. Use material for 0.17. |

## The shortest path to useful

- To **change what's installed**, you need 1, 2 and 3.
- To **change system files or the install steps**, add 4 and 6.
- To **change the installer screens**, add 12. Start with
  `installer/src/screens/hostname.zig`, the simplest screen. Read it top to
  bottom, then compare it with a bigger one.

## Rules the code follows (keep them, and the project stays easy)

- Every shell script is plain POSIX `#!/bin/sh`, with no bash-only features
  (`[[ ]]`, arrays, `local`, `source`). `shellcheck -s sh` and `dash -n`
  check this.
- Shell scripts start with `set -eu`, so they stop at the first error.
- The backend erases disks. Only run it on the live USB or in a VM.
- Every file starts with a comment that says what it is for. Read that first.
- Change one thing at a time and run its check before the next change.
