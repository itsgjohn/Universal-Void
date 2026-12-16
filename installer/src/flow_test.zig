// Walks the wizard from the intro screen the way a user does: keys in, screen
// text out. These pin down behaviour from outside the steps, so they only look
// at the frame, the picks, the current step and the backend environment.
const std = @import("std");
const t = std.testing;
const install = @import("install.zig");
const update = @import("update.zig");
const views = @import("views.zig");
const h = @import("testing.zig");
const plan = @import("plan.zig");
const Model = h.Model;

const Stop = struct {
    key: []const u8,
    title: []const u8,
    /// Keys that finish the step with its ordinary answer.
    keys: []const []const u8 = &.{"enter"},
    /// Typed after `keys`, each followed by enter.
    text: []const []const u8 = &.{},
};

const password = "secret pw";

/// Every step of a guided install, in order, with two keyboard layouts.
const guided = [_]Stop{
    // Tick the second layout, which floats to the top and leaves the cursor on
    // the first, then pick that as the main one.
    .{ .key = "keyboard", .title = "Keyboard layout", .keys = &.{ "down", "tab", "enter" } },
    .{ .key = "keyboard-switch", .title = "Layout switch key" },
    .{ .key = "locale", .title = "System locale" },
    .{ .key = "timezone", .title = "Time zone" },
    .{ .key = "network", .title = "Network" },
    // The default repository is offered; enter keeps it.
    .{ .key = "dotfiles", .title = "Dotfiles" },
    // The default image is offered first; enter keeps it.
    .{ .key = "boxes", .title = "Boxes" },
    .{ .key = "hardware", .title = "Hardware" },
    .{ .key = "diskpick", .title = "Target disk" },
    // A blank disk lists the whole disk first.
    .{ .key = "disk", .title = "Where to install", .keys = &.{"1"} },
    .{ .key = "partitions", .title = "Disk layout", .keys = &.{"tab"} },
    .{ .key = "hostname", .title = "Hostname" },
    // The username starts filled in; then no full name, and the password twice.
    .{ .key = "administrator", .title = "Administrator account", .keys = &.{ "enter", "enter" }, .text = &.{ password, password } },
    .{ .key = "root-account", .title = "Root account" },
    .{ .key = "other-people", .title = "Other people" },
};

/// Presses through the intro and welcome screens to the first step.
fn start(m: *Model) !void {
    const welcome = h.drive(m, &.{ "x", "x" });
    try t.expectEqual(.welcome, m.state);
    try t.expect(welcome.len > 0);
    _ = h.drive(m, &.{"enter"});
    try t.expectEqual(.wizard, m.state);
}

/// Checks that the wizard shows `stop`.
fn expectStop(m: *Model, key: []const u8, title: []const u8) !void {
    try t.expectEqualStrings(key, m.cur().key);
    try h.expectContains(h.drive(m, &.{}), title);
}

fn answer(m: *Model, stop: Stop) void {
    _ = h.drive(m, stop.keys);
    for (stop.text) |text| {
        _ = h.typeText(m, text);
        _ = h.drive(m, &.{"enter"});
    }
}

/// Answers each stop until the wizard reaches the step `key`.
fn walk(m: *Model, stops: []const Stop, key: []const u8) !void {
    for (stops) |stop| {
        if (std.mem.eql(u8, m.cur().key, key)) return;
        try expectStop(m, stop.key, stop.title);
        answer(m, stop);
    }
    try t.expectEqualStrings(key, m.cur().key);
}

fn bootTo(e: h.Env, key: []const u8) !Model {
    var m = e.boot();
    try start(&m);
    try walk(&m, &guided, key);
    return m;
}

/// An ESP and a Linux root on /dev/vda.
const two_partitions =
    "NAME=\"/dev/vda1\" TYPE=\"part\" SIZE=\"536870912\" FSTYPE=\"vfat\" PARTTYPE=\"c12a7328-f81f-11d2-ba4b-00a0c93ec93b\" PARTLABEL=\"\"\n" ++
    "NAME=\"/dev/vda2\" TYPE=\"part\" SIZE=\"68719476736\" FSTYPE=\"ext4\" PARTTYPE=\"0fc63daf-8483-4772-8e79-3d69d8477de4\" PARTLABEL=\"linux\"";

