// custom.zig: the "Custom partition" domain: the choices (State), the scan of the
// target disk, and the Review summary. The step's keys and drawing are in
// screens/custom.zig.
const std = @import("std");
const app = @import("app.zig");
const ui = @import("ui.zig");
const i18n = @import("i18n.zig");
const disks = @import("disks.zig");
const accounts = @import("accounts.zig");
const model = @import("model.zig");
const target = @import("target.zig");
const Model = model.Model;
const Part = disks.Part;

const eql = std.mem.eql;
const def = accounts.def;
const findPart = target.findPart;
const isESP = target.isESP;

/// Which part of the screen has the keyboard.
pub const Stage = enum { menu, pick_efi, pick_root };

// Rows of the menu.
pub const row_cfdisk = 0;
pub const row_efi = 1;
pub const row_format = 2;
pub const row_root = 3;
pub const row_count = 4;

pub const State = struct {
    disk: []const u8 = "", // the disk the selections belong to
    parts: []const Part = &.{}, // its partitions, as last scanned
    efi: []const u8 = "", // chosen device paths ("" = not chosen)
    root: []const u8 = "",
    format_efi: bool = false, // off so other bootloaders on the ESP survive
    cursor: i64 = 0,
    stage: Stage = .menu,
    err: []const u8 = "", // cfdisk failure
};

fn scan(disk: []const u8) []const Part {
    return disks.sysDiskLayout(disk).parts;
}

/// The command the cfdisk action runs.
pub fn cfdiskArgv(disk: []const u8) []const []const u8 {
    return app.arena.dupe([]const u8, &.{ "cfdisk", disk }) catch app.oom();
}

/// Tests replace it to supply a partition table.
pub var scan_disk: *const fn (disk: []const u8) []const Part = scan;

fn unchanged(old: []const Part, new: []const Part, path: []const u8) bool {
    const a = findPart(old, path) orelse return false;
    const b = findPart(new, path) orelse return false;
    return a.bytes == b.bytes and eql(u8, a.ptype, b.ptype) and eql(u8, a.fs, b.fs);
}

/// Re-reads the partition table. A selection is kept only if that partition is
/// unchanged: after repartitioning the same path can name a different one, and
/// the root one gets erased.
pub fn rescanCustom(m: *Model) void {
    const old = m.custom;
    m.custom.parts = scan_disk(m.disk_dev);
    if (!unchanged(old.parts, m.custom.parts, old.efi)) {
        m.custom.efi = "";
        m.custom.format_efi = false;
    }
    if (!unchanged(old.parts, m.custom.parts, old.root)) m.custom.root = "";
}

/// The one-line "what is this partition" used in the pickers.
pub fn partDescription(p: Part) []const u8 {
    const fs = if (p.raw_fs.len == 0) i18n.t("unformatted") else p.raw_fs;
    const out = ui.cat(&.{ ui.humanSize(p.bytes), " · ", fs });
    if (isESP(p)) return ui.cat(&.{ out, " · ESP" });
    // p.dev is the partition label, or a stand-in when it has none.
    if (eql(u8, p.dev, i18n.t("partition")) or std.ascii.eqlIgnoreCase(p.dev, p.raw_fs)) return out;
    return ui.cat(&.{ out, " · ", p.dev });
}

/// The custom strategy's summary on Review.
pub fn customReviewLines(m: *const Model, w: i64) []const []const u8 {
    var efi = i18n.t("kept, not formatted");
    var color = ui.c_text;
    if (m.custom.format_efi) {
        efi = i18n.t("FORMATTED (FAT32)");
        color = ui.c_red;
    }
    const cell = struct {
        fn f(k: []const u8, v: []const u8, width: i64) []const u8 {
            return ui.cat(&.{ ui.fg(ui.c_sub, k), ui.truncate(v, width - 11, "…") });
        }
    }.f;
    var out: ui.Lines = .{};
    out.add(&.{
        cell("efi        ", ui.fg(color, ui.cat(&.{ def(m.custom.efi, "-"), " · /boot/efi · ", efi })), w),
        cell("root       ", ui.fg(ui.c_red, ui.cat(&.{ def(m.custom.root, "-"), " · ", i18n.t("erased, new Btrfs") })), w),
    });
    return out.items();
}
