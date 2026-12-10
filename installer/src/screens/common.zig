// common.zig: small pieces several screens share: description lines and the
// Yes/No buttons' keys.
const std = @import("std");
const app = @import("../app.zig");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const views = @import("../views.zig");
const model = @import("../model.zig");
const accounts = @import("../accounts.zig");
const Model = model.Model;

const eql = std.mem.eql;

pub fn isAny(k: []const u8, names: []const []const u8) bool {
    for (names) |n| if (eql(u8, k, n)) return true;
    return false;
}

/// Each line dimmed and cut to inner, one per row.
pub fn descLines(lines: []const []const u8, inner: i64) []const u8 {
    var c: ui.Buf = .{};
    for (lines) |d| c.add(&.{ ui.fg(ui.c_sub, ui.truncW(d, inner)), "\n" });
    return c.str();
}

/// Moves the Yes/No buttons, whose choice is yes; false when k is not one of
/// their keys.
pub fn yesNoKey(yes: *bool, k: []const u8) bool {
    if (isAny(k, &.{ "left", "right", "h", "l", "tab" })) {
        yes.* = !yes.*;
    } else if (eql(u8, k, "y")) {
        yes.* = true;
    } else if (eql(u8, k, "n")) {
        yes.* = false;
    } else return false;
    return true;
}

/// The footer of the three account steps.
pub fn accountHints(_: *const Model) []const []const u8 {
    return ui.fa.dupe([]const u8, &.{
        views.keyHint("↑↓/tab", i18n.t("move")),
        views.keyHint("enter", i18n.t("continue")),
        views.keyHint("esc", i18n.t("back")),
    }) catch app.oom();
}

// ───────────────────────── account steps ─────────────────────────

pub fn roleLabel(role: []const u8) []const u8 {
    if (eql(u8, role, accounts.role_admin)) return i18n.t("Administrator");
    return i18n.t("Standard");
}

pub fn accountReviewName(username: []const u8, full_name: []const u8) []const u8 {
    if (accounts.trim(full_name).len == 0) return username;
    return ui.fmt("{s} ({s})", .{ username, full_name });
}

pub fn rootReviewLabel(mode: []const u8) []const u8 {
    if (eql(u8, mode, accounts.root_password)) return i18n.t("separate password");
    return i18n.t("locked (recommended)");
}

/// One labelled input row of an account form.
pub fn accountField(label: []const u8, value: []const u8, placeholder: []const u8, secret: bool, selected: bool) []const u8 {
    const marker = if (selected) "▸ " else "  ";
    const entry = if (selected)
        views.inputBox(value, placeholder, secret)
    else if (value.len == 0 and placeholder.len > 0)
        ui.fg(ui.c_dim, placeholder)
    else
        ui.fg(ui.c_text, if (secret) ui.rep("•", @intCast(value.len)) else value);
    return ui.cat(&.{ ui.fg(ui.c_sub, ui.cat(&.{ marker, label, "  " })), entry });
}

pub fn strengthLine(pw: []const u8) []const u8 {
    return ui.cat(&.{ ui.fg(ui.c_sub, i18n.t("strength: ")), views.strength(pw) });
}

pub fn warning(msg: []const u8) []const u8 {
    return ui.fg(ui.c_red, ui.cat(&.{ "⚠ ", msg }));
}
