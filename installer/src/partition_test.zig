// Ports of partition_test.go.
const std = @import("std");
const t = std.testing;
const app = @import("app.zig");
const ui = @import("ui.zig");
const disks = @import("disks.zig");
const net = @import("net.zig");
const strings = @import("strings.zig");
const install = @import("install.zig");
const model = @import("model.zig");
const update = @import("update.zig");
const h = @import("testing.zig");
const layout = @import("layout.zig");
const target = @import("target.zig");
const views = @import("views.zig");
const review = @import("screens/review.zig");
const Model = h.Model;
const Part = h.Part;

const min_root = target.min_root_gib;

fn byMount(segs: []const Part, mount: []const u8) ?Part {
    for (segs) |s| if (std.mem.eql(u8, s.mount, mount)) return s;
    return null;
}

fn byFs(segs: []const Part, fs: []const u8) ?Part {
    for (segs) |s| if (std.mem.eql(u8, s.fs, fs)) return s;
    return null;
}

fn sized(disk_g: i64, swap_g: i64) Model {
    return .{ .disk_g = disk_g, .swap_g = swap_g };
}

test "root carves out swap" {
    const e = h.Env.init();
    defer e.deinit();
    const m = sized(1000, 16);
    try t.expectEqual(999, layout.availRoot(&m));
    try t.expectEqual(983, byMount(layout.layoutSegs(&m), "/").?.size);
    try t.expectEqual(16, byFs(layout.layoutSegs(&m), "swap").?.size);
    for (layout.layoutSegs(&m)) |s| try t.expect(!std.mem.eql(u8, s.status, "free"));
}

test "more swap means less root" {
    const e = h.Env.init();
    defer e.deinit();
    var m = sized(1000, 16);
    const before = byMount(layout.layoutSegs(&m), "/").?.size;
    m.swap_g = 32;
    const after = byMount(layout.layoutSegs(&m), "/").?.size;
    try t.expect(after < before);
    try t.expectEqual(967, after);
}

test "no swap, no segment" {
    const e = h.Env.init();
    defer e.deinit();
    const m = sized(1000, 0);
    try t.expectEqual(null, byFs(layout.layoutSegs(&m), "swap"));
    try t.expectEqual(999, byMount(layout.layoutSegs(&m), "/").?.size);
}

test "swap ceiling" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expectEqual(64, layout.swapCeil(&sized(1000, 0)));
    try t.expectEqual(39 - min_root, layout.swapCeil(&sized(40, 0)));
    try t.expectEqual(0, layout.swapCeil(&sized(min_root, 0)));
}

test "the swap row clamps to the disk" {
    const e = h.Env.init();
    defer e.deinit();
    var m = sized(40, 0);
    layout.setRow(&m, "swap", 50);
    try t.expectEqual(39 - min_root, m.swap_g);
    layout.setRow(&m, "swap", -4);
    try t.expectEqual(0, m.swap_g);
}

test "the ESP is fixed at 512 MiB" {
    const e = h.Env.init();
    defer e.deinit();
    const env = h.installEnv(&h.strategy("whole"));
    try t.expectEqualStrings("512", h.envValue(env, "VOID_ESP_MIB").?);
    try t.expectEqual(null, h.envValue(env, "VOID_ESP_GIB"));
    try t.expectEqual(null, h.envValue(env, "VOID_ESP_MODE"));
}

test "an empty strategy does not default to whole" {
    const e = h.Env.init();
    defer e.deinit();
    const m: Model = .{};
    // Present but empty, so the backend fails closed.
    try t.expectEqualStrings("", h.envValue(h.installEnv(&m), "VOID_STRATEGY").?);
}

test "the whole pick reaches the env" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(h.envHas(h.installEnv(&h.strategy("whole")), "VOID_STRATEGY=whole"));
}

test "disk strategies match the disk" {
    const e = h.Env.init();
    defer e.deinit();
    const blank = model.diskStrategiesFor(.{});
    try t.expectEqual(2, blank.len);
    try t.expectEqualStrings("whole", blank[0].key);
    try t.expectEqualStrings("custom", blank[1].key);
    const words = strings.lower(app.join(&.{ blank[0].label, blank[0].hint }));
    try t.expect(!h.contains(words, "windows") and !h.contains(words, "erase"));

    // A populated disk says what whole means; custom keeps the rest.
    for ([_]bool{ false, true }) |win| {
        const populated = model.diskStrategiesFor(.{ .parts = &.{.{ .dev = "/dev/vda1" }}, .windows = win });
        try t.expectEqual(2, populated.len);
        try t.expectEqualStrings("whole", populated[0].key);
        try h.expectContains(populated[0].label, "Erase");
        try t.expectEqualStrings("custom", populated[1].key);
    }
}

