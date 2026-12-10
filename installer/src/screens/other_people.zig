// other_people.zig: the Other people step: its keys, the list and the form.
// The name and hash checks are in ../accounts.zig.
const std = @import("std");
const app = @import("../app.zig");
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

pub const icon = "\u{f0c0}";
pub const hints = common.accountHints;

fn len(people: []const accounts.Account) i64 {
    return @intCast(people.len);
}

/// Entering the step.
pub fn load(m: *Model) void {
    const a = &m.accounts;
    a.people_adding = false;
    if (a.people.len == 0) {
        a.people_cursor = 1;
    } else {
        a.people_cursor = ui.clamp(a.people_cursor, 0, len(a.people) + 1);
    }
    resetPersonForm(m);
}

fn resetPersonForm(m: *Model) void {
    const a = &m.accounts;
    a.person_field = 0;
    a.person_name = "";
    a.person_role = accounts.role_standard;
    a.person_pass = "";
    a.person_confirm = "";
    a.person_err = "";
}

/// Filling in a new person.
pub fn typing(m: *const Model) bool {
    return m.accounts.people_adding;
}

pub fn key(m: *Model, k: []const u8) Cmd {
    otherPeopleKey(m, k);
    return .none;
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    return ui.cat(&.{ common.descLines(m.cur().desc, inner), "\n", peopleBody(m, inner) });
}

fn otherPeopleKey(m: *Model, k: []const u8) void {
    const a = &m.accounts;
    if (!a.people_adding) {
        const max = len(a.people) + 1;
        if (eql(u8, k, "esc")) {
            m.back();
        } else if (isAny(k, &.{ "up", "k" })) {
            a.people_cursor = ui.clamp(a.people_cursor - 1, 0, max);
        } else if (isAny(k, &.{ "down", "j", "tab" })) {
            a.people_cursor = ui.clamp(a.people_cursor + 1, 0, max);
        } else if (eql(u8, k, "a")) {
            a.people_adding = true;
            resetPersonForm(m);
        } else if (isAny(k, &.{ "d", "delete" })) {
            if (a.people_cursor < len(a.people)) {
                const at: usize = @intCast(a.people_cursor);
                a.people = std.mem.concat(app.arena, accounts.Account, &.{ a.people[0..at], a.people[at + 1 ..] }) catch app.oom();
                a.people_cursor = ui.clamp(a.people_cursor, 0, len(a.people) + 1);
            }
        } else if (eql(u8, k, "enter")) {
            if (a.people_cursor < len(a.people)) return;
            if (a.people_cursor == len(a.people)) {
                a.people_adding = true;
                resetPersonForm(m);
            } else {
                m.advance();
            }
        }
        return;
    }

    if (eql(u8, k, "esc")) {
        a.people_adding = false;
        resetPersonForm(m);
        return;
    }
    if (isAny(k, &.{ "tab", "down" })) {
        a.person_field = ui.clamp(a.person_field + 1, 0, 3);
        a.person_err = "";
        return;
    }
    if (isAny(k, &.{ "shift+tab", "up" })) {
        a.person_field = ui.clamp(a.person_field - 1, 0, 3);
        a.person_err = "";
        return;
    }
    if (isAny(k, &.{ "left", "right", "h", "l" })) {
        // As in the Go version, h and l never reach the text fields.
        if (a.person_field == 1) {
            a.person_role = if (eql(u8, a.person_role, accounts.role_admin)) accounts.role_standard else accounts.role_admin;
        }
        return;
    }
    if (eql(u8, k, "enter")) {
        switch (a.person_field) {
            0 => {
                if (accounts.validateUniqueAccountName(m, a.person_name, true)) |err| {
                    a.person_err = err;
                    return;
                }
                a.person_field = 1;
            },
            1 => a.person_field = 2,
            2 => {
                if (a.person_pass.len == 0) {
                    a.person_err = i18n.t("password cannot be empty");
                    return;
                }
                a.person_field = 3;
            },
            else => {
                if (accounts.validateUniqueAccountName(m, a.person_name, true)) |err| {
                    a.person_field = 0;
                    a.person_err = err;
                    return;
                }
                if (!eql(u8, a.person_role, accounts.role_admin) and !eql(u8, a.person_role, accounts.role_standard)) {
                    a.person_field = 1;
                    a.person_err = i18n.t("choose Administrator or Standard");
                    return;
                }
                if (a.person_pass.len == 0) {
                    a.person_field = 2;
                    a.person_err = i18n.t("password cannot be empty");
                    return;
                }
                if (!eql(u8, a.person_confirm, a.person_pass)) {
                    a.person_pass = "";
                    a.person_confirm = "";
                    a.person_field = 2;
                    a.person_err = i18n.t("did not match, try again");
                    return;
                }
                const h = accounts.hash(a.person_pass, &a.person_err) orelse {
                    a.person_pass = "";
                    a.person_confirm = "";
                    a.person_field = 2;
                    return;
                };
                const person: accounts.Account = .{
                    .name = a.person_name,
                    .role = a.person_role,
                    .permissions = &.{"devices"},
                    .password_hash = h,
                    .limit_bytes = a.default_home_limit,
                };
                a.people = std.mem.concat(app.arena, accounts.Account, &.{ a.people, &.{person} }) catch app.oom();
                a.people_adding = false;
                a.people_cursor = len(a.people);
                resetPersonForm(m);
            },
        }
        a.person_err = "";
        return;
    }

    a.person_err = "";
    switch (a.person_field) {
        0 => m.editInput(k, &a.person_name),
        2 => m.editInput(k, &a.person_pass),
        3 => m.editInput(k, &a.person_confirm),
        else => {},
    }
}

