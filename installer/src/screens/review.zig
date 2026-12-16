// review.zig: the Review step: every choice as a row the cursor can edit, the
// Yes/No buttons that start the install, and the typed "ERASE" gate.
const std = @import("std");
const app = @import("../app.zig");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const views = @import("../views.zig");
const net = @import("../net.zig");
const layout = @import("../layout.zig");
const accounts = @import("../accounts.zig");
const custom = @import("../custom.zig");
const target = @import("../target.zig");
const plan = @import("../plan.zig");
const picker = @import("../picker.zig");
const screen = @import("../screen.zig");
const common = @import("common.zig");
const Model = model.Model;
const StepId = screen.StepId;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const isAny = common.isAny;
const keyHint = views.keyHint;
const def = accounts.def;
const product = ui.product_name;

fn u(n: i64) usize {
    return if (n < 0) 0 else @intCast(n);
}

fn uint(n: i64) u64 {
    return @intCast(@max(n, 0));
}

pub const icon = "\u{f022}";
pub const keep_bottom = true;

pub const State = struct {
    /// The step under the cursor; the first row when null or gone. Kept
    /// across visits, so the cursor returns to the row just edited.
    sel: ?StepId = null,
    yes: bool = false,
    /// The typed-ERASE gate: 0 idle, 1 typing "ERASE", 2 confirmed.
    wipe_stage: u8 = 0,
    erase_input: []const u8 = "",
};

/// Every visit starts on No with the gate closed; the cursor stays. The
/// network row shows whether the dotfiles can be cloned now.
pub fn load(m: *Model) void {
    m.screens.review = .{ .sel = m.screens.review.sel };
    m.net_online = net.netOnline();
}

/// Whether the user typed "ERASE" to start this install.
pub fn eraseTyped(m: *const Model) bool {
    return m.screens.review.wipe_stage == 2;
}

/// Typing "ERASE".
pub fn typing(m: *const Model) bool {
    return m.screens.review.wipe_stage > 0;
}

pub fn key(m: *Model, k: []const u8) Cmd {
    const st = &m.screens.review;
    if (st.wipe_stage == 1) return eraseKey(m, k);
    if (isAny(k, &.{ "up", "k", "down", "j" })) {
        move(m, if (isAny(k, &.{ "up", "k" })) -1 else 1);
    } else if (common.yesNoKey(&st.yes, k)) {
        // moved the buttons
    } else if (eql(u8, k, "enter")) {
        if (!st.yes) {
            // No selected: Enter edits the row under the cursor.
            if (selected(m)) |id| m.jumpTo(id);
            return .none;
        }
        // Never start without a committed strategy (the backend would fail
        // closed on an empty one anyway).
        if (target.strategy(m) == null) return .none;
        // Hard blocks (BIOS boot, invalid custom selection): reviewBody shows
        // the reason.
        if (target.blockReason(m, .install).len > 0) return .none;
        // A destructive step needs the typed "ERASE" first.
        if (plan.wipeOf(m).needsAck()) {
            st.wipe_stage = 1;
            st.erase_input = "";
            return .none;
        }
        return update.beginInstall(m);
    }
    return .none;
}

/// The typed "ERASE" gate: Enter with the word launches the install
/// (the Install plan then authorises the wipe); esc cancels the prompt.
fn eraseKey(m: *Model, k: []const u8) Cmd {
    const st = &m.screens.review;
    if (eql(u8, k, "esc")) {
        st.wipe_stage = 0;
        st.erase_input = "";
    } else if (eql(u8, k, "backspace")) {
        if (st.erase_input.len > 0) st.erase_input = st.erase_input[0 .. st.erase_input.len - 1];
    } else if (eql(u8, k, "enter")) {
        if (std.ascii.eqlIgnoreCase(st.erase_input, "ERASE") and target.blockReason(m, .install).len == 0) {
            st.wipe_stage = 2;
            return update.beginInstall(m);
        }
    } else if (picker.isChar(k)) {
        st.erase_input = app.join(&.{ st.erase_input, k });
    }
    return .none;
}