fn expectEnv(m: *const Model, want: []const []const u8) !void {
    const env = plan.fromModel(m).env();
    try t.expect(env.err == null);
    for (want) |line| {
        if (!h.envHas(env.env, line)) {
            std.debug.print("missing from the environment: {s}\n", .{line});
            return error.MissingEnv;
        }
    }
}

test "flow: whole disk from the intro to the install" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "review");
    const review = h.drive(&m, &.{});
    for ([_][]const u8{
        "Review, then confirm to install",                 "this writes the layout below to /dev/vda",
        "keyboard",                                        "languages  en_US.UTF-8",
        "time zone  UTC",                                  "network    connected",
        "firmware   UEFI",                                 "disk       /dev/vda",
        "hostname   void",                                 "admin      you",
        "root       locked",                               "people     none",
        "dotfiles   https://github.com/itsgjohn/dotfiles", "boxes      default image",
        "ESP 512M · root 99G · swapfile none (zram)",
    }) |text| try h.expectContains(review, text);

    _ = h.drive(&m, &.{ "y", "enter" });
    // A blank disk needs no typed ERASE.
    try t.expectEqual(.install, m.state);
    try expectEnv(&m, &.{
        "VOID_DISK=/dev/vda",      "VOID_STRATEGY=whole",
        "VOID_HOSTNAME=void",      "VOID_KEYMAP=us",
        "VOID_XKB_LAYOUT=us,gb",   "VOID_XKB_OPTIONS=grp:win_space_toggle",
        "VOID_LOCALE=en_US.UTF-8", "VOID_TIMEZONE=UTC",
        "VOID_ONLINE=1",           "VOID_ESP_MIB=512",
        "VOID_SWAP_GIB=0",         "VOID_DOTFILES_URL=https://github.com/itsgjohn/dotfiles",
        "VOID_BOXES=default",
    });
}

test "flow: a populated disk needs the typed ERASE" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    h.machine.parts = two_partitions;
    try start(&m);
    try walk(&m, &guided, "disk");
    // The whole disk comes first, now named for what it does.
    try h.expectContains(h.drive(&m, &.{}), "Erase whole disk");
    _ = h.drive(&m, &.{"1"});
    try walk(&m, guided[10..], "review");

    const prompt = h.drive(&m, &.{ "y", "enter" });
    try t.expectEqual(.wizard, m.state);
    try h.expectContains(prompt, "ERASE");
    _ = h.typeText(&m, "nope");
    _ = h.drive(&m, &.{"enter"});
    try t.expectEqual(.wizard, m.state);
    _ = h.drive(&m, &.{ "backspace", "backspace", "backspace", "backspace" });
    _ = h.typeText(&m, "erase");
    _ = h.drive(&m, &.{"enter"});
    try t.expectEqual(.install, m.state);
    try expectEnv(&m, &.{ "VOID_STRATEGY=whole", "VOID_WIPE_CONFIRMED=1" });
}

test "flow: one keyboard layout skips the switch key" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    try start(&m);
    _ = h.drive(&m, &.{"enter"});
    try expectStop(&m, "locale", "System locale");
    _ = h.drive(&m, &.{"esc"});
    try expectStop(&m, "keyboard", "Keyboard layout");
}

test "flow: custom partitions are picked, then reviewed and erased" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    h.machine.parts = two_partitions;
    try start(&m);
    try walk(&m, &guided, "disk");
    _ = h.drive(&m, &.{"2"});
    try expectStop(&m, "custom", "Custom partition");

    // Tab does nothing until both partitions are chosen.
    try h.expectContains(h.drive(&m, &.{"tab"}), "Choose the EFI partition.");
    try t.expectEqualStrings("custom", m.cur().key);
    try h.expectContains(h.drive(&m, &.{ "down", "enter" }), "EFI partition (mounted at /boot/efi):");
    // The EFI choice moves on to Format; the root row is the one below it.
    _ = h.drive(&m, &.{"enter"});
    try h.expectContains(h.drive(&m, &.{ "down", "enter" }), "Root partition (will be erased, Btrfs):");
    try h.expectContains(h.drive(&m, &.{ "down", "enter" }), "ready, press tab to continue");
    _ = h.drive(&m, &.{"tab"});

    // The guided layout step is skipped.
    try walk(&m, guided[11..], "review");
    const review = h.drive(&m, &.{});
    try h.expectContains(review, "/dev/vda1");
    try h.expectContains(review, "/dev/vda2");
    _ = h.drive(&m, &.{ "y", "enter" });
    _ = h.typeText(&m, "ERASE");
    _ = h.drive(&m, &.{"enter"});
    try t.expectEqual(.install, m.state);
    try expectEnv(&m, &.{
        "VOID_STRATEGY=custom",  "VOID_EFI_PART=/dev/vda1",
        "VOID_EFI_FORMAT=0",     "VOID_ROOT_PART=/dev/vda2",
        "VOID_WIPE_CONFIRMED=1",
    });
}

