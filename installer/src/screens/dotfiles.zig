// dotfiles.zig: the Dotfiles step, a text field for the git repository with
// your configs. When the install is online the backend checks it out over your
// home as a bare repository with void-dotfiles (backend/hooks/90-finish.sh);
// offline it leaves a note in your home instead. Empty means no dotfiles: the defaults stay.
const std = @import("std");
const app = @import("../app.zig");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const views = @import("../views.zig");
const common = @import("common.zig");
const Model = model.Model;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const startsWith = std.mem.startsWith;
const keyHint = views.keyHint;

pub const icon = "\u{f1d3}";

/// What the empty field shows.
const none = "none";

pub const State = struct {
    input: []const u8 = "",
    err: []const u8 = "", // why enter was refused
};

/// The chosen repository, "" for none.
pub fn url(m: *const Model) []const u8 {
    const v = m.picks.get(model.pickKey(.dotfiles));
    return std.mem.trim(u8, v, " ");
}

/// Returning to the step shows what was entered before; the first visit
/// offers the default repository.
pub fn load(m: *Model) void {
    const pick = model.pickKey(.dotfiles);
    const seen = for (m.picks.keys.items) |k| {
        if (eql(u8, k, pick)) break true;
    } else false;
    m.screens.dotfiles = .{ .input = if (seen) m.picks.get(pick) else model.default_dotfiles };
}

/// Why v is not a usable repository address, "" when it is. Mirrors check_url
/// in backend/lib.sh: the URL is written into a script in the new system.
pub fn invalid(v: []const u8) []const u8 {
    if (v.len == 0) return "";
    for (v) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, ":/._@~+%=-", c) == null) return i18n.t("no spaces or quotes");
    }
    for ([_][]const u8{ "https://", "http://", "ssh://", "git://", "git@" }) |p| if (startsWith(u8, v, p) and v.len > p.len) return "";
    return i18n.t("start with https://, ssh://, git:// or git@");
}

pub fn key(m: *Model, k: []const u8) Cmd {
    const st = &m.screens.dotfiles;
    if (eql(u8, k, "esc")) {
        // Typing skips the global esc; load clears the error next visit.
        m.back();
    } else if (eql(u8, k, "enter")) {
        const v = std.mem.trim(u8, st.input, " ");
        const err = invalid(v);
        if (err.len > 0) {
            st.err = err;
            return .none;
        }
        st.err = "";
        m.picks.put(model.pickKey(.dotfiles), v);
        m.advance();
    } else {
        st.err = "";
        m.editInput(k, &st.input);
    }
    return .none;
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    const s = m.cur();
    const st = m.screens.dotfiles;
    var c: ui.Buf = .{};
    c.add(&.{ common.descLines(s.desc, inner), "\n", views.inputBox(st.input, i18n.t(none), false), "\n" });
    if (st.err.len > 0) {
        c.add(&.{ ui.fg(ui.c_red, ui.cat(&.{ "⚠ ", st.err })), "\n" });
    } else if (m.net_online) {
        c.add(&.{ ui.fg(ui.c_dim, i18n.t("enter to accept · empty for none")), "\n" });
    } else {
        c.add(&.{ ui.fg(ui.c_yell, i18n.t("Not connected: the defaults are installed, and your home")), "\n" });
        c.add(&.{ ui.fg(ui.c_yell, i18n.t("gets a note on how to clone them later.")), "\n" });
    }
    return c.str();
}

pub fn hints(_: *const Model) []const []const u8 {
    return ui.fa.dupe([]const u8, &.{ keyHint("type", i18n.t("edit")), keyHint("enter", i18n.t("accept")), keyHint("esc", i18n.t("back")), keyHint("q", i18n.t("quit")) }) catch app.oom();
}

/// The repository's name; blank for none.
pub fn railValue(m: *const Model) []const u8 {
    const v = url(m);
    if (v.len == 0) return "";
    const trimmed = if (std.mem.lastIndexOfScalar(u8, v, '/')) |i| v[i + 1 ..] else v;
    return if (trimmed.len > 0) trimmed else v;
}

/// Every key goes into the field.
pub fn typing(_: *const Model) bool {
    return true;
}
