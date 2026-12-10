// attempt_test.zig: drives one install Attempt through start, step, fail, retry
// and abort without the event loop.
const std = @import("std");
const t = std.testing;
const app = @import("app.zig");
const attempt = @import("attempt.zig");
const install = @import("install.zig");
const spring = @import("spring.zig");
const h = @import("testing.zig");

fn fresh() attempt.Attempt {
    return .{ .prog_spr = spring.Spring.init(spring.fps(30), 6.0, 0.7) };
}

test "a run walks the stages and records what the backend printed" {
    const e = h.Env.init();
    defer e.deinit();
    var a = fresh();
    a.start();
    a.line("one");
    a.step(0);
    try t.expectEqual(@as(i64, 0), a.at);
    try t.expect(!a.partitioned); // preflight only checks
    a.step(install.stepIndex("partition").?);
    try t.expect(a.partitioned);
    a.line("two");
    try t.expectEqual(@as(usize, 2), a.log.items.len);
    a.finish();
    try t.expectEqual(@as(i64, install.stages.len), a.at);
    try t.expectEqual(@as(f64, 1), a.progress);
}

test "the progress bar eases toward the current stage" {
    const e = h.Env.init();
    defer e.deinit();
    var a = fresh();
    a.start();
    a.step(4);
    for (0..300) |_| a.animate();
    const want = 4.0 / @as(f64, install.stages.len);
    try t.expectApproxEqAbs(want, a.progress, 0.01);
}

test "a failure names the stage and writes the log" {
    const e = h.Env.init();
    defer e.deinit();
    app.paths.install_log = app.join(&.{ e.dir, "/install.log" });
    var a = fresh();
    a.start();
    a.step(1);
    a.line("boom");
    try t.expectEqualStrings("Partitioning the disk", a.failedStep());
    const path = a.writeLog();
    try t.expectEqualStrings(app.paths.install_log, path);
    const got = try std.Io.Dir.cwd().readFileAlloc(app.io, path, app.arena, .limited(1024));
    try t.expectEqualStrings("boom\n", got);
}

test "a retry keeps the facts about the disk and restarts the run" {
    const e = h.Env.init();
    defer e.deinit();
    var a = fresh();
    a.start();
    a.step(install.stepIndex("mount").?);
    a.line("x");
    a.abort_armed = true;
    a.retry();
    try t.expect(a.retried);
    try t.expect(!a.abort_armed);
    a.start();
    try t.expectEqual(@as(i64, 0), a.at);
    try t.expectEqual(@as(usize, 0), a.log.items.len);
    try t.expect(a.retried and a.partitioned);
}

test "abort needs a second ctrl+c inside the window" {
    var a = fresh();
    try t.expect(!a.pressAbort(1000));
    try t.expect(a.abortPending(1000 + attempt.abort_window_ms));
    try t.expect(!a.abortPending(1001 + attempt.abort_window_ms));
    // A late second press only re-arms.
    try t.expect(!a.pressAbort(1001 + attempt.abort_window_ms));
    try t.expect(a.pressAbort(2000 + attempt.abort_window_ms));
}