fn peopleBody(m: *const Model, _: i64) []const u8 {
    const a = m.accounts;
    var lines: ui.Lines = .{};
    if (a.people_adding) {
        var role = common.roleLabel(a.person_role);
        if (a.person_field == 1) role = ui.cat(&.{ "‹ ", ui.bold(ui.c_brand, role), " ›" });
        const marker = if (a.person_field == 1) "▸ " else "  ";
        lines.add(&.{
            common.accountField(i18n.t("Username"), a.person_name, i18n.t("account name"), false, a.person_field == 0),
            ui.cat(&.{ ui.fg(ui.c_sub, ui.cat(&.{ marker, i18n.t("Role"), "  " })), role }),
            common.accountField(i18n.t("Password"), a.person_pass, "", true, a.person_field == 2),
            common.accountField(i18n.t("Confirm password"), a.person_confirm, "", true, a.person_field == 3),
        });
        if (a.person_pass.len > 0) lines.add(&.{common.strengthLine(a.person_pass)});
        if (a.person_err.len > 0) lines.add(&.{common.warning(a.person_err)});
        lines.add(&.{ui.fg(ui.c_dim, i18n.t("tab or ↑/↓ moves · ←/→ changes role · esc cancels"))});
        return lines.join();
    }

    if (a.people.len == 0) lines.add(&.{ ui.fg(ui.c_sub, i18n.t("No other people added.")), "" });
    for (a.people, 0..) |p, i| {
        const marker = if (a.people_cursor == @as(i64, @intCast(i))) "▸ " else "  ";
        lines.add(&.{ui.cat(&.{ marker, ui.fg(ui.c_text, p.name), ui.fg(ui.c_sub, ui.cat(&.{ "  ", common.roleLabel(p.role) })) })});
    }
    const add_marker = if (a.people_cursor == len(a.people)) "▸ " else "  ";
    const done_marker = if (a.people_cursor == len(a.people) + 1) "▸ " else "  ";
    lines.add(&.{
        ui.cat(&.{ add_marker, ui.fg(ui.c_brand, i18n.t("Add another person")) }),
        ui.cat(&.{ done_marker, ui.fg(ui.c_text, i18n.t("Continue without adding more")) }),
        "",
        ui.fg(ui.c_dim, i18n.t("enter selects · a adds · d removes · esc back")),
    });
    return lines.join();
}
