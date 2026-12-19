# Installer recovery notes

> **History only.** These notes describe how the Void-era installer was
> rebuilt on 2026-12-08. On 2026-12-19 the system was reworked for Alpine:
> the backend hooks were rewritten for apk and OpenRC, and every Void ISO
> file named below (`iso/build-iso.py`, `get-stock-iso.sh`, `guest-build.sh`,
> `postsetup.sh`, `overlay/`, the firmware scripts) was replaced by
> `iso/build-iso.sh` and `iso/alpine/`. See `README.md` for what is there now.

The original `installer/` folder was lost. It was rebuilt on 2026-12-08 from
three sources:

- A. The docs (`docs/`, `.github/workflows/build-iso.yml`), read only.
- B. The flashed USB (live squashfs): backend, hooks, overlay, licenses and
  the shipped `void-installer` binary with its debug info.
- C. Git history of the older image-deploy installer (original TUI source).

What was verified:

- Backend, hooks, overlay and licenses are byte-identical to the USB.
- The rebuilt binary's `snapshot` output equals the USB binary's (40 frames).
- `zig fmt --check`, `zig build test`, `dev/test-backend.sh` (sh and dash,
  47 checks) and `shellcheck -s sh` pass.
- The backend ran end to end in a QEMU VM (TCG): `@@STEP` preflight to
  finish, `@@DONE`, exit 0, with the live Void repo in place of the missing
  offline repo.

Limits:

- Files rebuilt from the docs only (`iso/*`, `dev/*`, `README.md`) were
  checked for consistency with the docs, the workflow and the USB, not
  byte-verified. `data/fonts.tsv` equals git HEAD of the older installer.
- The offline package repo was not on the USB, so it was not recovered.
- A full ISO build needs about 15 GB, the whole cap; see context.md
  "Current state" for whether it ran.


Paths are relative to installer/. USB = /usr/lib/void-installer/ or / in the flashed squashfs.

