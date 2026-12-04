# `installer/src/screens/`: one file per question screen

Every screen file follows the same pattern, so once you understand one you
can read them all:

- `load`: what happens when you enter the step.
- `key`: what one key press does.
- `body`: what is drawn in the card.
- `hints`: the key hints in the footer.
- `State`: the step's own memory, kept at `m.screens.<name>`.

**Start with `hostname.zig`.** It's the simplest one: one text field.

**Learn:** Zig basics. **Related (all):** `screen.zig` (dispatch),
`model.zig` (the step order in `steps()`), `ui.zig`/`views.zig` (drawing),
`screens/review.zig` (every step has a row there).
**Easy change (all):** The texts. They are wrapped in `i18n.t("…")`: change
the words inside the quotes. Then run the tests and update the saved screens
(`VOID_UPDATE_GOLDEN=1 zig build test --cache-dir /tmp/zig-cache`).

The screens, in the order you see them:

| File | The screen | Notes |
| --- | --- | --- |
| `keyboard.zig` | Keyboard layout: one main layout plus extras (`tab` adds one) | The main one is also the text-screen keymap |
| `switch_key.zig` | Which keys switch between layouts | Only shown with two or more layouts |
| `locale.zig` | System language, plus extra languages to keep | |
| `fonts.zig` | Thin: the real logic is in `src/fonts.zig` | Font list comes from `data/fonts.tsv` |
| `timezone.zig` | Time zone | |
| `network.zig` | Wi-Fi / connection, optional (`s` skips) | The install itself never needs internet |
| `dotfiles.zig` | Git URL of your configs | Default from `model.zig:97` |
| `hardware.zig` | What was detected; refuses BIOS (non-UEFI) machines | |
| `diskpick.zig` | Which disk to install on | The USB stick you booted from is hidden |
| `disk.zig` | "Where to install": whole disk or custom | |
| `partitions.zig` | Whole disk layout: only the swapfile size | Logic in `src/layout.zig`, drawing in `src/part_view.zig` |
| `custom.zig` | Custom: run `cfdisk`, pick the EFI and root partitions | Logic in `src/custom.zig` |
| `hostname.zig` | The computer's name | Simplest screen, start here |
| `administrator.zig` | Your account | Logic in `src/accounts.zig` |
| `root_account.zig` | Lock root, or give it a password | Logic in `src/accounts.zig` |
| `other_people.zig` | More accounts | Logic in `src/accounts.zig` |
| `review.zig` | Every answer as a row; `enter` edits one; Yes installs | A new step needs a row here (`review_order`, `rows`) |
| `encryption.zig` | Disk encryption | **Hidden**: the backend can't encrypt yet |
| `list.zig`, `common.zig` | Not screens: shared helpers for the screens above | |