/// Moves the cursor and returns the buttons to No, so Enter edits the row
/// moved to.
fn move(m: *Model, d: i64) void {
    const ids = targets(m);
    if (ids.len == 0) return;
    const cur = selected(m).?;
    var i: i64 = 0;
    for (ids, 0..) |id, n| if (id == cur) {
        i = @intCast(n);
    };
    m.screens.review.sel = ids[@intCast(ui.clamp(i + d, 0, @as(i64, @intCast(ids.len)) - 1))];
    m.screens.review.yes = false;
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    // A tight grid drops the hint.
    const hint = if (m.fit.tight_card)
        ""
    else
        ui.cat(&.{ "\n", ui.fg(ui.c_dim, i18n.t("↑↓ pick a row · enter edits it while No is selected")) });
    return ui.cat(&.{ rows(m, inner), "\n\n", views.confirmButtons(m, m.screens.review.yes), hint });
}

pub fn hints(m: *const Model) []const []const u8 {
    const back = keyHint("esc", i18n.t("back"));
    const quit = keyHint("q", i18n.t("quit"));
    var parts: ui.Lines = .{};
    const st = m.screens.review;
    if (st.wipe_stage == 0) {
        parts.add(&.{ keyHint("↑↓/jk", i18n.t("move")), keyHint("←/→", i18n.t("choose")), keyHint("enter", if (st.yes) i18n.t("install") else i18n.t("edit")), back, quit });
    } else {
        parts.add(&.{ keyHint("←/→", i18n.t("choose")), keyHint("enter", i18n.t("confirm")), back, quit });
    }
    return parts.items();
}

/// "us + de, fr": the main layout and the extras.
fn keyboardReview(m: *const Model) []const u8 {
    const main = def(m.picks.get(model.pickKey(.keyboard)), model.default_keymap);
    const extras = m.picks.extras(model.pickKey(.keyboard));
    if (extras.len == 0) return main;
    return ui.cat(&.{ main, " + ", ui.joinSep(extras, ", ") });
}

/// The name of the switch-key option opt.
fn switchKeyLabel(opt: []const u8) []const u8 {
    for (model.switchKeys(ui.fa)) |k| if (eql(u8, k.key, opt)) return k.label;
    return opt;
}

/// "de_DE.UTF-8 + en_GB.UTF-8": the main language and the extras.
fn languagesReview(m: *const Model) []const u8 {
    const main = def(m.picks.get(model.pickKey(.locale)), model.default_locale);
    const extras = m.picks.extras(model.pickKey(.locale));
    return if (extras.len == 0) main else ui.cat(&.{ main, " + ", ui.joinSep(extras, ", ") });
}

/// The steps Review's rows edit, in the order the rows are shown: the flow's,
/// except that the disk layout comes last, beside the rest of the disk lines.
pub const review_order = [_]StepId{
    .keyboard,     .switch_key,   .locale,     .timezone,
    .network,      .dotfiles,     .boxes,      .hardware,
    .diskpick,     .disk,         .hostname,   .administrator,
    .root_account, .other_people, .partitions, .custom,
};

/// The rows Review's cursor can reach: those whose step is in the flow and
/// active.
pub fn targets(m: *const Model) []const StepId {
    var out: std.ArrayList(StepId) = .empty;
    for (review_order) |id| {
        const i = model.stepIndex(m.flow, id) orelse continue;
        if (m.stepActive(i)) out.append(ui.fa, id) catch app.oom();
    }
    return out.items;
}

/// The step under Review's cursor: the remembered one, else the first row.
pub fn selected(m: *const Model) ?StepId {
    const ids = targets(m);
    if (m.screens.review.sel) |sel| for (ids) |id| if (id == sel) return id;
    return if (ids.len > 0) ids[0] else null;
}

