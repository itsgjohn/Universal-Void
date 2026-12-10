# `installer/src/`: small libraries and the tests

## Small libraries

You will almost never need to open these. They are mostly ports of Go
libraries the installer used to depend on (the first version was written in
Go). **Learn:** Zig, and terminal basics (escape codes). **Easy change:**
none needed.

| File | Does |
| --- | --- |
| `term.zig` | Puts the terminal into raw mode, writes to it, reads input |
| `keys.zig` | Turns raw keyboard bytes into key names like `enter`, `ctrl+c` |
| `color.zig` | Reduces true colours to what the screen can show (the Linux console has only 16) |
| `style.zig` | Bold, colours, borders and padding for text blocks |
| `width.zig`, `width_table.zig` | How many columns a character takes (`width_table.zig` is generated, so don't edit it) |
| `spring.zig` | Smooth animations |
| `fuzzy.zig` | Fuzzy search in the lists |
| `strings.zig` | Small text helpers |
| `i18n.zig` | English only for now. It marks texts so they could be translated later |
| `snapshot.zig` | The fixed example screens printed by `snapshot` mode and checked by the tests |

## The tests

The tests run **without** a real disk or a real backend. They start the
installer on a fake machine, "press" keys, and compare what's on screen with
what's expected. Run all of them with
`zig build test --cache-dir /tmp/zig-cache` from `installer/`.

**Learn:** Zig's `test` blocks. **Easy change:** when you change a screen on
purpose, update the saved screens with `VOID_UPDATE_GOLDEN=1 zig build test
--cache-dir /tmp/zig-cache` instead of editing tests by hand.

| File | Tests |
| --- | --- |
| `tests.zig` | The list of all test files (the entry point) |
| `testing.zig` | Not tests: the shared setup (`Env.boot` starts a fake machine, `drive` and `typeText` press keys) |
| `flow_test.zig` | Walks the whole wizard from start to finish, like a user |
| `golden_test.zig` | Compares every screen with `testdata/golden/` |
| `navigation_test.zig` | Moving between steps, going back, editing from Review |
| `keyboard_test.zig`, `multi_test.zig` | Layouts, switch key, multi-select lists |
| `lists_test.zig` | Reading keymaps, languages and time zones from files |
| `accounts_test.zig` | Account screens and password checks |
| `partition_test.zig`, `layout_test.zig`, `custom_test.zig` | Disk screens, the layout math, small-screen fitting, the Custom path |
| `backend_test.zig` | Starting the backend (with `dev/fake-backend`), its output, failures; also that `stages` matches `backend/hooks/` |
| `target_test.zig`, `plan_test.zig`, `attempt_test.zig` | Why a disk target is refused, the wipe rule and `VOID_*` variables (every name must be read by the backend), one install attempt |
| `done_test.zig` | The final screen's reboot or power-off choice |
| `system_test.zig` | Time zones, Wi-Fi, disk listing |
| `arena_test.zig` | Redrawing doesn't keep eating memory |
