# The repository's top level

### `README.md`
- **What:** The front page GitHub shows for the repository.
- **Does:** Says in a few lines what the project is and links here.
- **Learn:** Markdown (plain text with `#` headings and `**bold**`).
- **Related:** `docs/README.md`.
- **Easy change:** Anything. It isn't used by any program.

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
  space, install tools, install Zig 0.17.1 (checked by SHA-256), run the
  formatting, installer, backend, snapshot and shell-script checks, get the
  box images (`installer/iso/get-boxes-image.sh`), run
  `installer/iso/build-iso.sh`, and upload the ISO as a download (an
  "artifact"). Then it runs `check-iso.yml` on that ISO.
- **Learn:** GitHub Actions basics. Each `- name:` is one step, and `run:` is
  a shell command.
- **Related:** `installer/iso/build-iso.sh`, `installer/dev/test-backend.sh`,
  `installer/dev/test-snap.sh`, `check-iso.yml`.
- **Easy change:**
  - `retention-days: 30`: how long GitHub keeps each ISO (1 to 90).
  - `branches:`: which branches trigger a build.
  - `paths-ignore:`: changes that don't start a build (now docs and `.md`
    files).
  - `ZIG_VERSION` / `ZIG_SHA256`: only together, and only if the installer
    code has been moved to a newer Zig. Take both from
    <https://ziglang.org/download/>.
  - `@v4` after `actions/checkout` and `actions/upload-artifact`: raise it
    when GitHub warns that it's outdated.

### `.github/workflows/check-iso.yml`
- **What:** A GitHub Actions workflow.
- **Does:** Boots an ISO in QEMU, in two jobs side by side: `smoke`
  (`installer/iso/smoke-iso.py`: what is on the ISO, and the installer's
  screens up to Boxes) and `install` (`installer/iso/e2e-install.py`: a full
  install, then the installed system, a snapshot boot and a rollback). Build
  ISO runs it after every build; a push that changes only the tests runs it
  on the newest ISO. It uploads the VM's console as `console-smoke` and
  `console-install`.
- **Related:** `build-iso.yml`, the two test scripts.
- **Easy change:** `timeout-minutes`.

### `.github/workflows/test-boxes.yml`
- **What:** A GitHub Actions workflow.
- **Does:** When `system/boxes/` changes, runs `installer/dev/test-boxes.sh`:
  makes real boxes from the real images with rootless Podman, on several
  image distributions, and checks what each template gives a box.
- **Related:** `system/boxes/`.