/// Review's lines, noting where the cursor is and which lines a short grid can
/// do without.
const ReviewLines = struct {
    lines: ui.Lines = .{},
    spare: std.ArrayList(usize) = .empty,
    selected: ?StepId,
    cursor: ?usize = null,

    fn add(r: *ReviewLines, ls: []const []const u8) void {
        r.lines.add(ls);
    }

    /// An indented line that edits no step.
    fn info(r: *ReviewLines, text: []const u8) void {
        r.add(&.{ui.cat(&.{ "  ", text })});
    }

    /// The line that edits step, marked when the cursor is on it. A kept line
    /// stays on every grid.
    fn row(r: *ReviewLines, step: StepId, text: []const u8, keep: bool) void {
        const at_cursor = r.cursor == null and r.selected == step;
        const i = r.lines.items().len;
        if (at_cursor) {
            r.cursor = i;
        } else if (!keep) {
            r.spare.append(ui.fa, i) catch app.oom();
        }
        const mark = if (at_cursor) ui.bold(ui.c_brand, ui.g.prompt) else "  ";
        r.add(&.{ui.cat(&.{ mark, text })});
    }

    /// The lines without the `drop` spare ones farthest from the cursor.
    fn without(r: *ReviewLines, drop: i64) []const []const u8 {
        const all = r.lines.items();
        if (drop <= 0) return all;
        const Far = struct {
            fn first(cur: usize, a: usize, b: usize) bool {
                const da = @max(a, cur) - @min(a, cur);
                const db = @max(b, cur) - @min(b, cur);
                return if (da == db) a < b else da > db;
            }
        };
        std.mem.sort(usize, r.spare.items, r.cursor orelse 0, Far.first);
        const gone = r.spare.items[0..@min(u(drop), r.spare.items.len)];
        var out: ui.Lines = .{};
        for (all, 0..) |l, i| {
            if (std.mem.indexOfScalar(usize, gone, i) == null) out.add(&.{l});
        }
        return out.items();
    }
};

