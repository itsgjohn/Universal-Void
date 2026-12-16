// plan.zig: the Install plan module: what one install will do, built from the
// Model with fromModel. It owns the wipe rule (may the backend wipe the
// target?) and the backend's VOID_* environment: every variable name the
// installer sends is written here and nowhere else. The pure helpers it calls
// (account name and hash checks, the other-accounts TSV) stay in their own
// modules; only the assembly lives here.
const std = @import("std");
const app = @import("app.zig");
const i18n = @import("i18n.zig");
const lists = @import("lists.zig");
const net = @import("net.zig");
const accounts = @import("accounts.zig");
const model = @import("model.zig");
const target = @import("target.zig");
const review = @import("screens/review.zig");
const dotfiles = @import("screens/dotfiles.zig");
const boxes = @import("screens/boxes.zig");
const Model = model.Model;
const Strategy = target.Strategy;

const eql = std.mem.eql;
const def = accounts.def;

/// env, plus err when the plan could not be completed.
pub const Env = struct { env: []const []const u8 = &.{}, err: ?[]const u8 = null };

/// The inputs of the wipe rule, small enough to test without a Model.
pub const Wipe = struct {
    /// The user typed "ERASE" at Review.
    typed: bool = false,
    /// This run is a retry from the failure screen.
    retried: bool = false,
    /// The failed run reached partitioning: the disk holds our partitions.
    partitioned: bool = false,
    strategy: ?Strategy = null,
    /// Partitions the target held when it was scanned.
    existing: usize = 0,

    /// Whether Review must demand the typed "ERASE": a whole-disk wipe of a
    /// populated disk, or a custom install (its root partition is formatted).
    pub fn needsAck(w: Wipe) bool {
        return switch (w.strategy orelse return false) {
            .whole => w.existing > 0,
            .custom => true,
        };
    }

    /// Whether the backend may wipe the target. The typed "ERASE" authorizes
    /// it. A disk that was blank at Review needed no ack, but a failed attempt
    /// that reached partitioning left its own debris there, so the retry may
    /// wipe it. A preflight failure earns no token.
    pub fn authorised(w: Wipe) bool {
        if (w.typed) return w.strategy != null;
        return w.retried and w.partitioned and w.strategy == .whole and w.existing == 0;
    }
};

/// The wipe rule's inputs: the Model's picks, plus the retried/partitioned
/// facts from the install Attempt.
pub fn wipeOf(m: *const Model) Wipe {
    return .{
        .typed = review.eraseTyped(m),
        .retried = m.attempt.retried,
        .partitioned = m.attempt.partitioned,
        .strategy = target.strategy(m),
        .existing = m.existing.len,
    };
}

pub const Custom = struct {
    efi: []const u8 = "",
    format_efi: bool = false,
    root: []const u8 = "",
};

/// One install, as data. Defaults are already applied; the time zone and the
/// accounts are checked when the environment is built.
pub const Plan = struct {
    disk: []const u8 = "",
    strategy: ?Strategy = null,
    hostname: []const u8 = "",
    /// The administrator's name as typed (validated by env).
    username: []const u8 = "",
    password_hash: []const u8 = "",
    keymap: []const u8 = "",
    xkb_layout: []const u8 = "", // comma list, main layout first
    xkb_variant: []const u8 = "", // one slot per layout
    xkb_options: []const u8 = "",
    locale: []const u8 = "",
    extra_locales: []const u8 = "", // space list
    /// As picked; env normalizes it.
    timezone: []const u8 = "",
    /// The live medium's repository, when it has a usable one.
    offline_repo: ?[]const u8 = null,
    online: bool = false,
    dotfiles_url: []const u8 = "",
    /// default, own or none (screens/boxes.zig).
    boxes_mode: []const u8 = boxes.mode_default,
    /// The image of the own mode, "" otherwise.
    boxes_image: []const u8 = "",
    swap_gib: i64 = 0,
    custom: Custom = .{},
    wipe: Wipe = .{},
    accounts: accounts.State = .{},

    /// Whether Review must demand the typed "ERASE".
    pub fn needsEraseAck(p: *const Plan) bool {
        return p.wipe.needsAck();
    }

    /// Whether the backend may wipe the target.
    pub fn wipeAuthorised(p: *const Plan) bool {
        return p.wipe.authorised();
    }

    /// The VOID_* environment the backend reads (see README.md). On err, env
    /// holds what was built before the failure.
    pub fn env(p: *const Plan) Env {
        const timezone = switch (lists.normalizeTimezone(p.timezone)) {
            .ok => |v| v,
            .err => |e| return .{ .err = app.print("time zone: {s}", .{e}) },
        };
        var out: std.ArrayList([]const u8) = .empty;

        put(&out, "VOID_DISK", p.disk);
        // No default for the strategy: an empty value must reach the backend
        // so it fails closed (see target.envValue).
        put(&out, "VOID_STRATEGY", target.envValue(p.strategy));
        put(&out, "VOID_HOSTNAME", p.hostname);
        put(&out, "VOID_USERNAME", def(p.username, model.default_hostname));
        put(&out, "VOID_PASSWORD_HASH", p.password_hash);
        put(&out, "VOID_KEYMAP", p.keymap);
        put(&out, "VOID_XKB_LAYOUT", p.xkb_layout);
        put(&out, "VOID_XKB_VARIANT", p.xkb_variant);
        put(&out, "VOID_XKB_OPTIONS", p.xkb_options);
        put(&out, "VOID_LOCALE", p.locale);
        put(&out, "VOID_EXTRA_LOCALES", p.extra_locales);
        put(&out, "VOID_TIMEZONE", timezone);
        // Every package comes from the live medium's repository. Online only
        // decides whether the dotfiles are cloned and the Wi-Fi is kept.
        if (p.offline_repo) |path| put(&out, "VOID_OFFLINE_REPO", path);
        put(&out, "VOID_ONLINE", if (p.online) "1" else "0");
        put(&out, "VOID_DOTFILES_URL", p.dotfiles_url);
        put(&out, "VOID_BOXES", p.boxes_mode);
        if (p.boxes_image.len > 0) put(&out, "VOID_BOXES_IMAGE", p.boxes_image);
        // A custom install names its partitions; the others hand over sizes.
        if (p.strategy == .custom) {
            put(&out, "VOID_EFI_PART", p.custom.efi);
            put(&out, "VOID_EFI_FORMAT", if (p.custom.format_efi) "1" else "0");
            put(&out, "VOID_ROOT_PART", p.custom.root);
        } else {
            put(&out, "VOID_ESP_MIB", app.print("{d}", .{target.esp_mib}));
            put(&out, "VOID_SWAP_GIB", app.print("{d}", .{p.swap_gib}));
        }
        if (p.wipeAuthorised()) put(&out, "VOID_WIPE_CONFIRMED", "1");
        if (accountsEnv(p, &out)) |e| return .{ .env = out.items, .err = e };
        return .{ .env = out.items };
    }
};

