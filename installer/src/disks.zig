// disks.zig: disk probes (lsblk, blkid, blockdev) and where the backend is.
// Strings and lists returned here live in the permanent arena; the target list
// hides the live medium (liveDisk).
const std = @import("std");
const app = @import("app.zig");
const ui = @import("ui.zig");
const i18n = @import("i18n.zig");
const Item = @import("picker.zig").Item;
const strings = @import("strings.zig");
const target = @import("target.zig");

const eql = std.mem.eql;
const endsWith = std.mem.endsWith;
const contains = strings.contains;
const fields = strings.fields;
const lines = strings.lines;
const lower = strings.lower;
const parseI64 = strings.parseI64;
const parseInt = strings.parseInt;
const trim = strings.trim;
const upper = strings.upper;

// ───────────────────────── disks ─────────────────────────

pub const Pair = struct { key: []const u8, value: []const u8 };

/// One `lsblk -P` line.
pub const Row = struct {
    pairs: []const Pair,

    pub fn get(r: Row, key: []const u8) []const u8 {
        var v: []const u8 = "";
        for (r.pairs) |p| if (eql(u8, p.key, key)) {
            v = p.value;
        };
        return v;
    }
};

fn parseRow(line: []const u8) Row {
    var pairs: std.ArrayList(Pair) = .empty;
    for (splitPairs(line)) |tok| {
        const i = std.mem.indexOfScalar(u8, tok, '=') orelse continue;
        const v = unescapeLsblk(std.mem.trim(u8, tok[i + 1 ..], "\""));
        app.append(Pair, &pairs, .{ .key = tok[0..i], .value = v });
    }
    return .{ .pairs = pairs.items };
}

/// Parses `lsblk -P` key="value" lines.
pub fn lsblkPairs(columns: []const u8) []const Row {
    const out = app.run(&.{ "lsblk", "-dpno", columns, "-P" }) orelse return &.{};
    var rows: std.ArrayList(Row) = .empty;
    var it = lines(out);
    while (it.next()) |l| {
        const line = trim(l);
        if (line.len > 0) app.append(Row, &rows, parseRow(line));
    }
    return rows.items;
}

/// Splits a `lsblk -P` line into KEY="value" tokens (values may hold spaces).
pub fn splitPairs(line: []const u8) []const []const u8 {
    var toks: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    var quoted = false;
    for (line, 0..) |c, i| {
        if (c == '"') {
            quoted = !quoted;
        } else if (c == ' ' and !quoted) {
            if (i > start) app.append([]const u8, &toks, line[start..i]);
            start = i + 1;
        }
    }
    if (line.len > start) app.append([]const u8, &toks, line[start..]);
    return toks.items;
}

/// Decodes the \xNN escapes `lsblk -P` emits for spaces and other special bytes
/// in values (PARTLABEL="Windows\x20Data").
pub fn unescapeLsblk(s: []const u8) []const u8 {
    if (!contains(s, "\\x")) return app.keep(s);
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\\' and i + 3 < s.len and s[i + 1] == 'x') {
            const hi = std.fmt.charToDigit(s[i + 2], 16);
            const lo = std.fmt.charToDigit(s[i + 3], 16);
            if (hi) |h| {
                if (lo) |l| {
                    app.append(u8, &out, h * 16 + l);
                    i += 3;
                    continue;
                } else |_| {}
            } else |_| {}
        }
        app.append(u8, &out, s[i]);
    }
    return out.items;
}

/// The first word of s, so a multi-line reply collapses to one value.
fn firstField(s: []const u8) []const u8 {
    const f = fields(s);
    return if (f.len > 0) f[0] else "";
}

/// The whole disk backing the live boot medium, so sysDisks can hide it (never
/// offer to erase the stick we booted from). "" off the live medium.
pub fn liveDisk() []const u8 {
    if (!app.exists(app.paths.live_mount)) return "";
    var src = app.run(&.{ "findmnt", "-nro", "SOURCE", app.paths.live_mount }) orelse return "";
    src = firstField(src);
    if (src.len == 0) return "";
    if (app.run(&.{ "lsblk", "-no", "PKNAME", src })) |out| {
        const pk = firstField(out);
        if (pk.len > 0) return app.join(&.{ "/dev/", pk }); // PKNAME is a bare kernel name
    }
    // No partition parent: a layered boot medium (Ventoy maps the ISO through a
    // device-mapper node, some tools use a loop). Walk the inverse device tree
    // to the disk it is built on.
    if (app.run(&.{ "lsblk", "-snpo", "NAME,TYPE", src })) |tree| {
        const d = bottomDisk(tree);
        if (d.len > 0) return d;
    }
    return src; // no resolvable parent: treat the source as the whole disk
}

