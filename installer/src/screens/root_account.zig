// root_account.zig: the Root account step: its keys and its card.
// The hash check is in ../accounts.zig.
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

pub const icon = "\u{f023}";
pub const hints = common.accountHints;

/// Entering the step.
pub fn load(m: *Model) void {
    const a = &m.accounts;
    if (a.root_mode.len == 0) a.root_mode = accounts.root_locked;
    a.root_stage = 0;
    a.root_password = "";
    a.root_confirm = "";
    a.root_err = "";
}

/// Typing the root password.
pub fn typing(m: *const Model) bool {
    return m.accounts.root_stage > 0;
}

pub fn key(m: *Model, k: []const u8) Cmd {
    rootAccountKey(m, k);
    return .none;
}

fn rootAccountKey(m: *Model, k: []const u8) void {
    const a = &m.accounts;
    if (a.root_stage == 0) {
        if (eql(u8, k, "esc")) {
            m.back();
        } else if (isAny(k, &.{ "left", "right", "up", "down", "h", "j", "k", "l", "tab" })) {
            a.root_mode = if (eql(u8, a.root_mode, accounts.root_locked)) accounts.root_password else accounts.root_locked;
        } else if (eql(u8, k, "1")) {
            a.root_mode = accounts.root_locked;
        } else if (eql(u8, k, "2")) {
            a.root_mode = accounts.root_password;
        } else if (eql(u8, k, "enter")) {
            if (eql(u8, a.root_mode, accounts.root_locked)) {
                a.root_hash = "";
                m.advance();
            } else {
                a.root_stage = 1;
            }
        }
        return;
    }

    if (eql(u8, k, "esc")) {
        a.root_stage = 0;
        a.root_password = "";
        a.root_confirm = "";
        a.root_err = "";
    } else if (eql(u8, k, "enter")) {
        if (a.root_stage == 1) {
            if (a.root_password.len == 0) {
                if (a.root_hash.len > 0) {
                    m.advance();
                    return;
                }
                a.root_err = i18n.t("password cannot be empty");
                return;
            }
            a.root_stage = 2;
            a.root_err = "";
            return;
        }
        if (!eql(u8, a.root_confirm, a.root_password)) {
            a.root_password = "";
            a.root_confirm = "";
            a.root_stage = 1;
            a.root_err = i18n.t("did not match, try again");
            return;
        }
        a.root_hash = accounts.hash(a.root_password, &a.root_err) orelse {
            a.root_password = "";
            a.root_confirm = "";
            a.root_stage = 1;
            return;
        };
        a.root_password = "";
        a.root_confirm = "";
        a.root_err = "";
        a.root_stage = 0;
        m.advance();
    } else {
        a.root_err = "";
        if (a.root_stage == 1) {
            m.editInput(k, &a.root_password);
        } else {
            m.editInput(k, &a.root_confirm);
        }
    }
}

fn rootChoice(m: *const Model, mode: []const u8, title: []const u8, hint: []const u8) []const u8 {
    const on = eql(u8, m.accounts.root_mode, mode);
    const marker = if (on) "▸ " else "  ";
    const styled = if (on) ui.bold(ui.c_brand, title) else ui.fg(ui.c_text, title);
    return ui.cat(&.{ marker, styled, "\n", ui.fg(ui.c_sub, ui.cat(&.{ "    ", hint })) });
}

pub fn body(m: *const Model, _: i64) []const u8 {
    const a = m.accounts;
    if (a.root_stage > 0) {
        var label = i18n.t("Root password");
        var value = a.root_password;
        var placeholder: []const u8 = "";
        if (a.root_hash.len > 0 and value.len == 0) placeholder = i18n.t("leave blank to keep the current password");
        if (a.root_stage == 2) {
            label = i18n.t("Confirm root password");
            value = a.root_confirm;
            placeholder = "";
        }
        var buf: ui.Buf = .{};
        buf.add(&.{common.accountField(label, value, placeholder, true, true)});
        if (a.root_stage == 1 and a.root_password.len > 0) buf.add(&.{ "\n", common.strengthLine(a.root_password) });
        if (a.root_err.len > 0) buf.add(&.{ "\n", common.warning(a.root_err) });
        buf.add(&.{ "\n", ui.fg(ui.c_dim, i18n.t("enter to continue · esc cancel")) });
        return buf.str();
    }
    return ui.joinSep(&.{
        rootChoice(m, accounts.root_locked, i18n.t("Lock root — recommended"), i18n.t("Administrators use sudo for system changes.")),
        "",
        rootChoice(m, accounts.root_password, i18n.t("Set a separate root password"), i18n.t("Use a password different from the administrator's.")),
        "",
        ui.fg(ui.c_dim, i18n.t("↑/↓ or 1/2 chooses · enter continues · esc back")),
    }, "\n");
}
