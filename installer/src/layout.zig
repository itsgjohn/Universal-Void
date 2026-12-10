// layout.zig: the guided whole-disk layout: the EFI partition, the Btrfs root
// on the rest, and a swapfile inside the root. The size maths and the layout
// step's keys; the disk rules themselves are in target.zig.
const std = @import("std");
const app = @import("app.zig");
const ui = @import("ui.zig");
const i18n = @import("i18n.zig");
const disks = @import("disks.zig");
const model = @import("model.zig");
const target = @import("target.zig");
const Model = model.Model;
const Part = disks.Part;

const eql = std.mem.eql;
const min_root = target.min_root_gib;

/// One adjustable row of the layout page.
pub const Row = struct {
    key: []const u8,
    label: []const u8 = "",
    sub: []const u8 = "",
    tag: Tag = .none,

    pub const Tag = enum { none, required, recommended, optional };
};

/// The new root's size (GiB) before the swapfile; the ESP counts as 1 GiB.
pub fn availRoot(m: *const Model) i64 {
    return @max(m.disk_g - 1, 0);
}

/// The swapfile cap: at most target.swap_cap_gib, always leaving the root floor.
pub fn swapCeil(m: *const Model) i64 {
    return ui.clamp(availRoot(m) - min_root, 0, target.swap_cap_gib);
}

pub fn clampSwapToLayout(m: *Model) void {
    m.swap_g = ui.clamp(m.swap_g, 0, swapCeil(m));
}

pub fn layoutRows(_: *const Model) []const Row {
    return ui.fa.dupe(Row, &.{
        .{ .key = "swap", .label = i18n.t("Swap (swapfile)"), .sub = i18n.t("0 = none · zram swaps in memory"), .tag = .optional },
    }) catch app.oom();
}

/// A size row's value, bounds and arrow steps.
pub const Spec = struct { value: i64, min: i64, max: i64, step: i64, big: i64 };

pub fn rowSpec(m: *const Model, key: []const u8) Spec {
    if (eql(u8, key, "swap")) return .{ .value = m.swap_g, .min = 0, .max = swapCeil(m), .step = 2, .big = 8 };
    return .{ .value = 0, .min = 0, .max = 1, .step = 1, .big = 1 };
}

pub fn setRow(m: *Model, key: []const u8, value: i64) void {
    const spec = rowSpec(m, key);
    if (eql(u8, key, "swap")) m.swap_g = ui.clamp(value, spec.min, spec.max);
}

pub fn partKey(m: *Model, k: []const u8) void {
    const rows = layoutRows(m);
    const r = rows[@intCast(m.lsel)];
    const last: i64 = @intCast(rows.len - 1);
    const is = struct {
        fn f(key: []const u8, a: []const u8, b: []const u8) bool {
            return eql(u8, key, a) or eql(u8, key, b);
        }
    }.f;
    var delta: i64 = 0; // -2 big left, -1 left, 1 right, 2 big right
    if (is(k, "up", "k")) {
        m.lsel = ui.clamp(m.lsel - 1, 0, last);
    } else if (is(k, "down", "j")) {
        m.lsel = ui.clamp(m.lsel + 1, 0, last);
    } else if (is(k, "left", "h")) {
        delta = -1;
    } else if (is(k, "right", "l")) {
        delta = 1;
    } else if (is(k, "shift+left", "H")) {
        delta = -2;
    } else if (is(k, "shift+right", "L")) {
        delta = 2;
    } else if (eql(u8, k, "a")) {
        m.resetLayoutChoices();
    } else if (eql(u8, k, "tab")) {
        if (target.blockReason(m, .layout).len > 0) return;
        m.picks.put(model.pickKey(.partitions), layoutSummary(m));
        m.advance();
    }
    if (delta == 0) return;
    const sign = std.math.sign(delta);
    const big = delta != sign;
    const spec = rowSpec(m, r.key);
    setRow(m, r.key, spec.value + sign * (if (big) spec.big else spec.step));
}

pub fn layoutSummary(_: *const Model) []const u8 {
    return i18n.t("wiped · btrfs");
}

fn rootPart(size: i64) Part {
    return .{ .dev = "root", .size = size, .fs = "btrfs", .mount = "/", .flags = "-", .status = "new" };
}

/// The planned disk: ESP, root, and the swapfile as its own share.
pub fn layoutSegs(m: *const Model) []const Part {
    var segs: std.ArrayList(Part) = .empty;
    const esp: Part = .{ .dev = "ESP", .size = 1, .fs = "vfat", .mount = "/boot/efi", .flags = "esp", .status = "new" };
    segs.appendSlice(ui.fa, &.{ esp, rootPart(@max(availRoot(m) - m.swap_g, 0)) }) catch app.oom();
    if (m.swap_g > 0) {
        const swap: Part = .{ .dev = "swap", .size = m.swap_g, .fs = "swap", .mount = "[SWAP]", .flags = "swap", .status = "new" };
        segs.append(ui.fa, swap) catch app.oom();
    }
    return segs.items;
}

/// The disk-bar segment of the selected row, for the marker.
pub fn selSeg(m: *const Model) i64 {
    const rows = layoutRows(m);
    if (m.lsel >= @as(i64, @intCast(rows.len))) return -1;
    const r = rows[@intCast(m.lsel)];
    for (layoutSegs(m), 0..) |s, i| {
        if (eql(u8, r.key, "swap") and eql(u8, s.fs, "swap")) return @intCast(i);
    }
    return -1;
}