/// The plan for the install the Model describes.
pub fn fromModel(m: *const Model) Plan {
    // Comma lists, main layout first, one variant slot per layout.
    const xkb = m.xkbLayouts(app.arena);
    const layouts = app.arena.alloc([]const u8, xkb.len) catch app.oom();
    const variants = app.arena.alloc([]const u8, xkb.len) catch app.oom();
    for (xkb, layouts, variants) |x, *l, *v| {
        l.* = x.layout;
        v.* = x.variant;
    }
    return .{
        .disk = m.disk_dev,
        .strategy = target.strategy(m),
        .hostname = def(m.picks.get(model.pickKey(.hostname)), model.default_hostname),
        .username = m.picks.get("username"),
        .password_hash = m.pw_hash,
        .keymap = def(m.picks.get(model.pickKey(.keyboard)), model.default_keymap),
        .xkb_layout = std.mem.join(app.arena, ",", layouts) catch app.oom(),
        .xkb_variant = std.mem.join(app.arena, ",", variants) catch app.oom(),
        .xkb_options = m.xkbOptions(),
        .locale = def(m.picks.get(model.pickKey(.locale)), model.default_locale),
        .extra_locales = std.mem.join(app.arena, " ", m.picks.extras(model.pickKey(.locale))) catch app.oom(),
        .timezone = def(m.picks.get(model.pickKey(.timezone)), model.default_timezone),
        .offline_repo = net.offlineRepo(),
        .online = m.net_online,
        .dotfiles_url = dotfiles.url(m),
        .boxes_mode = boxes.mode(m),
        .boxes_image = boxes.image(m),
        .swap_gib = m.swap_g,
        .custom = .{ .efi = m.custom.efi, .format_efi = m.custom.format_efi, .root = m.custom.root },
        .wipe = wipeOf(m),
        .accounts = m.accounts,
    };
}

fn put(list: *std.ArrayList([]const u8), key: []const u8, value: []const u8) void {
    app.append([]const u8, list, app.join(&.{ key, "=", value }));
}

/// Appends the accounts' variables; returns why they cannot be built.
fn accountsEnv(p: *const Plan, out: *std.ArrayList([]const u8)) ?[]const u8 {
    const a = p.accounts;
    if (accounts.validateAccountName(p.username, &.{})) |err| return app.print("administrator account: {s}", .{err});
    if (!accounts.accountHashValid(p.password_hash)) return i18n.t("administrator password is not set");
    const full_name = accounts.trim(a.admin_full_name);
    if (accounts.validateAccountFullName(full_name)) |err| return app.print("administrator account: {s}", .{err});

    // Checked before anything is added, as the accounts block went in whole.
    const mode = if (a.root_mode.len == 0) accounts.root_locked else a.root_mode;
    const root_ok = eql(u8, mode, accounts.root_locked) or eql(u8, mode, accounts.root_password);
    if (!root_ok) return app.print("invalid root account mode \"{s}\"", .{mode});
    if (eql(u8, mode, accounts.root_password) and !accounts.accountHashValid(a.root_hash)) {
        return i18n.t("root password is not set");
    }

    var acc: std.ArrayList([]const u8) = .empty;
    if (full_name.len > 0) put(&acc, "VOID_FULLNAME", full_name);
    put(&acc, "VOID_ROOT_MODE", mode);
    if (eql(u8, mode, accounts.root_password)) put(&acc, "VOID_ROOT_PASSWORD_HASH", a.root_hash);
    if (a.default_home_limit > 0) put(&acc, "VOID_HOME_LIMIT_BYTES", app.print("{d}", .{a.default_home_limit}));
    if (a.people.len == 0) {
        std.Io.Dir.cwd().deleteFile(app.io, accounts.extraUsersPath()) catch {};
    } else {
        const data = switch (accounts.extraUsersTSV(p.username, a.people)) {
            .ok => |d| d,
            .err => |e| return e,
        };
        const path = accounts.writeExtraUsersTSV(data) catch |e| return app.print("writing other accounts: {s}", .{@errorName(e)});
        put(&acc, "VOID_EXTRA_USERS_FILE", path);
    }
    out.appendSlice(app.arena, acc.items) catch app.oom();
    return null;
}
