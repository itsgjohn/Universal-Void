# The repository's top level

### `README.md`
- **What:** The front page GitHub shows for the repository.
- **Does:** Says in a few lines what the project is and links here.
- **Learn:** Markdown (plain text with `#` headings and `**bold**`).
- **Related:** `docs/README.md`.
- **Easy change:** Anything. It isn't used by any program.

### `void-sync`
- **What:** POSIX shell script, run as `sudo sh void-sync` from a checkout.
- **Does:** Brings an existing Void system up to what the installer sets up,
  part by part, asking first: packages, the system files, services, zram,
  the sudo rule, boxes, Mango's config and each account's groups, login
  shell and dotfiles. Never touches disks, Btrfs or the bootloader. Keeps
  every file it replaces as `NAME.bak`. Explained in
  `docs/09-update-an-existing-void.md`.
- **Learn:** POSIX sh.
- **Related:** `installer/backend/lib.sh` (shared code), `system/sync.list`,
  `installer/dev/test-sync.sh`.
- **Easy change:** The questions' default answers (the `y` or `n` after each
  `ask` and `commit`).

### `.gitignore`
- **What:** A list of file patterns, one per line.
- **Does:** Tells git which files never to save or push: build output
  (`build/`), Zig's caches, ISO and disk image files.
- **Learn:** Nothing special. Each line is a name or a pattern with `*`.
- **Related:** `git status` (ignored files don't show up there).
- **Easy change:** Add a line for any file you never want in git.

### `.github/workflows/build-iso.yml`
- **What:** A GitHub Actions workflow, written in YAML. Indentation matters,
  so use spaces, not tabs.
- **Does:** On every push to `main` (and when you press "Run workflow"), it
  rents a Linux machine from GitHub and runs these steps in order: free disk
  space, enable KVM, install tools, install Zig 0.17.1 (checked by SHA-256),
  run the formatting, installer, backend and shell-script checks, download
  Void's stock ISO, run `installer/iso/build-iso.py`, and upload the ISO as a
  download (an "artifact"). If the build fails, it uploads the build log
  instead.
- **Learn:** GitHub Actions basics (item 8 in the learning list). Each
  `- name:` is one step, and `run:` is a shell command.
- **Related:** `installer/iso/build-iso.py`, `installer/iso/get-stock-iso.sh`,
  `installer/dev/test-backend.sh`, `installer/dev/test-sync.sh`.
- **Easy change:**
  - `retention-days: 30`: how long GitHub keeps each ISO (1 to 90).
  - `branches: [main]`: which branch triggers a build.
  - `paths-ignore:`: changes that don't start a build (now docs and `.md`
    files).
  - `ZIG_VERSION` / `ZIG_SHA256`: only together, and only if the installer
    code has been moved to a newer Zig. Take both from
    <https://ziglang.org/download/>.
  - `@v4` after `actions/checkout` and `actions/upload-artifact`: raise it
    when GitHub warns that it's outdated.
