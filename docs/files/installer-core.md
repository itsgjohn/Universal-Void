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
`install.zig` turns the model into `VOID_…` variables and starts the backend.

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
- **Does:** Turns your answers into the `VOID_…` variables, starts the
  backend, and keeps the list of install stages (`stages`), which must match
  the hook names in `backend/hooks/`.
- **Related:** `stream.zig`, `backend/void-install-backend`.
- **Easy change:** To pass a new answer to the backend, add one
  `put(&env, "VOID_…", …)` line.

### `ui.zig`
- **What:** Zig.
- **Does:** The **product name**, the **colour palette**, the glyphs (symbols
  like ✓ and arrows) and small text helpers.
- **Related:** `banner.zig`, `views.zig`, `style.zig`.
- **Easy change:** `product_name` (line 16); colours (lines 19-28, hex
  codes).

### `banner.zig`
- **What:** Zig.
- **Does:** The big block-letter "Void" logo and its colour gradient on the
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
- **Easy change:** A path in `paths`, if Void moves a file.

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

### Step logic that's too big for `screens/`: `accounts.zig`, `fonts.zig`, `custom.zig`, `layout.zig`, `part_view.zig`, `catalog.zig`, `password.zig`
- **What:** Zig.
- **Does:** `accounts.zig` holds the administrator, root and other-people
  screens. `fonts.zig` is the Fonts step. `catalog.zig` reads
  `data/fonts.tsv`. `custom.zig` is the Custom partition path (runs
  `cfdisk`). `layout.zig` and `part_view.zig` cover the whole-disk layout and
  its bar graph. `password.zig` encrypts passwords (sha512-crypt), so the
  backend never sees them in plain text.
- **Related:** the matching `screens/` files.
- **Easy change:** `accounts.zig:103` and `:498`, the pre-filled username
  `"you"`.