const one_part: []const Part = &.{.{ .dev = "/dev/vda1", .size = 1 }};

fn wiping(stage: u8) Model {
    var m = h.strategy("whole");
    m.existing = one_part;
    m.screens.review.wipe_stage = stage;
    return m;
}

fn hasWipe(m: Model) bool {
    return h.envHas(h.installEnv(&m), "VOID_WIPE_CONFIRMED=1");
}

test "no wipe token before ERASE" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(!hasWipe(wiping(0)));
}

test "wipe token after ERASE" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(hasWipe(wiping(2)));
}

test "a blank disk gets no wipe token" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(!hasWipe(h.strategy("whole")));
}

test "a blank-disk retry arms the wipe" {
    const e = h.Env.init();
    defer e.deinit();
    var m = h.strategy("whole");
    m.attempt.retried = true;
    m.attempt.partitioned = true;
    try t.expect(hasWipe(m));
    m.attempt.partitioned = false;
    try t.expect(!hasWipe(m));
}

test "a whole-disk retry keeps the wipe token" {
    const e = h.Env.init();
    defer e.deinit();
    var m = wiping(2);
    m.attempt.retried = true;
    try t.expect(hasWipe(m));
}

test "a custom install gets the wipe token after ERASE" {
    const e = h.Env.init();
    defer e.deinit();
    var m = h.strategy("custom");
    try t.expect(!hasWipe(m));
    m.screens.review.wipe_stage = 2;
    try t.expect(hasWipe(m));
}

test "the ERASE word is matched ignoring case only" {
    for ([_][]const u8{ "ERASE", "erase", "Erase" }) |ok| try t.expect(std.ascii.eqlIgnoreCase(ok, "ERASE"));
    for ([_][]const u8{ "", "ERAS", "ERASED", "DELETE" }) |bad| try t.expect(!std.ascii.eqlIgnoreCase(bad, "ERASE"));
}

test "the layout offers only the swap row" {
    const e = h.Env.init();
    defer e.deinit();
    const rows = layout.layoutRows(&sized(256, 16));
    try t.expectEqual(1, rows.len);
    try t.expectEqualStrings("swap", rows[0].key);
}

test "online follows the connection" {
    const e = h.Env.init();
    defer e.deinit();
    var m = h.strategy("whole");
    m.net_online = true;
    try t.expect(h.envHas(h.installEnv(&m), "VOID_ONLINE=1"));
    m.net_online = false;
    try t.expect(h.envHas(h.installEnv(&m), "VOID_ONLINE=0"));
}

test "the dotfiles pick reaches the env" {
    const e = h.Env.init();
    defer e.deinit();
    var m = h.strategy("whole");
    try t.expectEqualStrings("", h.envValue(h.installEnv(&m), "VOID_DOTFILES_URL").?);
    m.picks.put("dotfiles", " https://example.org/me/dots ");
    try t.expectEqualStrings("https://example.org/me/dots", h.envValue(h.installEnv(&m), "VOID_DOTFILES_URL").?);
}

test "the wipe token only at stage 2" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(!hasWipe(wiping(0)));
    try t.expect(!hasWipe(wiping(1)));
    try t.expect(hasWipe(wiping(2)));
}

test "excluded disks" {
    const live = "/dev/sda";
    const cases = [_]struct { dev: []const u8, size: []const u8, want: bool }{
        .{ .dev = "/dev/nvme0n1", .size = "512G", .want = false },
        .{ .dev = live, .size = "32G", .want = true },
        .{ .dev = "/dev/zram0", .size = "8G", .want = true },
        .{ .dev = "/dev/sr0", .size = "1024M", .want = true },
        .{ .dev = "/dev/loop0", .size = "2G", .want = true },
        .{ .dev = "/dev/nbd0", .size = "10G", .want = true },
        .{ .dev = "/dev/sdb", .size = "0B", .want = true },
        .{ .dev = "/dev/sdb", .size = "", .want = true },
        .{ .dev = "/dev/mmcblk0boot0", .size = "4M", .want = true },
        .{ .dev = "/dev/mmcblk0rpmb", .size = "4M", .want = true },
        .{ .dev = "/dev/mmcblk0", .size = "64G", .want = false },
    };
    for (cases) |c| try t.expectEqual(c.want, disks.excludeDisk(c.dev, c.size, live));
    try t.expect(!disks.excludeDisk("/dev/sda", "32G", ""));
}

