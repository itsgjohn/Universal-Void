// custom.zig: the Custom partition step: cfdisk plus the EFI and root
// partition pickers. The choices, the scan and the rules are in ../custom.zig
// and ../target.zig.
const std = @import("std");
const app = @import("../app.zig");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const banner = @import("../banner.zig");
const views = @import("../views.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const custom = @import("../custom.zig");
const target = @import("../target.zig");
const list = @import("list.zig");
const Model = model.Model;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const findPart = target.findPart;
const Stage = custom.Stage;
const row_cfdisk = custom.row_cfdisk;
const row_efi = custom.row_efi;
const row_format = custom.row_format;
const row_root = custom.row_root;
const row_count = custom.row_count;
const partDescription = custom.partDescription;

pub const icon = "\u{f1c0}";
/// The partition picker; the choices are in m.custom.
pub const State = list.State;
pub const hints = customHints;

/// Entering the step: selections survive a revisit but not a change of target
/// disk.
pub fn load(m: *Model) void {
    if (!eql(u8, m.custom.disk, m.disk_dev)) m.custom = .{ .disk = m.disk_dev };
    m.custom.stage = .menu;
    m.custom.err = "";
    custom.rescanCustom(m);
}

/// Only on a custom install, instead of the guided layout.
pub fn active(m: *const Model) bool {
    return target.strategy(m) == .custom;
}

/// A partition picker is open.
pub fn typing(m: *const Model) bool {
    return m.custom.stage != .menu;
}

pub fn key(m: *Model, k: []const u8) Cmd {
    return customKey(m, k);
}

pub fn openCustomPicker(m: *Model, stage: Stage) void {
    if (m.custom.parts.len == 0) return;
    const chosen = if (stage == .pick_root) m.custom.root else m.custom.efi;
    const items = app.arena.alloc(model.Item, m.custom.parts.len) catch app.oom();
    var cursor: i64 = 0;
    for (m.custom.parts, items, 0..) |p, *item, i| {
        item.* = .{ .key = p.path, .label = p.path, .hint = app.keep(partDescription(p)) };
        if (eql(u8, p.path, chosen)) cursor = @intCast(i);
    }
    m.screens.custom.pick = model.Picker.init(items, true);
    m.screens.custom.pick.height = ui.clamp(@intCast(items.len), 3, views.listRows(m));
    m.screens.custom.pick.cursor = cursor;
    m.screens.custom.pick.fixScroll();
    m.custom.stage = stage;
}

fn customKey(m: *Model, k: []const u8) Cmd {
    const c = &m.custom;
    if (c.stage != .menu) {
        if (eql(u8, k, "esc") and !m.screens.custom.pick.searching) {
            c.stage = .menu;
            return .none;
        }
        if (m.screens.custom.pick.update(k)) |sel| {
            const path = m.screens.custom.pick.items[sel].key;
            if (c.stage == .pick_efi) {
                if (!eql(u8, path, c.efi)) c.format_efi = false;
                c.efi = path;
                c.cursor = row_format;
            } else {
                c.root = path;
            }
            c.stage = .menu;
        }
        return .none;
    }
    if (eql(u8, k, "up") or eql(u8, k, "k")) {
        c.cursor = ui.clamp(c.cursor - 1, 0, row_count - 1);
    } else if (eql(u8, k, "down") or eql(u8, k, "j")) {
        c.cursor = ui.clamp(c.cursor + 1, 0, row_count - 1);
    } else if (eql(u8, k, "enter") or eql(u8, k, "space")) {
        switch (c.cursor) {
            row_cfdisk => {
                c.err = "";
                return .{ .cfdisk = m.disk_dev };
            },
            row_efi => openCustomPicker(m, .pick_efi),
            row_format => c.format_efi = !c.format_efi,
            row_root => openCustomPicker(m, .pick_root),
            else => {},
        }
    } else if (eql(u8, k, "tab")) {
        if (target.blockReason(m, .layout).len > 0) return .none;
        const short = if (std.mem.startsWith(u8, c.root, "/dev/")) c.root["/dev/".len..] else c.root;
        m.picks.put(model.pickKey(.custom), short);
        m.advance();
    }
    return .none;
}

fn wrapped(color: ui.Rgb, inner: i64, s: []const u8) []const u8 {
    return ui.render(ui.sty().foreground(color).width(@intCast(inner)), s);
}

fn chosenCell(c: custom.State, path: []const u8) []const u8 {
    const p = findPart(c.parts, path) orelse return ui.fg(ui.c_dim, i18n.t("not chosen"));
    return ui.cat(&.{ ui.bold(ui.c_text, p.path), "  ", ui.fg(ui.c_dim, partDescription(p)) });
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    var b: ui.Buf = .{};
    const c = m.custom;
    const head = ui.cat(&.{ m.disk_dev, " · ", ui.humanSize(m.disk_bytes) });
    b.add(&.{ ui.fg(ui.c_sub, ui.truncW(head, inner)), "\n\n" });

    if (c.stage != .menu) {
        const title = if (c.stage == .pick_root)
            i18n.t("Root partition (will be erased, Btrfs):")
        else
            i18n.t("EFI partition (mounted at /boot/efi):");
        b.add(&.{ ui.fg(ui.c_text, ui.truncW(title, inner)), "\n", m.screens.custom.pick.view(inner, m.phase) });
        return b.str();
    }

    var format = ui.cat(&.{ ui.fg(ui.c_dim, ui.g.off), "  ", ui.fg(ui.c_dim, i18n.t("keep what is on it")) });
    if (c.format_efi) {
        format = ui.cat(&.{ ui.fg(ui.c_red, ui.g.on), "  ", ui.fg(ui.c_red, i18n.t("erases every bootloader on it")) });
    }
    const rows = [row_count][2][]const u8{
        .{ i18n.t("Partition with cfdisk"), ui.fg(ui.c_dim, i18n.t("its Write saves immediately")) },
        .{ i18n.t("EFI partition"), chosenCell(c, c.efi) },
        .{ i18n.t("Format EFI"), format },
        .{ i18n.t("Root partition"), chosenCell(c, c.root) },
    };
    var label_w: i64 = 0;
    for (rows) |r| label_w = @max(label_w, ui.dw(r[0]));
    for (rows, 0..) |r, i| {
        const on = @as(i64, @intCast(i)) == c.cursor;
        const prefix = if (on) ui.bold(banner.gradStep(m.phase, banner.small_w), ui.g.sel_cur) else "  ";
        const line = ui.cat(&.{ prefix, views.labelStyled(on, r[0], label_w), "  ", r[1] });
        b.add(&.{ ui.truncate(line, inner, "…"), "\n" });
    }
    b.add(&.{"\n"});
    if (c.err.len > 0) b.add(&.{ wrapped(ui.c_red, inner, ui.cat(&.{ "⚠ ", c.err })), "\n" });
    const reason = target.blockReason(m, .layout);
    if (reason.len > 0) {
        b.add(&.{wrapped(ui.c_yell, inner, ui.cat(&.{ "⚠ ", reason }))});
    } else {
        b.add(&.{ui.fg(ui.c_green, ui.cat(&.{ ui.g.ok_text, " ", i18n.t("ready, press tab to continue") }))});
    }
    return ui.trimRightNewlines(b.str());
}

fn customHints(m: *const Model) []const []const u8 {
    var out: ui.Lines = .{};
    if (m.custom.stage != .menu) {
        out.add(&.{
            views.keyHint("↑↓", i18n.t("move")),
            views.keyHint("enter", i18n.t("select")),
            views.keyHint("esc", i18n.t("cancel")),
        });
        return out.items();
    }
    const action = switch (m.custom.cursor) {
        row_cfdisk => i18n.t("run"),
        row_format => i18n.t("toggle"),
        else => i18n.t("choose"),
    };
    out.add(&.{
        views.keyHint("enter", action),
        views.keyHint("↑↓", i18n.t("move")),
        views.keyHint("tab", i18n.t("done")),
        views.keyHint("esc", i18n.t("back")),
        views.keyHint("q", i18n.t("quit")),
    });
    return out.items();
}
