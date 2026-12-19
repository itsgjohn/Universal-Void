# What to learn, and in what order

You don't need all of this at once. Learn each topic when a change needs it.
The list goes from "needed for almost everything" to "only for deep changes".

| # | Topic | What you need it for in this project | Where to learn |
| --- | --- | --- | --- |
| 1 | **git basics** (`add`, `commit`, `push`, `log`, `diff`, `restore`) | Saving changes and sending them to GitHub, which builds the ISO | <https://git-scm.com/book/en/v2> chapters 1-2 |
| 2 | **The Linux shell** (moving around, editing files, `doas`) | Everything | <https://linuxcommand.org/lc3_learning_the_shell.php> |
| 3 | **apk**, Alpine's package manager | `system/packages.txt`, updating the installed system | <https://wiki.alpinelinux.org/wiki/Alpine_Package_Keeper> |
| 4 | **OpenRC**, Alpine's service manager | Which programs start at boot (`/etc/init.d`, `rc-update`, `rc-service`) | <https://wiki.alpinelinux.org/wiki/OpenRC> |
| 5 | **Podman** | How boxes work (`boxes` is a small wrapper around it) | <https://docs.podman.io/en/latest/Introduction.html>, then `system/boxes/README.md` |
| 6 | **Btrfs and subvolumes** | How snapshots and `snap rollback` work | <https://btrfs.readthedocs.io/en/latest/Subvolumes.html> |
| 7 | **POSIX shell scripting** (`sh`, not bash) | Everything in `installer/backend/`, `system/bin/snap`, `system/boxes/`, `system/files/` | <https://www.grymoire.com/Unix/Sh.html>, and run `shellcheck` on what you write |
| 8 | **Containerfiles** | Changing the box images (the Podman-Image repository) | <https://docs.podman.io/en/latest/markdown/podman-build.1.html> |
| 9 | **GitHub Actions** | `.github/workflows/` | <https://docs.github.com/en/actions/writing-workflows/quickstart> |
| 10 | **GRUB and UEFI boot** | Only if booting breaks (`backend/hooks/80-bootloader.sh`, `system/files/etc/grub.d/41_snapshots`) | The Alpine wiki's "Bootloaders" page, the Arch wiki's "GRUB" page |
| 11 | **Alpine's mkimage** | Only to change how the live ISO is made (`installer/iso/alpine/`) | <https://wiki.alpinelinux.org/wiki/How_to_make_a_custom_ISO_image_with_mkimage> |
| 12 | **Python basics** | Only to change the VM tests (`installer/iso/smoke-iso.py`, `e2e-install.py`) | <https://docs.python.org/3/tutorial/> |
| 13 | **Zig** | Only to change the installer's screens (`installer/src/`) | <https://ziglang.org/learn/> and <https://zig.guide>. Use material for 0.17. |

## The shortest path to useful

- To **change what's on the host**, you need 1, 2 and 3.
- To **change boxes or your apps**, add 5 and 8.
- To **change system files or the install steps**, add 4 and 7.
- To **change the installer screens**, add 13. Start with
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
