// The Install plan module (see plan.zig): the wipe rule as a table over its
// inputs, and the contract that every VOID_* name the plan can emit is read
// somewhere in backend/.
const std = @import("std");
const t = std.testing;
const app = @import("app.zig");
const plan = @import("plan.zig");
const h = @import("testing.zig");
const Part = h.Part;

const one_part: []const Part = &.{.{ .dev = "/dev/vda1", .size = 1 }};

// Moved from target_test.zig: same inputs and expectations, now asked of the plan.
test "when the ERASE ack is needed" {
    const e = h.Env.init();
    defer e.deinit();
    var whole = h.strategy("whole");
    try t.expect(!plan.wipeOf(&whole).needsAck());
    whole.existing = one_part;
    try t.expect(plan.wipeOf(&whole).needsAck());
    try t.expect(plan.wipeOf(&h.strategy("custom")).needsAck());
    try t.expect(!plan.wipeOf(&h.strategy("")).needsAck());
}

test "the wipe rule over its inputs" {
    const Row = struct { w: plan.Wipe, want: bool };
    const rows = [_]Row{
        // No strategy: never, typed or not.
        .{ .w = .{}, .want = false },
        .{ .w = .{ .typed = true }, .want = false },
        .{ .w = .{ .retried = true, .partitioned = true }, .want = false },
        // Typed ERASE authorises both strategies, retry or not.
        .{ .w = .{ .typed = true, .strategy = .whole, .existing = 1 }, .want = true },
        .{ .w = .{ .typed = true, .strategy = .whole }, .want = true },
        .{ .w = .{ .typed = true, .strategy = .custom }, .want = true },
        .{ .w = .{ .typed = true, .strategy = .whole, .existing = 1, .retried = true }, .want = true },
        // Untyped: only a whole-disk retry of a blank disk our run partitioned.
        .{ .w = .{ .strategy = .whole }, .want = false },
        .{ .w = .{ .strategy = .whole, .existing = 1 }, .want = false },
        .{ .w = .{ .strategy = .whole, .retried = true }, .want = false },
        .{ .w = .{ .strategy = .whole, .partitioned = true }, .want = false },
        .{ .w = .{ .strategy = .whole, .retried = true, .partitioned = true }, .want = true },
        .{ .w = .{ .strategy = .whole, .retried = true, .partitioned = true, .existing = 1 }, .want = false },
        .{ .w = .{ .strategy = .custom, .retried = true, .partitioned = true }, .want = false },
    };
    for (rows, 0..) |r, i| {
        if (r.w.authorised() != r.want) {
            std.debug.print("wipe rule row {d}: want {}\n", .{ i, r.want });
            return error.WipeRule;
        }
    }
}

/// The VOID_* names quoted in plan.zig: everything the plan can emit.
fn emittedNames() []const []const u8 {
    const src = @embedFile("plan.zig");
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, src, i, "\"VOID_")) |at| {
        var end = at + 1;
        while (end < src.len and (std.ascii.isUpper(src[end]) or std.ascii.isDigit(src[end]) or src[end] == '_')) end += 1;
        app.append([]const u8, &out, src[at + 1 .. end]);
        i = end;
    }
    return out.items;
}

/// Every file directly in backend/ and backend/hooks/, concatenated.
fn backendText() ![]const u8 {
    var all: std.ArrayList(u8) = .empty;
    for ([_][]const u8{ "backend", "backend/hooks" }) |dir_path| {
        var dir = try std.Io.Dir.cwd().openDir(app.io, dir_path, .{ .iterate = true });
        defer dir.close(app.io);
        var it = dir.iterate();
        while (try it.next(app.io)) |entry| {
            if (entry.kind != .file) continue;
            const data = app.readFile(app.join(&.{ dir_path, "/", entry.name })) orelse return error.Unreadable;
            all.appendSlice(app.arena, data) catch app.oom();
        }
    }
    return all.items;
}

fn isIdent(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

/// Whether text names the variable as a whole word (not a longer name).
fn readsName(text: []const u8, name: []const u8) bool {
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, text, i, name)) |at| {
        const end = at + name.len;
        if ((at == 0 or !isIdent(text[at - 1])) and (end == text.len or !isIdent(text[end]))) return true;
        i = end;
    }
    return false;
}

test "every variable the plan emits is read by the backend" {
    const e = h.Env.init();
    defer e.deinit();
    const names = emittedNames();
    // Catches a broken scan: the plan sends well over a dozen variables.
    try t.expect(names.len >= 20);
    const text = try backendText();
    for (names) |name| {
        if (!readsName(text, name)) {
            std.debug.print("plan.zig emits {s}, but no file in backend/ reads it\n", .{name});
            return error.UnreadVariable;
        }
    }
}
