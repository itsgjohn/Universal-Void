// partitions.zig: the guided Disk layout step of a whole-disk install. The
// logic is in ../layout.zig (rules in ../target.zig), the body in
// part_view.partBody.
const std = @import("std");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const views = @import("../views.zig");
const disks = @import("../disks.zig");
const layout = @import("../layout.zig");
const target = @import("../target.zig");
const part_view = @import("../part_view.zig");
const Model = model.Model;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const keyHint = views.keyHint;

pub const icon = "\u{f1c0}";
pub const body = part_view.partBody;

/// A custom install picks partitions instead.
pub fn active(m: *const Model) bool {
    return target.strategy(m) != .custom;
}

pub fn load(m: *Model) void {
    m.disk_g = m.disk_total;
    m.resetLayoutChoices();
    m.lsel = 0;
    m.s_anim = 0;
    m.existing = disks.sysDiskLayout(m.disk_dev).parts;
    layout.clampSwapToLayout(m); // keep the default swap within the disk
}

pub fn key(m: *Model, k: []const u8) Cmd {
    layout.partKey(m, k);
    return .none;
}

pub fn hints(_: *const Model) []const []const u8 {
    var parts: ui.Lines = .{};
    parts.add(&.{ keyHint("←/→", i18n.t("adjust")), keyHint("shift", i18n.t("±big")), keyHint("↑↓", i18n.t("move")), keyHint("tab", i18n.t("done")), keyHint("esc", i18n.t("back")) });
    return parts.items();
}
