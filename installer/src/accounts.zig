// accounts.zig: the account domain: the state of the three account steps, name
// and hash checks, and the other-accounts TSV the backend reads. It imports no
// key or drawing module; the steps' keys and drawing are in
// screens/administrator.zig, root_account.zig and other_people.zig.
const std = @import("std");
const app = @import("app.zig");
const i18n = @import("i18n.zig");
const password = @import("password.zig");
const Model = @import("model.zig").Model;

const eql = std.mem.eql;

fn isAny(k: []const u8, names: []const []const u8) bool {
    for (names) |n| if (eql(u8, k, n)) return true;
    return false;
}

pub const role_admin = "admin";
pub const role_standard = "standard";
pub const root_locked = "locked";
pub const root_password = "password";
pub const max_home_limit_bytes: u64 = std.math.maxInt(i64);

const reserved_accounts = [_][]const u8{
    "root",     "nobody", "nogroup", "bin",     "daemon",
    "adm",      "mail",   "ftp",     "http",    "operator",
    "shutdown", "halt",   "sync",    "games",   "man",
    "lp",       "news",   "uucp",    "proxy",   "backup",
    "list",     "irc",    "gnats",   "dbus",    "polkitd",
    "avahi",    "cups",   "sddm",    "greeter",
};

pub const Account = struct {
    name: []const u8 = "",
    full_name: []const u8 = "",
    role: []const u8 = "",
    permissions: []const []const u8 = &.{},
    password_hash: []const u8 = "",
    limit_bytes: u64 = 0,
};

pub const State = struct {
    admin_name: []const u8 = "",
    admin_full_name: []const u8 = "",
    admin_password: []const u8 = "",
    admin_confirm: []const u8 = "",
    admin_field: i64 = 0,
    admin_err: []const u8 = "",

    root_mode: []const u8 = "",
    root_stage: u8 = 0,
    root_password: []const u8 = "",
    root_confirm: []const u8 = "",
    root_hash: []const u8 = "",
    root_err: []const u8 = "",

    people: []const Account = &.{},
    people_adding: bool = false,
    people_cursor: i64 = 0,
    person_field: i64 = 0,
    person_name: []const u8 = "",
    person_role: []const u8 = "",
    person_pass: []const u8 = "",
    person_confirm: []const u8 = "",
    person_err: []const u8 = "",

    default_home_limit: u64 = 0,
};

/// Lowercase, starting with a letter or "_", at most 32 characters.
fn nameShape(name: []const u8) bool {
    if (name.len == 0 or name.len > 32) return false;
    for (name, 0..) |c, i| {
        const first = std.ascii.isLower(c) or c == '_';
        if (first) continue;
        if (i == 0 or !(std.ascii.isDigit(c) or c == '-')) return false;
    }
    return true;
}

/// Why name cannot be used for an account, or null.
pub fn validateAccountName(name: []const u8, existing: []const []const u8) ?[]const u8 {
    if (!nameShape(name)) return i18n.t("lowercase; start with a letter or _; 32 characters at most");
    if (std.mem.startsWith(u8, name, "systemd-")) return i18n.t("that name is reserved by the system");
    for (reserved_accounts) |r| if (eql(u8, r, name)) return i18n.t("that name is reserved by the system");
    for (existing) |other| if (eql(u8, name, other)) return i18n.t("that account name is already in use");
    return null;
}

pub fn validateUniqueAccountName(m: *const Model, name: []const u8, include_administrator: bool) ?[]const u8 {
    if (validateAccountName(name, &.{})) |err| return err;
    const taken = i18n.t("that account name is already in use");
    if (include_administrator and eql(u8, name, m.accounts.admin_name)) return taken;
    for (m.accounts.people) |p| if (eql(u8, name, p.name)) return taken;
    return null;
}

pub fn validateAccountFullName(name: []const u8) ?[]const u8 {
    for (name) |c| {
        if (c == ':' or c < 0x20 or c == 0x7f) return i18n.t("full name contains an unsupported character");
    }
    return null;
}

/// v, or fallback when v is blank.
pub fn def(v: []const u8, fallback: []const u8) []const u8 {
    if (trim(v).len == 0) return fallback;
    return v;
}

pub fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n\x0b\x0c");
}

/// A permanent hash of pw, or null with the message to show.
pub fn hash(pw: []const u8, err: *[]const u8) ?[]const u8 {
    const h = password.hashPassword(pw) catch |e| {
        err.* = app.print("could not hash the password: {s}", .{@errorName(e)});
        return null;
    };
    return app.keep(&h);
}

// ───────────────────────── backend handoff ─────────────────────────

fn isCryptChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '.' or c == '/';
}

fn allCrypt(s: []const u8) bool {
    for (s) |c| if (!isCryptChar(c)) return false;
    return true;
}

