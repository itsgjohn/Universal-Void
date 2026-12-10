// The disk Target module's block reasons (see target.zig),
// moved from custom_test.zig and partition_test.zig with the same inputs and
// expectations.
const std = @import("std");
const t = std.testing;
const disks = @import("disks.zig");
const target = @import("target.zig");
const h = @import("testing.zig");
const ct = @import("custom_test.zig");
const Model = h.Model;
const Part = h.Part;

const customModel = ct.customModel;
const mutParts = ct.mutParts;
const p1 = ct.p1;
const p2 = ct.p2;
const p3 = ct.p3;
const one_part: []const Part = &.{.{ .dev = "/dev/vda1", .size = 1 }};

test "custom block reason" {
    const e = h.Env.init();
    defer e.deinit();
    var blank_esp = customModel(p1, p3);
    mutParts(&blank_esp)[0].raw_fs = "";
    var formatted = blank_esp;
    formatted.custom.format_efi = true;
    var small = customModel(p1, p3);
    mutParts(&small)[2].bytes = 1 << 30;
    var esp_root = customModel(p1, p2);
    mutParts(&esp_root)[1].ptype = target.esp_type_guid;
    var mbr = customModel(p1, p3);
    mutParts(&mbr)[0].ptype = target.esp_type_mbr;
    var other_disk = customModel(p1, p3);
    other_disk.disk_dev = "/dev/sda";
    var empty = customModel("", "");
    empty.custom.parts = &.{};

    const cases = [_]struct { m: Model, want: []const u8 }{
        .{ .m = customModel(p1, p3), .want = "" },
        .{ .m = mbr, .want = "" },
        .{ .m = empty, .want = "no partitions" },
        .{ .m = customModel("", p3), .want = "Choose the EFI" },
        .{ .m = customModel(p1, ""), .want = "Choose the root" },
        .{ .m = customModel(p1, p1), .want = "same partition" },
        .{ .m = customModel(p2, p3), .want = "not an EFI System" },
        .{ .m = blank_esp, .want = "no FAT filesystem" },
        .{ .m = formatted, .want = "" },
        .{ .m = small, .want = "at least" },
        .{ .m = esp_root, .want = "cannot be the root" },
        .{ .m = other_disk, .want = "this disk" },
    };
    for (cases) |c| {
        const got = target.blockReason(&c.m, .layout);
        if (c.want.len == 0) try t.expectEqualStrings("", got) else try h.expectContains(got, c.want);
    }
}

test "a non-vfat or non-ESP EFI partition is rejected" {
    const e = h.Env.init();
    defer e.deinit();
    var m = customModel(p1, p3);
    mutParts(&m)[0].raw_fs = "ext4";
    try h.expectContains(target.blockReason(&m, .layout), "no FAT filesystem");
    m = customModel(p1, p3);
    mutParts(&m)[0].ptype = "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7";
    try h.expectContains(target.blockReason(&m, .layout), "not an EFI System");
}

test "real lsblk rows of a fresh cfdisk table pass the EFI check" {
    const e = h.Env.init();
    defer e.deinit();
    // Captured from the live ISO in a VM after cfdisk wrote a new GPT table:
    // an unformatted EFI System partition and a Linux filesystem partition.
    const out =
        \\NAME="/dev/vda" TYPE="disk" SIZE="21474836480" FSTYPE="" PARTTYPE="" PARTLABEL=""
        \\NAME="/dev/vda1" TYPE="part" SIZE="536870912" FSTYPE="" PARTTYPE="c12a7328-f81f-11d2-ba4b-00a0c93ec93b" PARTLABEL=""
        \\NAME="/dev/vda2" TYPE="part" SIZE="20936900096" FSTYPE="" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" PARTLABEL=""
        \\
    ;
    var m = customModel("/dev/vda1", "/dev/vda2");
    m.disk_dev = "/dev/vda";
    m.custom.disk = "/dev/vda";
    m.custom.parts = disks.parseDiskParts(out).parts;
    // Unformatted ESP: recognised as an ESP, only the filesystem is missing.
    try h.expectContains(target.blockReason(&m, .layout), "no FAT filesystem");
    m.custom.format_efi = true;
    try t.expectEqualStrings("", target.blockReason(&m, .layout));
}

test "the layout gate needs a committed strategy" {
    const e = h.Env.init();
    defer e.deinit();
    var m: Model = .{ .disk_g = 256 };
    try t.expect(target.blockReason(&m, .layout).len != 0);
    m.picks.put("disk", "bogus");
    try t.expect(target.blockReason(&m, .layout).len != 0);
    m.picks.put("disk", "whole");
    try t.expect(target.blockReason(&m, .layout).len == 0);
}

test "a blocked layout says why" {
    const e = h.Env.init();
    defer e.deinit();
    var m = h.strategy("whole");
    m.disk_g = target.min_disk_gib - 1;
    try h.expectContains(target.blockReason(&m, .layout), "needs at least");
    try t.expect(target.blockReason(&m, .layout).len != 0);
    m.disk_g = 256;
    try t.expectEqualStrings("", target.blockReason(&m, .layout));
    try t.expect(target.blockReason(&m, .layout).len == 0);
}

test "diskPopulated reflects the existing partitions" {
    const e = h.Env.init();
    defer e.deinit();
    try t.expect(!target.diskPopulated(&Model{}));
    try t.expect(target.diskPopulated(&Model{ .existing = one_part }));
}