test "flow: esc walks back from Review to the first step" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "review");
    var i = guided.len;
    while (i > 0) {
        i -= 1;
        _ = h.drive(&m, &.{"esc"});
        try expectStop(&m, guided[i].key, guided[i].title);
    }
    _ = h.drive(&m, &.{"esc"});
    try expectStop(&m, "keyboard", "Keyboard layout");
}

test "flow: each Review row opens its step" {
    const e = h.Env.init();
    defer e.deinit();
    // Every step of a guided install has a row, in flow order except the disk
    // layout, which comes last.
    const rows = guided[0..10] ++ guided[11..] ++ guided[10..11];
    for (rows, 0..) |stop, row| {
        var m = try bootTo(e, "review");
        for (0..row) |_| _ = h.drive(&m, &.{"down"});
        _ = h.drive(&m, &.{"enter"});
        try expectStop(&m, stop.key, stop.title);
    }
}

test "flow: ? and q are typed into text fields, and work elsewhere" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    try start(&m);

    // A list search takes both.
    _ = h.drive(&m, &.{ "/", "q", "?" });
    try t.expect(!m.help);
    try h.expectContains(h.drive(&m, &.{}), "q?");
    _ = h.drive(&m, &.{"esc"});
    _ = h.drive(&m, &.{"?"});
    try t.expect(m.help);
    _ = h.drive(&m, &.{"esc"});
    try t.expect(!m.help);
    try t.expectEqual(.quit, update.update(&m, .{ .key = "q" }));

    try walk(&m, &guided, "hostname");
    try h.expectContains(h.drive(&m, &.{ "q", "?" }), "q?");
    try t.expect(!m.help);
    try t.expectEqualStrings("hostname", m.cur().key);
}

test "flow: an invalid hostname is refused" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "hostname");
    _ = h.typeText(&m, "-bad");
    const frame = h.drive(&m, &.{"enter"});
    try h.expectContains(frame, "no leading or trailing dash");
    try t.expectEqualStrings("hostname", m.cur().key);
    _ = h.drive(&m, &.{ "backspace", "backspace", "backspace", "backspace" });
    _ = h.typeText(&m, "box");
    _ = h.drive(&m, &.{"enter"});
    try t.expectEqualStrings("administrator", m.cur().key);
    try t.expectEqualStrings("box", m.picks.get("hostname"));
}

test "flow: a bad dotfiles URL is refused, an empty one means none" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "dotfiles");
    // The default repository is filled in; clear it.
    for (0.."https://github.com/itsgjohn/dotfiles".len) |_| _ = h.drive(&m, &.{"backspace"});
    _ = h.typeText(&m, "example.org/dots");
    try h.expectContains(h.drive(&m, &.{"enter"}), "start with https://");
    try t.expectEqualStrings("dotfiles", m.cur().key);
    for (0.."example.org/dots".len) |_| _ = h.drive(&m, &.{"backspace"});
    _ = h.typeText(&m, "git@host:me/my dots");
    try h.expectContains(h.drive(&m, &.{"enter"}), "no spaces or quotes");
    for (0.."git@host:me/my dots".len) |_| _ = h.drive(&m, &.{"backspace"});
    _ = h.drive(&m, &.{"enter"});
    try expectStop(&m, "boxes", "Boxes");
    try walk(&m, guided[6..], "review");
    try h.expectContains(h.drive(&m, &.{}), "dotfiles   none");
    try expectEnv(&m, &.{"VOID_DOTFILES_URL="});
}