/// The deepest TYPE=disk device in `lsblk -s` output, "" when none is listed.
pub fn bottomDisk(tree: []const u8) []const u8 {
    var disk: []const u8 = "";
    var it = lines(tree);
    while (it.next()) |line| {
        const f = fields(line);
        if (f.len >= 2 and eql(u8, f[1], "disk")) disk = f[0];
    }
    return disk;
}

/// Whether a whole-disk device must be hidden from the picker: zero-size and
/// pseudo devices, optical drives, eMMC boot areas and the live medium.
pub fn excludeDisk(name: []const u8, size: []const u8, live: []const u8) bool {
    if (name.len == 0 or size.len == 0 or eql(u8, size, "0B")) return true;
    for ([_][]const u8{ "zram", "/dev/sr", "/dev/nbd", "loop" }) |frag| {
        if (contains(name, frag)) return true;
    }
    if (contains(name, "mmcblk") and
        (endsWith(u8, name, "boot0") or endsWith(u8, name, "boot1") or endsWith(u8, name, "rpmb"))) return true;
    return live.len > 0 and eql(u8, name, live);
}

/// Installable whole disks.
pub fn sysDisks() []const Item {
    const rows = lsblkPairs("NAME,SIZE,MODEL,TRAN,ROTA,TYPE");
    const live = liveDisk();
    var items: std.ArrayList(Item) = .empty;
    for (rows) |r| {
        const name = r.get("NAME");
        if (!eql(u8, r.get("TYPE"), "disk") or excludeDisk(name, r.get("SIZE"), live)) continue;
        const kind = if (eql(u8, r.get("ROTA"), "1")) "HDD" else "SSD";
        const tran = upper(r.get("TRAN"));
        const model = trim(r.get("MODEL"));
        // Lead with what is on the disk so it survives truncation.
        const sum = diskSummary(sysDiskLayout(name));
        const hint = trim(app.print("{s} · {s} · {s} · {s} {s}", .{ sum, ui.humanSize(sysDiskBytes(name)), model, tran, kind }));
        app.append(Item, &items, .{ .key = name, .label = name, .hint = hint });
    }
    return items.items;
}

/// Explains an empty disk list. Intel VMD (RST) hides NVMe drives from a kernel
/// without the vmd module, so there the fix is a firmware setting.
pub fn diskHint() []const u8 {
    if (hasVMD()) {
        return i18n.t("No disks found. This machine has Intel VMD (RST) enabled -- enable AHCI / disable VMD (Intel RST) in BIOS setup, then reboot the installer. Dual-boot note: Windows installed under RST will not boot after switching.");
    }
    return i18n.t("No disks found. Check that a drive is connected and detected in firmware, then reboot the installer.");
}

fn hasVMD() bool {
    const out = app.run(&.{ "sh", "-c", "lspci -nn" }) orelse return false;
    var it = lines(out);
    while (it.next()) |l| {
        if (contains(l, "Volume Management Device") and (contains(l, "8086") or contains(lower(l), "intel"))) return true;
    }
    return false;
}

/// A device's exact size in bytes, 0 when unknown.
pub fn sysDiskBytes(dev: []const u8) i64 {
    const out = app.run(&.{ "blockdev", "--getsize64", dev }) orelse return 0;
    return parseI64(trim(out));
}

/// A device's size in whole GiB (for the layout math).
pub fn sysDiskSize(dev: []const u8) i64 {
    return @divTrunc(sysDiskBytes(dev), 1024 * 1024 * 1024);
}

/// A partition, as probed or as planned.
pub const Part = struct {
    dev: []const u8 = "",
    size: i64 = 0, // GiB
    fs: []const u8 = "",
    mount: []const u8 = "",
    flags: []const u8 = "",
    status: []const u8 = "", // keep | new | free
    used: i64 = 0, // GiB in use (content-map shading); 0 = no shading
    path: []const u8 = "", // device node, e.g. /dev/sda2 (custom partition)
    bytes: i64 = 0, // exact size (custom partition)
    ptype: []const u8 = "", // GPT type GUID or MBR type code
    raw_fs: []const u8 = "", // filesystem as probed ("" = unformatted)
};