/// A SHA-512 crypt hash: $6$[rounds=N$]salt(1-16)$hash(86).
pub fn accountHashValid(h: []const u8) bool {
    if (!std.mem.startsWith(u8, h, "$6$")) return false;
    var rest = h[3..];
    if (std.mem.startsWith(u8, rest, "rounds=")) {
        const end = std.mem.indexOfScalar(u8, rest, '$') orelse return false;
        const digits = rest["rounds=".len..end];
        if (digits.len == 0) return false;
        for (digits) |c| if (!std.ascii.isDigit(c)) return false;
        rest = rest[end + 1 ..];
    }
    const end = std.mem.indexOfScalar(u8, rest, '$') orelse return false;
    const salt = rest[0..end];
    const digest = rest[end + 1 ..];
    return salt.len >= 1 and salt.len <= 16 and allCrypt(salt) and digest.len == 86 and allCrypt(digest);
}

pub const Tsv = union(enum) { ok: []const u8, err: []const u8 };

fn tsvFail(comptime format: []const u8, args: anytype) Tsv {
    return .{ .err = app.print(format, args) };
}

/// One line per extra account:
/// name, full name, role, permissions, password hash, home limit.
pub fn extraUsersTSV(administrator: []const u8, people: []const Account) Tsv {
    var out: std.ArrayList(u8) = .empty;
    for (people, 0..) |p, i| {
        if (validateAccountName(p.name, &.{})) |err| return tsvFail("account \"{s}\": {s}", .{ p.name, err });
        var repeated = eql(u8, p.name, administrator);
        for (people[0..i]) |earlier| repeated = repeated or eql(u8, p.name, earlier.name);
        if (repeated) return tsvFail("account \"{s}\": {s}", .{ p.name, i18n.t("that account name is already in use") });
        if (validateAccountFullName(p.full_name)) |err| return tsvFail("account \"{s}\": {s}", .{ p.name, err });
        if (!eql(u8, p.role, role_admin) and !eql(u8, p.role, role_standard)) {
            return tsvFail("account \"{s}\" has invalid role \"{s}\"", .{ p.name, p.role });
        }
        if (!accountHashValid(p.password_hash)) return tsvFail("account \"{s}\" has no password", .{p.name});
        const permissions: []const []const u8 = if (p.permissions.len == 0) &.{"devices"} else p.permissions;
        for (permissions, 0..) |perm, j| {
            if (eql(u8, perm, "admin")) {
                if (!eql(u8, p.role, role_admin)) {
                    return tsvFail("standard account \"{s}\" cannot request admin permission", .{p.name});
                }
            } else if (!isAny(perm, &.{ "devices", "audio", "virtualization", "containers" })) {
                return tsvFail("account \"{s}\" has unknown permission \"{s}\"", .{ p.name, perm });
            }
            if (isAny(perm, permissions[0..j])) return tsvFail("account \"{s}\" repeats permission \"{s}\"", .{ p.name, perm });
        }
        if (p.limit_bytes > max_home_limit_bytes) return tsvFail("account \"{s}\" home limit is too large", .{p.name});
        const joined = std.mem.join(app.arena, ",", permissions) catch app.oom();
        const line = app.print("{s}\t{s}\t{s}\t{s}\t{s}\t{d}\n", .{ p.name, p.full_name, p.role, joined, p.password_hash, p.limit_bytes });
        out.appendSlice(app.arena, line) catch app.oom();
    }
    return .{ .ok = out.items };
}

pub fn extraUsersPath() []const u8 {
    return app.join(&.{ app.paths.runtime_dir, "/extra-users.tsv" });
}

/// Writes the plan privately (0700 directory, 0600 file) and atomically.
pub fn writeExtraUsersTSV(data: []const u8) ![]const u8 {
    const io = app.io;
    const cwd = std.Io.Dir.cwd();
    const dir = app.paths.runtime_dir;
    if (cwd.statFile(io, dir, .{ .follow_symlinks = false })) |st| {
        if (st.kind != .directory) return error.RuntimePathIsNotADirectory;
    } else |err| switch (err) {
        error.FileNotFound => try cwd.createDirPath(io, dir),
        else => return err,
    }
    try cwd.setFilePermissions(io, dir, .fromMode(0o700), .{});

    var random: [8]u8 = undefined;
    io.random(&random);
    const tmp = app.print("{s}/.extra-users-{x}", .{ dir, std.mem.readInt(u64, &random, .little) });
    const file = try cwd.createFile(io, tmp, .{ .exclusive = true, .permissions = .fromMode(0o600) });
    errdefer cwd.deleteFile(io, tmp) catch {};
    {
        defer file.close(io);
        try file.setPermissions(io, .fromMode(0o600));
        try file.writeStreamingAll(io, data);
    }
    const path = extraUsersPath();
    try cwd.rename(tmp, cwd, path, io);
    return path;
}
