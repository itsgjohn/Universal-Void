# Every file, explained

Each file gets a short card with the same five lines:

- **What:** what kind of file it is.
- **Does:** its job.
- **Learn:** what you need to know to read it (see [../05-what-to-learn.md](../05-what-to-learn.md)).
- **Related:** the files it works with.
- **Easy change:** what you can safely change without understanding all of it.

| Page | Covers |
| --- | --- |
| [repo-root.md](repo-root.md) | `README.md`, `.gitignore`, `.github/workflows/build-iso.yml` |
| [system.md](system.md) | `system/`: packages, `snap`, the files copied onto the new system |
| [iso.md](iso.md) | `installer/iso/`: how the live ISO is built, and what's on it |
| [backend.md](backend.md) | `installer/backend/`: the scripts that really install |
| [installer-core.md](installer-core.md) | `installer/src/`: the main files of the installer program |
| [installer-screens.md](installer-screens.md) | `installer/src/screens/`: one file per question screen |
| [installer-helpers-and-tests.md](installer-helpers-and-tests.md) | `installer/src/`: small libraries and the tests |
| [installer-other.md](installer-other.md) | `installer/` top level, `data/`, `testdata/`, `dev/`, licences |

**Where to look first:** if you have one hour, read `system.md` and
`backend.md`. Those are the parts you will change most, and they are plain
shell and text files.