test "the bottom disk of a layered medium" {
    const cases = [_]h.KV{
        .{ "/dev/sda1 part\n/dev/sda disk\n", "/dev/sda" },
        .{ "/dev/mapper/ventoy1 dm\n/dev/sda1 part\n/dev/sda disk\n", "/dev/sda" },
        .{ "/dev/loop0 loop\n", "" },
        .{ "", "" },
    };
    const e = h.Env.init();
    defer e.deinit();
    for (cases) |c| try t.expectEqualStrings(c[1], disks.bottomDisk(c[0]));
}

test "editing input keeps spaces" {
    const e = h.Env.init();
    defer e.deinit();
    var m: Model = .{};
    var s: []const u8 = "";
    for ([_][]const u8{ "h", "space", "i" }) |k| m.editInput(k, &s);
    try t.expectEqualStrings("h i", s);
    m.editInput("space", &s);
    m.editInput("backspace", &s);
    try t.expectEqualStrings("h i", s);
    m.editInput("enter", &s);
    try t.expectEqualStrings("h i", s);
}

test "split nmcli terse lines" {
    const e = h.Env.init();
    defer e.deinit();
    const cases = [_]struct { line: []const u8, want: [3][]const u8 }{
        .{ .line = "HomeNet:72:WPA2", .want = .{ "HomeNet", "72", "WPA2" } },
        .{ .line = "Cafe\\: WiFi:60:WPA2", .want = .{ "Cafe: WiFi", "60", "WPA2" } },
        .{ .line = "Net\\\\Work:55:WPA2", .want = .{ "Net\\Work", "55", "WPA2" } },
        .{ .line = "Guest:40:", .want = .{ "Guest", "40", "" } },
        .{ .line = "Weird\\::10:WPA2", .want = .{ "Weird:", "10", "WPA2" } },
    };
    for (cases) |c| {
        const got = net.splitNMTerse(c.line);
        try t.expectEqual(3, got.len);
        for (c.want, got) |w, g| try t.expectEqualStrings(w, g);
    }
}

test "unescape lsblk values" {
    const e = h.Env.init();
    defer e.deinit();
    const cases = [_]h.KV{
        .{ "Windows\\x20Data", "Windows Data" }, .{ "plain", "plain" },             .{ "", "" },
        .{ "tab\\x09end", "tab\tend" },          .{ "trailing\\x", "trailing\\x" }, .{ "void", "void" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], disks.unescapeLsblk(c[0]));
}

test "sanitize backend lines" {
    const e = h.Env.init();
    defer e.deinit();
    const cases = [_]h.KV{
        .{ "plain log line", "plain log line" },
        .{ "downloading 50%\rdownloading 100%", "downloading 100%" },
        .{ "\x1b[32m ok \x1b[0m", " ok " },
        .{ " foo (1/9)  30%\x1b[K\r foo (1/9) 100%\x1b[K", " foo (1/9) 100%" },
        .{ "\x1b[1;34mheading\x1b[0m done", "heading done" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], install.sanitizeLine(c[0]));
}

test "human sizes" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expectEqualStrings("465.7 GiB (500 GB)", ui.humanSize(500 * 1000 * 1000 * 1000));
    try t.expectEqualStrings("unknown size", ui.humanSize(0));
}

/// Parked on Review with whole + populated disk: where the ERASE gate fires.
fn reviewWipeModel() Model {
    var m = h.strategy("whole");
    m.flow = model.steps();
    m.existing = &.{ .{ .dev = "/dev/vda1" }, .{ .dev = "/dev/vda2" } };
    m.screens.review.yes = true;
    m.net_online = true; // the gate is about ERASE, not connectivity
    h.atStep(&m, "review");
    return m;
}

// Enter on Yes for a populated whole-disk install opens the typed-ERASE prompt
// instead of starting the install.
test "the review wipe gate enters the confirm stage" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    try t.expectEqual(update.Cmd.none, update.onKey(&m, "enter"));
    try t.expectEqual(1, m.screens.review.wipe_stage);
    try t.expectEqualStrings("", m.screens.review.erase_input);
}