test "flow: the network can be skipped; the dotfiles wait for later" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    h.machine.online = false;
    try start(&m);
    try walk(&m, &guided, "network");
    try h.expectContains(h.drive(&m, &.{}), "optional: the install needs no network");
    _ = h.drive(&m, &.{"s"});
    try expectStop(&m, "dotfiles", "Dotfiles");
    try t.expectEqualStrings("skipped", m.picks.get("network"));
    try h.expectContains(h.drive(&m, &.{}), "gets a note on how to clone them later");
    _ = h.drive(&m, &.{"enter"});
    try walk(&m, guided[6..], "review");
    const review = h.drive(&m, &.{});
    try h.expectContains(review, "not connected (optional)");
    try h.expectContains(review, "· later (offline)");
    try expectEnv(&m, &.{"VOID_ONLINE=0"});
}

test "flow: a root password and another person reach Review" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "root-account");
    _ = h.drive(&m, &.{ "2", "enter" });
    for (0..2) |_| {
        _ = h.typeText(&m, "rootpw");
        _ = h.drive(&m, &.{"enter"});
    }
    try expectStop(&m, "other-people", "Other people");

    _ = h.drive(&m, &.{"a"});
    // As recorded today: h and l pick the role even in the name field, so the
    // "l" of "alex" never arrives.
    _ = h.typeText(&m, "alex");
    try h.expectContains(h.drive(&m, &.{}), "aex");
    _ = h.drive(&m, &.{ "enter", "enter" }); // name, then the standard role
    for (0..2) |_| {
        _ = h.typeText(&m, "alexpw");
        _ = h.drive(&m, &.{"enter"});
    }
    try h.expectContains(h.drive(&m, &.{}), "aex  Standard");
    // The cursor rests on "add another"; continue is below it.
    _ = h.drive(&m, &.{ "down", "enter" });
    try walk(&m, guided[15..], "review");

    const review = h.drive(&m, &.{});
    try h.expectContains(review, "aex");
    try t.expect(!h.contains(review, "root       locked"));
}

test "flow: offline, a wrong Wi-Fi passphrase stays and a right one moves on" {
    const e = h.Env.init();
    defer e.deinit();
    var m = e.boot();
    h.machine.online = false;
    try start(&m);
    try walk(&m, &guided, "network");
    try h.expectContains(h.drive(&m, &.{}), "HomeNet");
    _ = h.drive(&m, &.{"enter"});
    _ = h.typeText(&m, h.wrong_passphrase);
    try h.expectContains(h.drive(&m, &.{"enter"}), "could not connect");
    try t.expectEqualStrings("network", m.cur().key);
    _ = h.typeText(&m, "q right");
    _ = h.drive(&m, &.{"enter"});
    try expectStop(&m, "dotfiles", "Dotfiles");
    try t.expectEqualStrings("wifi", m.picks.get("network"));
}

test "flow: boxes takes an own image, refuses a bad one, or none" {
    const e = h.Env.init();
    defer e.deinit();
    var m = try bootTo(e, "boxes");
    try h.expectContains(h.drive(&m, &.{}), "Default image");
    // My own image: an empty or bad name is refused.
    _ = h.drive(&m, &.{ "2", "enter" });
    try h.expectContains(h.drive(&m, &.{"enter"}), "type an image name");
    _ = h.typeText(&m, "my image");
    try h.expectContains(h.drive(&m, &.{"enter"}), "letters, digits");
    for (0.."my image".len) |_| _ = h.drive(&m, &.{"backspace"});
    _ = h.typeText(&m, "ghcr.io/me/box:1");
    _ = h.drive(&m, &.{"enter"});
    try expectStop(&m, "hardware", "Hardware");
    try walk(&m, guided[7..], "review");
    try h.expectContains(h.drive(&m, &.{}), "boxes      ghcr.io/me/box:1");
    try expectEnv(&m, &.{ "VOID_BOXES=own", "VOID_BOXES_IMAGE=ghcr.io/me/box:1" });

    // Back to the step from Review: None drops the image.
    var n = try bootTo(e, "boxes");
    _ = h.drive(&n, &.{ "3", "enter" });
    try walk(&n, guided[7..], "review");
    try h.expectContains(h.drive(&n, &.{}), "boxes      none (no image)");
    try expectEnv(&n, &.{"VOID_BOXES=none"});
    const env = plan.fromModel(&n).env();
    for (env.env) |line| try t.expect(!std.mem.startsWith(u8, line, "VOID_BOXES_IMAGE="));
}
