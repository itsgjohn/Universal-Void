// Ports of timezone_test.go, wifi_backend_test.go and diskenum_test.go.
const std = @import("std");
const t = std.testing;
const app = @import("app.zig");
const disks = @import("disks.zig");
const lists = @import("lists.zig");
const net = @import("net.zig");
const model = @import("model.zig");
const h = @import("testing.zig");
const layout = @import("layout.zig");

test "normalize time zone" {
    const e = h.Env.init();
    defer e.deinit();
    const cases = [_]h.KV{
        .{ "America/Sao_Paulo", "America/Sao_Paulo" },
        .{ "UTC-3", "Etc/GMT+3" },
        .{ "GMT+5", "Etc/GMT-5" },
        .{ "UTC+0", "UTC" },
        .{ "auto", "auto" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], lists.normalizeTimezone(c[0]).ok);
}

test "normalize time zone rejects unknown values" {
    const e = h.Env.init();
    defer e.deinit();
    for ([_][]const u8{ "UTC-15", "UTC-3:30", "Not/A_Zone", "../UTC", "/usr/share/zoneinfo/UTC" }) |input| {
        try t.expect(lists.normalizeTimezone(input) == .err);
    }
}

test "time zone offset aliases are searchable and explain Etc signs" {
    const e = h.Env.init();
    defer e.deinit();
    const aliases = lists.timezoneOffsetAliases(&.{
        .{ .key = "Etc/GMT+3", .label = "" },
        .{ .key = "Etc/GMT-14", .label = "" },
    });
    try t.expectEqual(2, aliases.len);
    var p = model.Picker.init(aliases, false);
    p.searching = true;
    p.query = "UTC-3";
    p.refilter();
    const selected = p.update("enter").?;
    try t.expectEqualStrings("Etc/GMT+3", p.items[selected].key);
    try h.expectContains(p.items[selected].hint, "signs are reversed");
}

test "other Wi-Fi backend" {
    try t.expectEqualStrings("wpa_supplicant", net.otherWifiBackend("iwd"));
    try t.expectEqualStrings("iwd", net.otherWifiBackend("wpa_supplicant"));
    // Unknown reads as "not wpa_supplicant", so the fallback is wpa_supplicant.
    try t.expectEqualStrings("wpa_supplicant", net.otherWifiBackend(""));
}

test "active Wi-Fi backend" {
    const e = h.Env.init();
    defer e.deinit();
    app.paths.wifi_conf = app.join(&.{ e.dir, "/wifi-backend.conf" });
    try t.expectEqualStrings("iwd", net.activeWifiBackend());
    const cases = [_]h.KV{
        .{ "[device]\nwifi.backend=iwd\n", "iwd" },
        .{ "[device]\n  wifi.backend = wpa_supplicant\n", "wpa_supplicant" },
    };
    for (cases) |c| {
        try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = app.paths.wifi_conf, .data = c[0] });
        try t.expectEqualStrings(c[1], net.activeWifiBackend());
    }
}

// Captured from a real msdos/MBR data disk: an NTFS volume, an unformatted
// partition and trailing free space.
const lsblk_second_disk_mbr =
    \\NAME="/dev/loop1" TYPE="loop" SIZE="3221225472" FSTYPE="" PARTTYPE="" PARTLABEL=""
    \\NAME="/dev/loop1p1" TYPE="part" SIZE="1048576000" FSTYPE="ntfs" PARTTYPE="0x7" PARTLABEL=""
    \\NAME="/dev/loop1p2" TYPE="part" SIZE="524288000" FSTYPE="" PARTTYPE="0x83" PARTLABEL=""
;

test "second disk lists NTFS and unformatted partitions" {
    const e = h.Env.init();
    defer e.deinit();
    const p = disks.parseDiskParts(lsblk_second_disk_mbr);
    try t.expectEqual(2, p.parts.len);
    try t.expect(p.windows);
    try t.expectEqualStrings("Windows (NTFS)", p.parts[0].dev);
    try t.expectEqualStrings("partition", p.parts[1].dev);
    try t.expectEqualStrings("", p.parts[1].fs);
}
