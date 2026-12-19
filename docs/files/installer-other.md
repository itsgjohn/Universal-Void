# `installer/`: top-level files, data, tests data, dev tools, licences

### `installer/README.md`
- **What:** Markdown, the installer's technical reference.
- **Does:** Lists every `VOID_…` variable the backend reads, the safety
  rules, how the keyboard list works, and how to add a step.
- **Learn:** Nothing special.
- **Related:** these docs (which are the friendly version).
- **Easy change:** Keep it up to date when you add a variable or a step.

### `installer/build.zig`
- **What:** Zig's build script (like a Makefile).
- **Does:** Says how to compile the installer (`zig build`), how to run it
  (`zig build run`) and the tests (`zig build test`).
- **Learn:** Zig's build system (only if you need to change it).
- **Related:** `src/main.zig`, `src/tests.zig`.
- **Easy change:** None needed.

### `installer/testdata/golden/`
- **What:** Text files with saved screens (with their colour codes) and
  expected outputs.
- **Does:** The "right answer" the tests compare against.
- **Learn:** Nothing. Don't edit these by hand.
- **Related:** `src/golden_test.zig`.
- **Easy change:** Regenerate with `VOID_UPDATE_GOLDEN=1 zig build test
  --cache-dir /tmp/zig-cache`, then check with `git diff`.

### `installer/dev/test-backend.sh`
- **What:** POSIX shell script.
- **Does:** About 100 checks of the functions in `backend/lib.sh`, plus
  checks that preflight refuses bad input, that `exec_files` lists exactly the
  programs under `system/files/`, and that `dev/fake-backend` matches the
  hooks. Uses scratch files only and never touches a disk. Run it with `sh`
  and with `SH=dash`.
- **Learn:** POSIX sh.
- **Related:** `backend/lib.sh`, `backend/hooks/10-preflight.sh`.
- **Easy change:** Add a check when you add a function to `lib.sh`. Copy an
  existing `is …` or `run …` line.

### `installer/dev/test-snap.sh`
- **What:** POSIX shell script, run as root: `sudo sh dev/test-snap.sh`.
- **Does:** Makes a Btrfs image file with the system's subvolumes and tests
  `snap` on it: taking, keeping and pruning snapshots, the GRUB entries, a
  rollback, and a rollback started from a snapshot boot. Deletes the image
  at the end.
- **Learn:** POSIX sh, Btrfs.
- **Related:** `system/bin/snap`.

### `installer/dev/test-boxes.sh`
- **What:** POSIX shell script.
- **Does:** Tests `boxes` end to end with the real images and rootless
  Podman: each template, shared boxes, the config layers, export, upgrade and
  removal. The Test boxes workflow runs it.
- **Related:** `system/boxes/`.

### `installer/dev/fake-backend`
- **What:** POSIX shell script.
- **Does:** A pretend backend. It prints the same `@@STEP` lines as the real
  one but changes nothing. The Zig tests and the demo use it.
- **Learn:** POSIX sh.
- **Related:** `src/backend_test.zig`, `dev/demo.sh`.
- **Easy change:** None needed.

### `installer/dev/demo.sh`
- **What:** POSIX shell script.
- **Does:** Lets you click through the real installer safely on your own PC.
  It creates a fake 64 GB disk file, makes the installer believe that file is
  the only disk, and uses `fake-backend`. Everything is deleted when you quit
  (`q`).
- **Learn:** POSIX sh.
- **Related:** `fake-backend`.
- **Easy change:** None needed.

### `installer/dev/gen-width-table.sh`
- **What:** POSIX shell script.
- **Does:** Regenerates `src/width_table.zig` (character widths) from
  `testdata/golden/widths.txt`. You will probably never need it.
- **Learn:** POSIX sh.
- **Related:** `src/width.zig`.
- **Easy change:** None.

### `installer/LICENSE`, `installer/NOTICE`, `installer/licenses/`
- **What:** Legal texts.
- **Does:** The installer is a fork of Ryoku's installer, under GPL-3.0.
  `NOTICE` gives the credit, and `licenses/` holds the licences of the code it
  ported.
- **Learn:** Only that the GPL requires you to share the installer's source
  with anyone you give the ISO to. A public GitHub repository does that.
- **Related:** `iso/build-iso.sh` copies them onto the ISO.
- **Easy change:** Don't remove them. Fill in the missing copyright years in
  `licenses/MIT.txt` before you share the ISO.