/// Every choice, one row per step, then what the install does to the disk.
pub fn rows(m: *const Model, w: i64) []const u8 {
    const row = struct {
        fn f(k: []const u8, v: []const u8, width: i64) []const u8 {
            return ui.cat(&.{ ui.fg(ui.c_sub, ui.leftAlign(k, 11)), ui.fg(ui.c_text, ui.truncW(v, width - 14)) });
        }
    }.f;
    const field = struct {
        fn f(label: []const u8, value: []const u8) []const u8 {
            return ui.cat(&.{ ui.fg(ui.c_sub, label), value });
        }
    }.f;

    const strat = target.strategy(m);
    const is_custom = strat == .custom;
    const swap = if (m.swap_g == 0) i18n.t("none (zram)") else ui.fmt("{d}G", .{uint(m.swap_g)});
    // The destructive strategies are red and bold so the wipe is undeniable
    // before the user moves to Yes.
    const strat_cell = if (strat == .whole)
        ui.bold(ui.c_red, i18n.t("ERASE whole disk"))
    else if (is_custom)
        ui.bold(ui.c_red, i18n.t("custom partitions (root is erased)"))
    else
        ui.bold(ui.c_red, i18n.t("unset (refused)"));
    const warn_line = if (is_custom)
        i18n.tf("⚠ this writes to partitions on {s}", .{m.disk_dev})
    else
        i18n.tf("⚠ this writes the layout below to {s}", .{m.disk_dev});

    var lines: ReviewLines = .{ .selected = selected(m) };
    lines.spare.append(ui.fa, 0) catch app.oom(); // the heading repeats the title
    lines.add(&.{
        ui.bold(ui.c_brand, i18n.t("Review, then confirm to install")),
        "",
        ui.fg(ui.c_red, warn_line),
        "",
    });
    lines.row(.keyboard, row(i18n.t("keyboard"), keyboardReview(m), w), false);
    const opt = m.xkbOptions();
    if (opt.len > 0) lines.row(.switch_key, row(i18n.t("switch key"), switchKeyLabel(opt), w), false);
    lines.row(.locale, row(i18n.t("languages"), languagesReview(m), w), false);
    lines.row(.timezone, row(i18n.t("time zone"), m.picks.get(model.pickKey(.timezone)), w), false);
    const network = if (m.net_online) i18n.t("connected") else i18n.t("not connected (optional)");
    lines.row(.network, row(i18n.t("network"), network, w), false);
    var repo = @import("dotfiles.zig").url(m);
    const seen = for (m.picks.keys.items) |k| {
        if (eql(u8, k, model.pickKey(.dotfiles))) break true;
    } else false;
    if (!seen) repo = model.default_dotfiles; // what the step offers first
    // Without a network the backend leaves a note instead of cloning.
    const dots = if (repo.len == 0) i18n.t("none") else if (m.net_online) repo else i18n.tf("{s} · later (offline)", .{repo});
    lines.row(.dotfiles, row(i18n.t("dotfiles"), dots, w), false);
    lines.row(.boxes, row(i18n.t("boxes"), @import("boxes.zig").reviewLabel(m), w), false);
    lines.row(.hardware, row(i18n.t("firmware"), "UEFI", w), false);
    // The target and what happens to it stay on every grid.
    lines.row(.diskpick, row(i18n.t("disk"), m.disk_dev, w), true);
    lines.row(.disk, field(ui.leftAlign(i18n.t("strategy"), 11), strat_cell), true);
    lines.row(.hostname, row(i18n.t("hostname"), m.picks.get(model.pickKey(.hostname)), w), false);
    lines.row(.administrator, row(i18n.t("admin"), common.accountReviewName(m.picks.get("username"), m.accounts.admin_full_name), w), false);
    lines.row(.root_account, row(i18n.t("root"), common.rootReviewLabel(m.accounts.root_mode), w), false);
    for (m.accounts.people) |p| {
        const who = ui.cat(&.{ common.accountReviewName(p.name, p.full_name), " · ", common.roleLabel(p.role) });
        lines.row(.other_people, row(i18n.t("person"), who, w), false);
    }
    if (m.accounts.people.len == 0) lines.row(.other_people, row(i18n.t("people"), i18n.t("none"), w), false);
    lines.add(&.{""});
    if (is_custom) {
        for (custom.customReviewLines(m, w - 2)) |l| lines.row(.custom, l, false);
    } else {
        const layout_line = i18n.tf(target.esp_label ++ " · root {d}G · swapfile {s}", .{ layout.availRoot(m) - m.swap_g, swap });
        lines.row(.partitions, field(i18n.t("layout     "), ui.fg(ui.c_text, layout_line)), false);
    }
    lines.spare.append(ui.fa, lines.lines.items().len) catch app.oom();
    lines.info(field(i18n.t("subvols    "), ui.fg(ui.c_text, "@ @home @snapshots @log @cache")));
    // A destructive step blocks the install behind the typed ERASE; the wording
    // says exactly what is destroyed.
    if (strat == .whole and target.diskPopulated(m)) {
        const names = ui.fa.alloc([]const u8, m.existing.len) catch app.oom();
        for (m.existing, names) |p, *name| name.* = p.dev;
        const list = ui.truncW(ui.joinSep(names, ", "), w - 30);
        lines.add(&.{ "", ui.bold(ui.c_red, i18n.tf("⚠ ERASING {d} existing partition(s): {s}", .{ m.existing.len, list })) });
        lines.add(eraseAckLines(m));
    } else if (is_custom and target.blockReason(m, .layout).len == 0) {
        lines.add(&.{ "", ui.bold(ui.c_red, i18n.tf("⚠ ERASING root partition {s}", .{m.custom.root})) });
        if (m.custom.format_efi) {
            lines.add(&.{ui.bold(ui.c_red, i18n.tf("⚠ ERASING EFI partition {s} (other bootloaders on it are lost)", .{m.custom.efi}))});
        }
        lines.add(eraseAckLines(m));
    }
    if (m.hw_secure_boot) {
        lines.add(&.{""});
        lines.add(views.secureBootNote());
    }
    const blocked = target.blockReason(m, .install);
    if (blocked.len > 0) lines.add(&.{ "", ui.bold(ui.c_red, ui.cat(&.{ "⚠ ", blocked })) });
    // On a short grid the spacer rows go first: losing the bottom would cost the
    // confirm buttons. Then go the rows away from the cursor.
    if (m.fit.tight_card) {
        var kept: ui.Lines = .{};
        for (lines.without(m.fit.review_drop)) |l| {
            if (std.mem.trim(u8, l, " \t\r\n").len > 0) kept.add(&.{l});
        }
        return kept.join();
    }
    return ui.joinSep(lines.without(m.fit.review_drop), "\n");
}

/// The typed-ERASE prompt: an input box while typing, otherwise a hint.
fn eraseAckLines(m: *const Model) []const []const u8 {
    const st = m.screens.review;
    var out: ui.Lines = .{};
    if (st.wipe_stage == 1) {
        out.add(&.{
            "",
            ui.fg(ui.c_yell, i18n.t("type ERASE then press enter to confirm  ·  esc cancels")),
            views.inputBox(st.erase_input, "ERASE", false),
        });
    } else {
        out.add(&.{ui.fg(ui.c_dim, i18n.t("switch to Yes and press enter; you will be asked to type ERASE"))});
    }
    return out.items();
}
