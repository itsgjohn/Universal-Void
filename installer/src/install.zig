// install.zig: the handoff to the install backend: its stages, its output and
// the failure log. The environment it gets is the Install plan's (plan.zig);
// starting and streaming the backend is the event loop's job.
const std = @import("std");
const app = @import("app.zig");

const eql = std.mem.eql;

/// The backend's @@STEP ids, in hook order. step_labels names the same stages.
pub const stages = [_][]const u8{
    "preflight", "partition", "filesystems", "mount",      "install-packages",
    "configure", "boxes",     "accounts",    "bootloader", "finish",
};

pub const step_labels = [stages.len][]const u8{
    "Checking the system",                 "Partitioning the disk",
    "Creating filesystems and subvolumes", "Mounting the target",
    "Installing packages",                 "Configuring the system",
    "Setting up boxes",                    "Creating accounts",
    "Installing the bootloader",           "Finishing up",
};

/// The install row of a backend @@STEP id.
pub fn stepIndex(id: []const u8) ?usize {
    for (stages, 0..) |s, i| if (eql(u8, s, id)) return i;
    return null;
}

/// The length of an ANSI CSI escape at the start of s, or 0.
fn csiLen(s: []const u8) usize {
    if (s.len < 2 or s[0] != 0x1b or s[1] != '[') return 0;
    var i: usize = 2;
    while (i < s.len and (std.ascii.isDigit(s[i]) or s[i] == ';' or s[i] == '?')) i += 1;
    while (i < s.len and s[i] >= ' ' and s[i] <= '/') i += 1;
    if (i < s.len and s[i] >= '@' and s[i] <= '~') return i + 1;
    return 0;
}

/// Flattens a child's terminal output into a plain string: only the last segment
/// a carriage-return progress bar left, no ANSI escapes, no control bytes.
pub fn sanitizeLine(line: []const u8) []const u8 {
    const s = if (std.mem.lastIndexOfScalar(u8, line, '\r')) |i| line[i + 1 ..] else line;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        const n = csiLen(s[i..]);
        if (n > 0) {
            i += n;
            continue;
        }
        const c = s[i];
        if (c == '\t' or (c >= 0x20 and c != 0x7f)) app.append(u8, &out, c);
        i += 1;
    }
    return out.items;
}
