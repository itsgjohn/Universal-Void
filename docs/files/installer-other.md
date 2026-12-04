# `installer/`: top-level files, data, tests data, dev tools, licences

### `installer/README.md`
- **What:** Markdown, the installer's technical reference.
- **Does:** Lists every `VOID_…` variable the backend reads, the safety
  rules, how the keyboard and font lists work, and how to add a step.
- **Learn:** Nothing special.
- **Related:** these docs (which are the friendly version).
- **Easy change:** Keep it up to date when you add a variable or a step.

### `installer/build.zig`
- **What:** Zig's build script (like a Makefile).
- **Does:** Says how to compile the installer (`zig build`), how to run it
  (`zig build run`) and the tests (`zig build test`). It also builds the font
  list from `data/fonts.tsv` into the program.
- **Learn:** Zig's build system (only if you need to change it).
- **Related:** `src/main.zig`, `src/tests.zig`.
- **Easy change:** None needed.

### `installer/data/fonts.tsv`
- **What:** A table separated by tabs, with a comment header that explains
  the columns.
- **Does:** The fonts the Fonts screen offers: family name, Void package,
  kind (sans, serif, mono…), which languages pre-select it, and whether it
  starts selected. The ISO build also downloads every package listed here.
- **Learn:** Nothing special. Just keep the tabs.
- **Related:** `src/catalog.zig`, `src/fonts.zig`, `iso/guest-build.sh`.
- **Easy change:** Add a font: copy a line, change it, and keep the tabs.
  The Fonts tests compare against this list, so update the saved screens
  afterwards.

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
- **Does:** 36 checks of the functions in `backend/lib.sh`, plus checks that
  preflight refuses bad input. Uses scratch files only and never touches a
  disk. Run it with `sh` and with `SH=dash`.
- **Learn:** POSIX sh.
- **Related:** `backend/lib.sh`, `backend/hooks/10-preflight.sh`.
- **Easy change:** Add a check when you add a function to `lib.sh`. Copy an
  existing `is …` or `run …` line.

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
- **Related:** `iso/build-iso.py` copies them onto the ISO.
- **Easy change:** Don't remove them. Fill in the missing copyright years in
  `licenses/MIT.txt` before you share the ISO.
