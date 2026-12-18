# Start here

This folder explains the whole project in plain words. You don't need to read
all of it. Pick the page that answers your question.

## The project in 30 seconds

This project makes **one file**: a live ISO called `void-installer.iso`.

1. You write the ISO to a USB stick.
2. You boot a computer from the stick.
3. The installer starts **by itself**. You don't type anything to launch it.
4. It asks a few questions and installs Void Linux onto the disk. It needs no
   internet, because every package is already on the stick.
5. You reboot and get the Mango desktop with the Noctalia shell. Snapshots
   let you undo a bad update.

GitHub builds a new ISO by itself every time you push a change.

## Which page do I need?

| I want to… | Read |
| --- | --- |
| Understand how the pieces fit together | [01-how-it-fits-together.md](01-how-it-fits-together.md) |
| Change something and get a new ISO | [02-make-a-change-and-build-an-iso.md](02-make-a-change-and-build-an-iso.md) |
| Put this on GitHub and let it build the ISO | [03-github.md](03-github.md) |
| Make a quick change without reading code | [04-easy-changes.md](04-easy-changes.md) |
| Know what one specific file does | [files/](files/README.md) |
| Know what to learn, and in what order | [05-what-to-learn.md](05-what-to-learn.md) |
| See what is unfinished or untested | [06-known-issues.md](06-known-issues.md) |
| Look up a word (runit, subvolume, TUI…) | [07-words.md](07-words.md) |
| Use the installed system (snapshots, updates) | [08-using-the-system.md](08-using-the-system.md) |
| Bring a Void system I already have up to date, without reinstalling | [09-update-an-existing-void.md](09-update-an-existing-void.md) |

## Suggested reading order, first time

1. This page.
2. `01-how-it-fits-together.md`, about 10 minutes.
3. `03-github.md`, to get your first automatic build going.
4. `04-easy-changes.md`, to make your first real change.
5. Look up single files in `files/` whenever you open one.

## The folders at a glance

```
README.md            the front page of the repository
.github/workflows/   the recipe GitHub follows to build the ISO
docs/                this guide
installer/           the installer program, the install scripts, the ISO build
system/              what the installed system is made of
build/               created when you build at home; never pushed to git
```