// While typing, every key extends the word; the Yes/No toggle and the row
// cursor stay quiet.
test "the review wipe gate accepts ERASE typing" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.wipe_stage = 1;
    for ([_][]const u8{ "E", "R", "A", "S", "E" }) |k| _ = update.onKey(&m, k);
    try t.expectEqualStrings("ERASE", m.screens.review.erase_input);
    try t.expectEqual(1, m.screens.review.wipe_stage);
    try t.expect(m.screens.review.yes);
}

test "esc cancels the review wipe gate" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.wipe_stage = 1;
    m.screens.review.erase_input = "ERA";
    _ = update.onKey(&m, "esc");
    try t.expectEqual(0, m.screens.review.wipe_stage);
    try t.expectEqualStrings("", m.screens.review.erase_input);
}

test "enter without ERASE does not launch" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.wipe_stage = 1;
    m.screens.review.erase_input = "DELETE";
    try t.expectEqual(update.Cmd.none, update.onKey(&m, "enter"));
    try t.expectEqual(1, m.screens.review.wipe_stage);
}

// Not in the Go suite: the exact word does launch, and the token reaches the
// environment.
test "enter with ERASE launches with the token" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.wipe_stage = 1;
    m.screens.review.erase_input = "erase";
    try t.expectEqual(update.Cmd.start_install, update.onKey(&m, "enter"));
    try t.expectEqual(model.State.install, m.state);
    try t.expect(h.envHas(h.installEnv(&m), "VOID_WIPE_CONFIRMED=1"));
}

// Enter on the default No once quit and threw the session away; now it edits the
// row under the cursor, the first one to begin with, and never installs.
test "enter on No in review edits the first row" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.yes = false;
    try t.expectEqual(update.Cmd.none, update.onKey(&m, "enter"));
    try t.expect(m.state != .install);
    try t.expectEqual(0, m.screens.review.wipe_stage);
    try t.expectEqualStrings("keyboard", m.cur().key);
}

test "review's cursor edits every step, past the ninth too" {
    const e = h.Env.init();
    defer e.deinit();
    for ([_][]const u8{ "whole", "custom" }) |strategy| {
        var probe = h.strategy(strategy);
        probe.picks.putSel("keyboard", .{ .main = "us", .extras = &.{"de"} });
        probe.flow = model.steps();
        const ids = review.targets(&probe);
        // Every active step but Review itself has a row.
        try t.expectEqual(views.activeTotal(&probe) - 1, @as(i64, @intCast(ids.len)));
        for (ids, 0..) |id, n| {
            var m = probe;
            m.state = .wizard;
            h.atStep(&m, "review");
            m.screens.review.yes = true;
            for (0..n) |i| _ = update.onKey(&m, if (i % 2 == 0) "down" else "j");
            if (n > 0) try t.expect(!m.screens.review.yes); // moving returns to No
            m.screens.review.yes = false;
            _ = update.onKey(&m, "enter");
            try t.expectEqual(id, m.cur().id);
        }
    }
}

test "review's cursor stops at both ends and survives an edit" {
    const e = h.Env.init();
    defer e.deinit();
    var m = reviewWipeModel();
    m.screens.review.yes = false;
    _ = update.onKey(&m, "k");
    try t.expectEqual(.keyboard, review.selected(&m).?);
    for (0..40) |_| _ = update.onKey(&m, "down");
    try t.expectEqual(.partitions, review.selected(&m).?);
    _ = update.onKey(&m, "up");
    _ = update.onKey(&m, "enter");
    try t.expectEqualStrings("other-people", m.cur().key);
    h.atStep(&m, "review");
    m.loadStep();
    try t.expectEqual(.other_people, review.selected(&m).?);
    // Digits no longer jump anywhere.
    _ = update.onKey(&m, "1");
    try t.expectEqualStrings("review", m.cur().key);
}

// The chosen SSID comes from the picker's own items, never a fresh rescan
// indexed by the old cursor.
test "the SSID resolves from the picker items" {
    const e = h.Env.init();
    defer e.deinit();
    app.paths.offline_repo = app.join(&.{ e.dir, "/none" });
    var m: Model = .{ .flow = model.steps() };
    h.atStep(&m, "network");
    m.net_online = false;
    const st = &m.screens.network;
    st.pick = model.Picker.init(&.{ .{ .key = "Alpha", .label = "Alpha" }, .{ .key = "Beta Net", .label = "Beta Net" } }, true);
    st.pick.cursor = 1;
    _ = update.onKey(&m, "enter");
    try t.expectEqualStrings("Beta Net", st.ssid);
    try t.expectEqual(1, st.stage);
}
