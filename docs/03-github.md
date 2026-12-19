# GitHub: store the project and let it build the ISO

Once the project is on GitHub, every `git push` to the `main` branch makes
GitHub build a fresh ISO for you. You don't need a powerful PC, Zig or QEMU.
`git` is enough.

The recipe GitHub follows is `.github/workflows/build-iso.yml`. Comments in it
explain each step. After the build it runs `.github/workflows/check-iso.yml`,
which installs the new ISO in a virtual machine and checks the result.
`test-boxes.yml` tests `boxes` with the real images whenever `boxes` changes.

---

## One-time setup

### 1. Install git and the GitHub tool

```sh
sudo dnf install git gh
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
gh auth login          # choose GitHub.com, HTTPS, log in with the browser
```

`gh auth login` saves your login, so `git push` works without typing a
password.

### 2. Create an empty repository on GitHub

On github.com, click **New repository**:

- Name: anything you like, for example `universal-installer`.
- **Public** (recommended). Public repositories get free, unlimited build
  minutes and free storage for the ISO. A private repository on the free plan
  has only 500 MB of storage for build results, which is too small for a
  multi-gigabyte ISO. Public also meets the GPL licence's rule that the installer's
  source must be available to anyone you give the ISO to.
- **Don't** tick "Add a README", ".gitignore" or "license". The repository
  must start empty.

Or do the same from the terminal, inside the project folder:
`gh repo create universal-installer --public --source . --remote origin`.

### 3. Put the project into git and push it

In the project folder (the one with `README.md`, `installer/`, `system/`):

```sh
git init -b main                 # start version history, branch named main
git add -A                       # select every file (.gitignore skips build/)
git status                       # look: no build/, no .iso, no secrets
git commit -m "First version"
git remote add origin https://github.com/<you>/universal-installer.git
git push -u origin main
```

(Skip the `git remote add` line if you used `gh repo create … --source .`.)

That push starts the first build.

---

## Watching a build

1. Open your repository on github.com and click the **Actions** tab.
2. Click the newest run, named after your commit message.
3. A yellow dot means it's running, a green tick means it passed, a red cross
   means it failed. Click the job to see each step and its output.

A build takes roughly 20 to 30 minutes, and the VM checks after it up to an
hour more. The quick checks run first. If one of them fails, the run stops
within a few minutes and no time is spent on the ISO.

## Downloading the ISO

On the finished (green) run's page, scroll down to **Artifacts** and click
**universal-installer-iso**. You get a zip file with the ISO inside:

```sh
unzip universal-installer-iso.zip      # gives universal-installer.iso
```

Or from the terminal: `gh run download --name universal-installer-iso`.

The run also has **console-smoke** and **console-install**: the VM's screen
output from the two checks, useful when one of them fails.

GitHub keeps each ISO for **30 days**. To keep one longer, save it yourself.
You can change the number at `retention-days:` in the workflow (90 at most).

Then flash it: see "Step 5" in
[02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md).

## Building again without changing anything

Alpine's packages get updates all the time, so a rebuild gives you a newer system. On
the Actions tab, click **Build ISO** on the left, then **Run workflow**.

## Your everyday routine

```sh
# edit files…
cd installer && zig build test --cache-dir /tmp/zig-cache && cd ..   # optional, quick check
git add -A
git commit -m "Say what you changed"
git push
```

`git status` shows what you changed, `git diff` shows exactly how, and
`git log` lists your past commits. If you only change files in `docs/` or
`.md` files, no build starts (the `paths-ignore` lines in the workflow).

## When a build fails

1. Click the red run, then the red step. The error is usually in the last
   lines.
2. If the **Build the ISO** step failed, read the end of its output (lines
   start with `alpine-build:` or `>>> mkimage`). The usual causes:
   - a package in `system/packages.txt` or `installer/iso/live-packages.txt`
     no longer exists in Alpine;
   - Alpine's mirror or GitHub was slow or down: press **Re-run jobs**;
   - Alpine's ISO tool (`mkimage.sh` in aports) changed something.
3. If **smoke** or **install** failed, download its console artifact and read
   the end: it shows what the VM printed last.
4. If a **test** step failed, run the same command on your PC
   (see [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md)).
5. If GitHub warns that `actions/checkout@v4` or `actions/upload-artifact@v4`
   is old, raise the number in the workflow file (for example to `@v5`).

## Undoing a change

- Undo edits you haven't committed: `git restore <file>`.
- Undo a commit that is already pushed: `git revert <commit-id>` (find the id
  with `git log --oneline`), then `git push`. This adds a new commit that
  reverses the old one, so history stays intact.

## Things never to commit

Passwords, tokens or private keys. `git status` before every commit shows
exactly what goes in.