/// A disk's partitions and partition table.
pub const DiskLayout = struct {
    parts: []const Part = &.{},
    windows: bool = false,
    gpt: bool = false,
};

pub fn sysDiskLayout(disk: []const u8) DiskLayout {
    var dl: DiskLayout = .{};
    if (app.run(&.{ "blkid", "-o", "value", "-s", "PTTYPE", disk })) |pt| {
        dl.gpt = eql(u8, trim(pt), "gpt");
    }
    if (app.run(&.{ "lsblk", "-pnbo", "NAME,TYPE,SIZE,FSTYPE,PARTTYPE,PARTLABEL", "-P", disk })) |out| {
        const p = parseDiskParts(out);
        dl.parts = p.parts;
        dl.windows = p.windows;
    }
    return dl;
}

pub const DiskParts = struct { parts: []const Part, windows: bool };

/// Parses `lsblk -pnbo NAME,TYPE,SIZE,FSTYPE,PARTTYPE,PARTLABEL -P`. Every
/// `part` row is listed whatever its table type or filesystem, so an MBR disk or
/// an unformatted partition never reads as blank.
pub fn parseDiskParts(out: []const u8) DiskParts {
    var parts: std.ArrayList(Part) = .empty;
    var windows = false;
    var it = lines(out);
    while (it.next()) |l| {
        const line = trim(l);
        if (line.len == 0) continue;
        const r = parseRow(line);
        if (!eql(u8, r.get("TYPE"), "part")) continue;
        const bytes = parseI64(r.get("SIZE"));
        const fs = lower(r.get("FSTYPE"));
        var p: Part = .{
            .size = @divTrunc(bytes + (1 << 29), 1 << 30), // nearest GiB
            .fs = fs,
            .mount = "-",
            .flags = "-",
            .status = "keep",
            .path = app.keep(r.get("NAME")),
            .bytes = bytes,
            .ptype = lower(r.get("PARTTYPE")),
            .raw_fs = fs,
        };
        if (std.ascii.eqlIgnoreCase(r.get("PARTTYPE"), target.esp_type_guid)) {
            p.dev = "EFI System";
            p.fs = "fat32";
            p.flags = "esp";
        } else if (eql(u8, fs, "ntfs")) {
            p.dev = winLabel(r.get("PARTLABEL"));
            p.mount = "Windows";
            windows = true;
        } else {
            p.dev = partLabel(r.get("PARTLABEL"), fs);
        }
        app.append(Part, &parts, p);
    }
    return .{ .parts = parts.items, .windows = windows };
}

fn winLabel(label: []const u8) []const u8 {
    const l = trim(label);
    if (l.len > 0) return app.print("Windows ({s})", .{l});
    return "Windows (NTFS)";
}

fn partLabel(label: []const u8, fs: []const u8) []const u8 {
    const l = trim(label);
    if (l.len > 0) return app.keep(l);
    if (fs.len > 0) return upper(fs);
    return i18n.t("partition");
}

// ───────────────────────── the backend ─────────────────────────

/// The backend's path in a source checkout.
pub const default_backend = "backend/void-install-backend";

/// VOID_BACKEND, else the checkout's backend (from the current directory), else
/// void-install-backend on PATH.
pub fn backendPath() []const u8 {
    const p = app.getenv("VOID_BACKEND");
    if (p.len > 0) return p;
    if (app.exists(default_backend)) return default_backend;
    return "void-install-backend";
}

pub fn diskSummary(dl: DiskLayout) []const u8 {
    if (dl.parts.len == 0) return i18n.t("empty");
    const head = diskPrimary(dl);
    const more = dl.parts.len - 1;
    if (more > 0) return app.print("{s} + {d} more", .{ head, more });
    return head;
}

/// The headline occupant: Windows when present, otherwise the biggest
/// partition's label.
fn diskPrimary(dl: DiskLayout) []const u8 {
    if (dl.windows) return "Windows";
    var big = dl.parts[0];
    for (dl.parts[1..]) |p| if (p.size > big.size) {
        big = p;
    };
    return big.dev;
}
