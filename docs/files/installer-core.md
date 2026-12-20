# `installer/src/`: the main files of the installer program

The installer (the "TUI") is written in **Zig 0.17.1** and uses no outside
libraries. It only **asks questions**. It never writes to a disk, except that
the Custom path opens `cfdisk` for you. When you confirm, it hands everything
to the backend.

**How it works in one paragraph:** `main.zig` waits for a key press. It hands
the key to `update.zig`, which changes the **model** (`model.zig`: all your
answers so far, kept in `m.picks`). Then the screen is redrawn from the
model: `screen.zig` picks the current step's file in `screens/`, and that
file draws itself using the widgets in `ui.zig` and `views.zig`. On Review,
`plan.zig` turns the model into `VOID_…` variables and `stream.zig` starts the backend.

**Learn (for every file here):** Zig basics. Each file starts with a comment
saying what it does: read that first.

### `main.zig`
- **What:** Zig, the program's start.
- **Does:** Sets up the terminal, then loops: wait for a key, a timer or
  backend output → update → redraw. Also handles `snapshot` mode (prints
  every screen as text).
- **Related:** `update.zig`, `term.zig`, `snapshot.zig`.
- **Easy change:** None needed.

### `update.zig`
- **What:** Zig.
- **Does:** Decides what each event does: which key moves forward or back,
  opens a step, starts the install, and so on.
- **Related:** `model.zig`, every file in `screens/`.
- **Easy change:** Global keys, if you know which one you want.

### `model.zig`
- **What:** Zig.
- **Does:** Holds the wizard's state: the **list of steps in order**
  (`steps()`), the answers, and moving between steps. Also the size limits
  and the default dotfiles URL.
- **Related:** `screen.zig`, `screens/*`, `install.zig`.
- **Easy change:** `min_disk_gib` and `min_root_gib` (lines 33-34),
  `default_dotfiles` (line 97). In `steps()`, a step can be hidden by
  commenting out its line, the way Encryption is hidden now.

### `screen.zig`
- **What:** Zig.
- **Does:** The list of step names (`StepId`), and which file in `screens/`
  handles each one.
- **Related:** `screens/*`, `model.zig`.
- **Easy change:** Only when you add a step. `installer/README.md`, section
  "Wizard steps", lists the five places to touch.

### `install.zig`
- **What:** Zig.
- **Does:** Keeps the list of install stages (`stages`), which must match
  the hook names in `backend/hooks/`.
- **Related:** `plan.zig`, `attempt.zig`, `stream.zig`, `backend/void-install-backend`.
- **Easy change:** None.

### `plan.zig`, `target.zig`, `attempt.zig`
- **What:** Zig.
- **Does:** `plan.zig` is the **install plan**: `fromModel(m)` gathers your
  answers, `wipeOf(m)` says whether wiping the disk is authorised, and
  `Plan.env()` builds every `VOID_…` variable (all names live here).
  `target.zig` is the **disk target**: whole or custom, the ESP and size
  constants, and `blockReason`, which says why a target is refused.
  `attempt.zig` is one **install attempt**: step progress, log, failure,
  retry and the double ctrl+c abort window.
- **Related:** `install.zig`, `stream.zig`, `backend/hooks/`.
- **Easy change:** To pass a new answer to the backend, add one variable in
  `Plan.env()`; a test checks the backend reads it.

### `ui.zig`
- **What:** Zig.
- **Does:** The **product name**, the **colour palette**, the glyphs (symbols
  like ✓ and arrows) and small text helpers.
- **Related:** `banner.zig`, `views.zig`, `style.zig`.
- **Easy change:** `product_name` (line 16); colours (lines 19-28, hex
  codes).

### `banner.zig`
- **What:** Zig.
- **Does:** The block-letter "Alpine" logos (big and small) and its colour gradient on the
  welcome screen.
- **Related:** `ui.zig`.
- **Easy change:** The letters are drawn by hand as text. Redraw them if you
  rename the product.

### `views.zig`
- **What:** Zig.
- **Does:** Draws the frame every screen sits in: the step rail on the left,
  the card, the footer with key hints, the install progress screen. Also fits
  everything into small screens.
- **Related:** `ui.zig`, `layout.zig`, `screens/*`.
- **Easy change:** Wording of shared texts.

### `picker.zig`
- **What:** Zig.
- **Does:** The searchable list used by every "pick one from a list" step
  (keyboard, language, time zone, disk…).
- **Related:** `fuzzy.zig` (the search), `screens/list.zig`.
- **Easy change:** None needed.

### `app.zig`
- **What:** Zig.
- **Does:** Everything that touches the outside world: running commands,
  reading files, environment variables, and the **paths** the installer reads
  (keymaps, time zones, the ISO's package repository). The tests swap this
  file's parts for fakes.
- **Related:** `testing.zig`.
- **Easy change:** A path in `paths`, if Alpine moves a file.

### `stream.zig`
- **What:** Zig.
- **Does:** Runs the backend and reads its output line by line. `@@STEP`
  lines move the progress bar, `@@DONE` ends it. Saves the log to
  `/var/log/void-install.log` if the install fails.
- **Related:** `install.zig`, `backend/void-install-backend`.
- **Easy change:** None needed.

### Probing the machine: `disks.zig`, `net.zig`, `hardware.zig`, `lists.zig`, `xkb.zig`
- **What:** Zig.
- **Does:** Find out about the computer. `disks.zig` lists the disks
  (`lsblk`, `blkid`). `net.zig` handles Wi-Fi and the online check (via
  `nmcli`, `curl`). `hardware.zig` covers CPU, graphics, UEFI and Secure
  Boot, plus reboot and power-off at the end. `lists.zig` reads the
  keyboard, language and time zone lists from the live system.
  `xkb.zig` handles keyboard layouts for the graphical side.
- **Related:** the matching `screens/` files.
- **Easy change:** None needed.

### Step logic that's too big for `screens/`: `accounts.zig`, `custom.zig`, `layout.zig`, `part_view.zig`, `password.zig`
- **What:** Zig.
- **Does:** `accounts.zig` holds the account rules (names, hash checks, the
  other-accounts file); the screens are in `screens/`. `custom.zig` is the
  Custom partition domain (scan; runs `cfdisk` from its screen). `layout.zig` and `part_view.zig` cover the whole-disk layout and
  its bar graph. `password.zig` encrypts passwords (sha512-crypt), so the
  backend never sees them in plain text.
- **Related:** the matching `screens/` files.
- **Easy change:** `screens/administrator.zig:22` and `:153`, the pre-filled username
  `"you"`.
