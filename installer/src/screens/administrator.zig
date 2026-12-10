// administrator.zig: the Administrator account step: its keys and its card.
// The name and hash checks are in ../accounts.zig.
const std = @import("std");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const accounts = @import("../accounts.zig");
const common = @import("common.zig");
const Model = model.Model;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const isAny = common.isAny;

pub const icon = "\u{f007}";
pub const hints = common.accountHints;

/// Entering the step.
pub fn load(m: *Model) void {
    const a = &m.accounts;
    if (a.admin_name.len == 0) a.admin_name = accounts.def(m.picks.get("username"), "you");
    a.admin_password = "";
    a.admin_confirm = "";
    a.admin_field = 0;
    a.admin_err = "";
}

/// Every key goes into one of the fields.
pub fn typing(_: *const Model) bool {
    return true;
}

pub fn key(m: *Model, k: []const u8) Cmd {
    adminAccountKey(m, k);
    return .none;
}

fn adminAccountKey(m: *Model, k: []const u8) void {
    const a = &m.accounts;
    if (eql(u8, k, "esc")) {
        m.back();
        return;
    }
    if (isAny(k, &.{ "tab", "down" })) {
        a.admin_field = ui.clamp(a.admin_field + 1, 0, 3);
        a.admin_err = "";
        return;
    }
    if (isAny(k, &.{ "shift+tab", "up" })) {
        a.admin_field = ui.clamp(a.admin_field - 1, 0, 3);
        a.admin_err = "";
        return;
    }
    if (eql(u8, k, "enter")) {
        switch (a.admin_field) {
            0 => {
                if (accounts.validateUniqueAccountName(m, a.admin_name, false)) |err| {
                    a.admin_err = err;
                    return;
                }
                a.admin_field = 1;
            },
            1 => {
                a.admin_full_name = accounts.trim(a.admin_full_name);
                if (accounts.validateAccountFullName(a.admin_full_name)) |err| {
                    a.admin_err = err;
                    return;
                }
                a.admin_field = 2;
            },
            2 => {
                if (a.admin_password.len == 0) {
                    if (m.pw_hash.len == 0) {
                        a.admin_err = i18n.t("password cannot be empty");
                        return;
                    }
                    commitAdministrator(m);
                    return;
                }
                a.admin_field = 3;
            },
            else => {
                if (!administratorValid(m)) return;
                if (a.admin_password.len == 0) {
                    a.admin_field = 2;
                    a.admin_err = i18n.t("password cannot be empty");
                    return;
                }
                if (!eql(u8, a.admin_confirm, a.admin_password)) {
                    a.admin_password = "";
                    a.admin_confirm = "";
                    a.admin_field = 2;
                    a.admin_err = i18n.t("did not match, try again");
                    return;
                }
                m.pw_hash = accounts.hash(a.admin_password, &a.admin_err) orelse {
                    a.admin_password = "";
                    a.admin_confirm = "";
                    a.admin_field = 2;
                    return;
                };
                commitAdministrator(m);
            },
        }
        a.admin_err = "";
        return;
    }
    a.admin_err = "";
    switch (a.admin_field) {
        0 => m.editInput(k, &a.admin_name),
        1 => m.editInput(k, &a.admin_full_name),
        2 => m.editInput(k, &a.admin_password),
        else => m.editInput(k, &a.admin_confirm),
    }
}

fn administratorValid(m: *Model) bool {
    const a = &m.accounts;
    a.admin_full_name = accounts.trim(a.admin_full_name);
    if (accounts.validateUniqueAccountName(m, a.admin_name, false)) |err| {
        a.admin_field = 0;
        a.admin_err = err;
        return false;
    }
    if (accounts.validateAccountFullName(a.admin_full_name)) |err| {
        a.admin_field = 1;
        a.admin_err = err;
        return false;
    }
    return true;
}

fn commitAdministrator(m: *Model) void {
    if (!administratorValid(m)) return;
    const a = &m.accounts;
    m.picks.put("username", a.admin_name);
    m.picks.put("password", "set");
    a.admin_password = "";
    a.admin_confirm = "";
    a.admin_err = "";
    m.advance();
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    const a = m.accounts;
    var hint: []const u8 = "";
    if (m.pw_hash.len > 0 and a.admin_password.len == 0) hint = i18n.t("leave blank to keep the current password");
    var lines: ui.Lines = .{};
    lines.add(&.{
        ui.render(ui.sty().foreground(ui.c_sub).width(@intCast(inner)), i18n.t("This person can install apps and manage other accounts, like archinstall's sudo user.")),
        "",
        common.accountField(i18n.t("Username"), a.admin_name, "you", false, a.admin_field == 0),
        common.accountField(i18n.t("Full name (optional)"), a.admin_full_name, i18n.t("Your name"), false, a.admin_field == 1),
        common.accountField(i18n.t("Password"), a.admin_password, hint, true, a.admin_field == 2),
        common.accountField(i18n.t("Confirm password"), a.admin_confirm, "", true, a.admin_field == 3),
    });
    if (a.admin_password.len > 0) lines.add(&.{common.strengthLine(a.admin_password)});
    if (a.admin_err.len > 0) lines.add(&.{common.warning(a.admin_err)});
    lines.add(&.{ui.fg(ui.c_dim, i18n.t("tab or ↑/↓ moves · enter continues · esc back"))});
    return lines.join();
}