| file | source | status |
|---|---|---|
| backend/void-install-backend | USB byte copy | cmp identical |
| backend/lib.sh | USB byte copy | cmp identical |
| backend/hooks/10-preflight.sh | USB byte copy | cmp identical |
| backend/hooks/20-partition.sh | USB byte copy | cmp identical |
| backend/hooks/30-filesystems.sh | USB byte copy | cmp identical |
| backend/hooks/40-mount.sh | USB byte copy | cmp identical |
| backend/hooks/50-install-packages.sh | USB byte copy | cmp identical |
| backend/hooks/60-configure.sh | USB byte copy | cmp identical |
| backend/hooks/70-accounts.sh | USB byte copy | cmp identical |
| backend/hooks/80-bootloader.sh | USB byte copy | cmp identical |
| backend/hooks/90-finish.sh | USB byte copy | cmp identical |
| LICENSE | USB byte copy | cmp identical |
| NOTICE | USB byte copy | cmp identical |
| licenses/MIT.txt | USB byte copy | cmp identical |
| iso/overlay/etc/sv/agetty-tty1/conf | USB byte copy | cmp identical |
| iso/overlay/usr/bin/void-live-installer | USB byte copy | cmp identical |
| data/fonts.tsv | original repo (commit Initial); not on USB | identical to git HEAD; docs-named; not byte-verifiable against USB |
| build.zig | original repo (unchanged since git HEAD) | ReleaseSafe static build OK; snapshot identical to USB |
| src/accounts.zig | original repo (unchanged since git HEAD) | USB DWARF match except decl lines from otherPeopleKey (~l.360) on are 1 later than USB: one unknown line; logic and strings match |
| src/accounts_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/app.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/arena_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/backend_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/banner.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/catalog.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/color.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/custom.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/custom_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/disks.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/done_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/flow_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/fonts.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/fonts_test.zig | original repo updated in Stage 3 to shipped behaviour | not in binary; zig build test passes |
| src/fuzzy.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/golden_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/hardware.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/i18n.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/install.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/keyboard_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/keys.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/layout.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/layout_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/lists.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/lists_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/main.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/model.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/multi_test.zig | original repo (unchanged since git HEAD) | not in binary; zig build test passes |
| src/navigation_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/net.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/part_view.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/partition_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/password.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/picker.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screen.zig | original repo, adapted to ISO design | USB binary DWARF match (function names + decl lines) |
| src/snapshot.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/spring.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/stream.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/strings.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/style.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/system_test.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/term.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/testing.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/tests.zig | original repo, adapted to ISO design | not in binary; zig build test passes |
| src/ui.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/update.zig | original repo, adapted to ISO design | USB binary DWARF match (function names + decl lines) |
| src/views.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/width.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/width_table.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/xkb.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/administrator.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/common.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/custom.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/disk.zig | original repo, adapted to ISO design | USB binary DWARF match (function names + decl lines) |
| src/screens/diskpick.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/dotfiles.zig | rebuilt from binary (DWARF + snapshot) on top of docs rewrite | USB binary DWARF match (function names + decl lines) |
| src/screens/encryption.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/fonts.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/hardware.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/hostname.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/keyboard.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/list.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/locale.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/network.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/screens/other_people.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/partitions.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB binary DWARF match (function names + decl lines) |
| src/screens/review.zig | original repo, adapted to ISO design; aligned to USB binary in Stage 3 | USB DWARF match except rows() has 3 fewer lines than USB between l.313 and l.331 (unknown); output identical |
| src/screens/root_account.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/switch_key.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| src/screens/timezone.zig | original repo (unchanged since git HEAD) | USB binary DWARF match (function names + decl lines) |
| README.md | rewritten from docs | rewritten from docs, consistent |
| dev/demo.sh | rewritten from docs | rewritten from docs, consistent |
| dev/test-backend.sh | rewritten from docs | rewritten from docs, consistent |
| dev/fake-backend | rewritten from docs | rewritten from docs, consistent |
| dev/gen-width-table.sh | original repo (unchanged) | shellcheck clean |
| iso/build-iso.py | rewritten from docs; two bugs found by the real build and fixed (pexpect ISO_OK size pattern matched a partial number; final pattern `\r*\n` because the serial console ends lines with `\r\r\n`) | verified by full build |
| iso/get-stock-iso.sh | rewritten from docs | rewritten from docs, consistent |
| iso/guest-build.sh | rewritten from docs | rewritten from docs, consistent |
| iso/postsetup.sh | rewritten from docs | rewritten from docs, consistent |
| iso/live-packages.txt | rewritten from docs | rewritten from docs, consistent |
| testdata/golden/ | regenerated in Stage 3 from the matched snapshot (40 frames) | zig build test passes |
| void-installer (binary, docs name it) | USB binary at usr/lib/void-installer/void-installer; built from src/, not committed | rebuilt binary: snapshot byte-identical; same symbol and DWARF function sets as USB |
| dev/goref/main.go | original repo, not named in docs | not in docs (README.md line 82 mentions it); left for user to decide |

## system/ vs USB copy (/usr/lib/void-installer/backend/setup/)
Only packages.txt differs. The USB's packages.txt contains fish-shell, fzf, ripgrep, tmux, yazi, zoxide; the working-tree /work/Universal-Void/system/packages.txt lacks them (uncommitted deletion). All other system/ files (files/, bin/snap) are identical to the USB. system/ was not edited.
Git HEAD of Universal-Void also has all six, so the working-tree deletion is an unwanted edit relative to both HEAD and the USB.

## Changes after recovery
The installer was changed on purpose after the recovery, so its `snapshot`
output no longer matches the old USB binary.
- The Fonts step, `fonts.tsv` and the font catalog are gone. Every install gets
  `dejavu-fonts-ttf`, `noto-fonts-ttf` and `noto-fonts-emoji`;
  `system/files/etc/fonts/local.conf` prefers Noto. Golden frames were
  regenerated (38 frames).
- `linux-firmware-nvidia` was added to `system/packages.txt`.
  (`linux-firmware-qualcomm` was tried and dropped: it only holds `qcom/` SoC
  blobs no x86 driver loads.)
- The installed system prunes firmware for absent PCI hardware:
  `system/files/usr/bin/firmware-prune` and `usr/lib/void/firmware.sh`, called
  from `hooks/60-configure.sh`. Undeclared firmware is now attributed through
  linux-firmware's `WHENCE` file, so only PCI-only drivers of absent hardware
  are pruned; anything unclear is kept.
- The live USB carries no `linux-firmware*` packages (`mklive -g`).
  `void-live-firmware`, a runit service (enabled in `postsetup.sh`) and a udev
  rule unpack the needed network firmware from the repo at boot, using
  `firmware-manifest.tsv` written by `guest-build.sh`.
- New tests: firmware fixtures in `dev/test-backend.sh`, and
  `dev/test-live-firmware.sh`.
