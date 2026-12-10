// attempt.zig: the lifecycle of one install run. It owns the step the backend
// reached, the captured output (and the log file written on failure), the
// progress bar's spring, the double ctrl+c abort window, and the two facts the
// Install plan's wipe rule reads: `retried` and `partitioned`. stream.zig stays
// the parser of @@STEP/@@DONE; update.zig feeds its messages in here. The
// Attempt knows nothing of screens or the Model, so tests drive it directly.
const std = @import("std");
const app = @import("app.zig");
const i18n = @import("i18n.zig");
const install = @import("install.zig");
const spring = @import("spring.zig");
const ui = @import("ui.zig");

/// The install-state ctrl+c: one press arms, a second one within this window
/// kills the backend.
pub const abort_window_ms = 3000;

pub const Attempt = struct {
    /// Index of the running stage in install.stages (stages.len when done).
    at: i64 = 0,
    log: std.ArrayList([]const u8) = .empty,
    prog_spr: spring.Spring = undefined,
    progress: f64 = 0,
    prog_vel: f64 = 0,
    abort_armed: bool = false,
    abort_at_ms: i64 = 0,
    /// Set by retry(): the next run may clean up its debris.
    retried: bool = false,
    /// Set once the backend reports partitioning: the disk holds our partitions.
    partitioned: bool = false,

    /// A fresh run: the step, log and bar restart. retried/partitioned stay,
    /// they describe the disk across runs.
    pub fn start(self: *Attempt) void {
        self.at = 0;
        self.log = .empty;
        self.progress = 0;
        self.prog_vel = 0;
    }

    /// The backend reached stage `i` (an index into install.stages).
    pub fn step(self: *Attempt, i: usize) void {
        self.at = @intCast(i);
        // Preflight only checks; the disk is touched from the partition stage on.
        if (i >= install.stepIndex("partition").?) self.partitioned = true;
    }

    pub fn line(self: *Attempt, l: []const u8) void {
        app.append([]const u8, &self.log, l);
    }

    /// The backend finished successfully.
    pub fn finish(self: *Attempt) void {
        self.at = install.stages.len;
        self.progress = 1;
    }

    /// The label of the stage that was running (for the failure screen).
    pub fn failedStep(self: *const Attempt) []const u8 {
        const last: i64 = install.stages.len - 1;
        return i18n.t(install.step_labels[@intCast(ui.clamp(self.at, 0, last))]);
    }

    /// Writes the captured output to the install log and returns the path it
    /// landed in (the TMPDIR fallback if the real one is unwritable).
    pub fn writeLog(self: *const Attempt) []const u8 {
        var path: []const u8 = app.paths.install_log;
        var b: std.ArrayList(u8) = .empty;
        for (self.log.items) |l| {
            b.appendSlice(app.arena, l) catch app.oom();
            app.append(u8, &b, '\n');
        }
        write(path, b.items) catch {
            var tmp = app.getenv("TMPDIR");
            if (tmp.len == 0) tmp = "/tmp";
            const dir = app.join(&.{ tmp, "/void-install" });
            std.Io.Dir.cwd().createDirPath(app.io, dir) catch {};
            path = app.join(&.{ dir, "/install.log" });
            write(path, b.items) catch {};
        };
        return path;
    }

    /// The failed screen's "r": the next run may clean up its debris.
    pub fn retry(self: *Attempt) void {
        self.abort_armed = false;
        self.retried = true;
    }

    /// A ctrl+c during the run. A single press would kill the backend
    /// mid-write and leave a half-written disk, so true (abort) only comes on
    /// a second press within the window.
    pub fn pressAbort(self: *Attempt, now: i64) bool {
        if (self.abortPending(now)) return true;
        self.abort_armed = true;
        self.abort_at_ms = now;
        return false;
    }

    /// Whether the footer should show the "press ctrl+c again" warning.
    pub fn abortPending(self: *const Attempt, now: i64) bool {
        return self.abort_armed and now - self.abort_at_ms <= abort_window_ms;
    }

    /// One frame of the progress bar easing toward the current stage.
    pub fn animate(self: *Attempt) void {
        const total: f64 = @floatFromInt(install.stages.len);
        const s = self.prog_spr.update(self.progress, self.prog_vel, @as(f64, @floatFromInt(self.at)) / total);
        self.progress = s.pos;
        self.prog_vel = s.vel;
    }
};

fn write(path: []const u8, data: []const u8) !void {
    try std.Io.Dir.cwd().writeFile(app.io, .{
        .sub_path = path,
        .data = data,
        .flags = .{ .permissions = .fromMode(0o600) },
    });
}
