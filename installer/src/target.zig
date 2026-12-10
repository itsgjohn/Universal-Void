// target.zig: the disk Target module: which disk target the user chose (the
// whole disk or picked partitions) and whether it is valid. Every disk rule
// lives here: the ESP's size and type, the size floors, the swap cap, the ESP
// checks and the block reasons of both strategies. Callers ask one interface,
// blockReason, and never compare strategy strings.
const std = @import("std");
const ui = @import("ui.zig");
const i18n = @import("i18n.zig");
const disks = @import("disks.zig");
const model = @import("model.zig");
const views = @import("views.zig");
const Model = model.Model;
const Part = disks.Part;

const eql = std.mem.eql;

/// How the target disk is used. The tag names are the wire values: the
/// disk step's pick and the backend's VOID_STRATEGY.
pub const Strategy = enum {
    whole, // wipe the disk, guided layout
    custom, // install to partitions the user picked

    /// The string the model stores and the backend reads.
    pub fn value(s: Strategy) []const u8 {
        return @tagName(s);
    }

    /// null for "" or anything else unknown: callers then fail closed.
    pub fn parse(v: []const u8) ?Strategy {
        return std.meta.stringToEnum(Strategy, v);
    }
};

/// The committed strategy, null when none (or an unknown one) is picked.
pub fn strategy(m: *const Model) ?Strategy {
    return Strategy.parse(m.picks.get(model.pickKey(.disk)));
}

/// VOID_STRATEGY's value: empty when no strategy is committed, so the backend
/// fails closed. Defaulting to whole would be a silent wipe path.
pub fn envValue(s: ?Strategy) []const u8 {
    return if (s) |x| x.value() else "";
}

/// The EFI partition the backend creates on a whole disk (VOID_ESP_MIB).
pub const esp_mib = 512;
/// The ESP as the layout lines name it.
pub const esp_label = std.fmt.comptimePrint("ESP {d}M", .{esp_mib});
/// The partition types of an EFI System Partition on GPT and MBR disks.
pub const esp_type_guid = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b";
pub const esp_type_mbr = "0xef";

/// The smallest target the installer accepts (GiB). The installed system
/// takes about 1.7 GB, so these only refuse a disk it cannot fit on; 20 GB or
/// more is comfortable in practice.
pub const min_disk_gib = 4; // whole disk
pub const min_root_gib = 3; // root partition (Custom)
/// The swapfile cap (GiB). layout.swapCeil also always leaves min_root_gib.
pub const swap_cap_gib = 64;

pub fn isESP(p: Part) bool {
    return eql(u8, p.ptype, esp_type_guid) or eql(u8, p.ptype, esp_type_mbr);
}

/// Whether lsblk reports a FAT filesystem (an ESP's fs reads "fat32" whether or
/// not it is formatted, so this uses the probed one).
pub fn isFAT(p: Part) bool {
    return eql(u8, p.raw_fs, "vfat");
}

pub fn findPart(parts: []const Part, path: []const u8) ?Part {
    if (path.len == 0) return null;
    for (parts) |p| if (eql(u8, p.path, path)) return p;
    return null;
}

/// Whether the target disk holds any partition. Review then demands the typed
/// "ERASE" before a whole-disk install (plan.Wipe.needsAck).
pub fn diskPopulated(m: *const Model) bool {
    return m.existing.len > 0;
}

/// Where the question is asked.
pub const Gate = enum {
    /// The target step itself (Disk layout or Custom partition): may the user
    /// move on?
    layout,
    /// Review: may the install start? The whole disk's size was gated at the
    /// layout step; a custom selection is checked again (cfdisk can change it).
    install,
};

/// Why the target cannot be used at this gate, "" when it can.
pub fn blockReason(m: *const Model, gate: Gate) []const u8 {
    switch (gate) {
        .layout => return switch (strategy(m) orelse return noStrategyReason(m)) {
            .whole => diskSizeReason(m),
            .custom => customReason(m),
        },
        .install => {
            if (views.biosBlocked(m)) return i18n.t("Booted in BIOS / legacy mode; the install is UEFI-only.");
            if (strategy(m) == .custom) return customReason(m);
            return "";
        },
    }
}

fn diskSizeReason(m: *const Model) []const u8 {
    if (m.disk_g >= min_disk_gib) return "";
    return i18n.tf("Disk is {d}G; " ++ ui.product_name ++ " needs at least {d}G. Press esc to pick another.", .{ m.disk_g, min_disk_gib });
}

fn noStrategyReason(m: *const Model) []const u8 {
    const r = diskSizeReason(m);
    if (r.len > 0) return r;
    return i18n.t("Choose a disk strategy first (press esc).");
}

fn customReason(m: *const Model) []const u8 {
    const c = m.custom;
    if (!eql(u8, c.disk, m.disk_dev)) return i18n.t("Choose the partitions for this disk.");
    if (c.parts.len == 0) return i18n.t("This disk has no partitions. Create them with cfdisk.");
    const efi = findPart(c.parts, c.efi) orelse return i18n.t("Choose the EFI partition.");
    if (!isESP(efi)) return i18n.tf("{s} is not an EFI System partition (set its type in cfdisk).", .{efi.path});
    if (!c.format_efi and !isFAT(efi)) return i18n.tf("{s} has no FAT filesystem; choose another or turn Format on.", .{efi.path});
    const root = findPart(c.parts, c.root) orelse return i18n.t("Choose the root partition.");
    if (eql(u8, root.path, efi.path)) return i18n.t("EFI and root cannot be the same partition.");
    if (isESP(root)) return i18n.tf("{s} is an EFI System partition; it cannot be the root.", .{root.path});
    if (root.bytes < @as(i64, min_root_gib) << 30) {
        return i18n.tf("Root needs at least {d} GiB.", .{min_root_gib});
    }
    return "";
}
