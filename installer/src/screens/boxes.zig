// boxes.zig: the Boxes step: which container image the boxes tool uses.
//
//   default  the image built for this system (ghcr.io/itsgjohn/podman-image);
//            the ISO carries it, so it is ready offline
//   own      an image the user names; pulled during the install when online,
//            else by boxes the first time it is used
//   none     boxes is installed with no image set; the user sets one later in
//            /etc/boxes/boxes.conf
//
// The backend writes the choice into /etc/boxes/boxes.conf
// (backend/hooks/65-boxes.sh). The picks are "boxes" (the mode) and
// "boxes-image" (the image name, for own).
const std = @import("std");
const app = @import("../app.zig");
const ui = @import("../ui.zig");
const i18n = @import("../i18n.zig");
const model = @import("../model.zig");
const update = @import("../update.zig");
const views = @import("../views.zig");
const common = @import("common.zig");
const Model = model.Model;
const Cmd = update.Cmd;

const eql = std.mem.eql;
const isAny = common.isAny;
const keyHint = views.keyHint;

pub const icon = "\u{f1b2}";

pub const mode_default = "default";
pub const mode_own = "own";
pub const mode_none = "none";

/// The pick that holds the image name of the own mode.
pub const image_pick = "boxes-image";

/// The modes in the order the card lists them (keys 1, 2, 3).
const modes = [_][]const u8{ mode_default, mode_own, mode_none };

pub const State = struct {
    /// 0: choosing the mode; 1: typing the image name.
    stage: u8 = 0,
    sel: usize = 0,
    input: []const u8 = "",
    err: []const u8 = "", // why enter was refused
};

/// The chosen mode: default until the step has been passed.
pub fn mode(m: *const Model) []const u8 {
    const v = m.picks.get(model.pickKey(.boxes));
    for (modes) |md| if (eql(u8, v, md)) return md;
    return mode_default;
}

/// The image name of the own mode, "" for the others.
pub fn image(m: *const Model) []const u8 {
    if (!eql(u8, mode(m), mode_own)) return "";
    return std.mem.trim(u8, m.picks.get(image_pick), " ");
}

/// Why v is not a usable image name, "" when it is. Mirrors check_image in
/// backend/lib.sh: the name is written into /etc/boxes/boxes.conf.
pub fn invalid(v: []const u8) []const u8 {
    if (v.len == 0) return i18n.t("type an image name");
    if (v.len > 255) return i18n.t("too long");
    if (v[0] == '-' or v[0] == '.' or v[0] == '/' or v[0] == ':') return i18n.t("start with a letter or digit");
    for (v) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "._/:@-", c) == null) return i18n.t("letters, digits and . _ / : @ - only");
    }
    return "";
}

fn indexOf(md: []const u8) usize {
    for (modes, 0..) |x, i| if (eql(u8, x, md)) return i;
    return 0;
}

/// Entering the step shows what was chosen before.
pub fn load(m: *Model) void {
    m.screens.boxes = .{ .sel = indexOf(mode(m)), .input = std.mem.trim(u8, m.picks.get(image_pick), " ") };
}

/// Typing the image name.
pub fn typing(m: *const Model) bool {
    return m.screens.boxes.stage > 0;
}

fn commit(m: *Model, md: []const u8, img: []const u8) void {
    m.picks.put(model.pickKey(.boxes), md);
    m.picks.put(image_pick, img);
    m.advance();
}

pub fn key(m: *Model, k: []const u8) Cmd {
    const st = &m.screens.boxes;
    if (st.stage == 0) {
        if (eql(u8, k, "esc")) {
            m.back();
        } else if (isAny(k, &.{ "down", "j", "tab" })) {
            st.sel = (st.sel + 1) % modes.len;
        } else if (isAny(k, &.{ "up", "k" })) {
            st.sel = (st.sel + modes.len - 1) % modes.len;
        } else if (k.len == 1 and k[0] >= '1' and k[0] < '1' + modes.len) {
            st.sel = k[0] - '1';
        } else if (eql(u8, k, "enter")) {
            const md = modes[st.sel];
            if (eql(u8, md, mode_own)) {
                st.stage = 1;
                st.err = "";
            } else {
                // The image name typed before is kept for a later own.
                commit(m, md, st.input);
            }
        }
        return .none;
    }

    if (eql(u8, k, "esc")) {
        st.stage = 0;
        st.err = "";
    } else if (eql(u8, k, "enter")) {
        const v = std.mem.trim(u8, st.input, " ");
        const err = invalid(v);
        if (err.len > 0) {
            st.err = err;
            return .none;
        }
        st.err = "";
        st.stage = 0;
        commit(m, mode_own, v);
    } else {
        st.err = "";
        m.editInput(k, &st.input);
    }
    return .none;
}

fn choice(on: bool, title: []const u8, hint: []const u8) []const u8 {
    const marker = if (on) "▸ " else "  ";
    const styled = if (on) ui.bold(ui.c_brand, title) else ui.fg(ui.c_text, title);
    return ui.cat(&.{ marker, styled, "\n", ui.fg(ui.c_sub, ui.cat(&.{ "    ", hint })) });
}

pub fn body(m: *const Model, inner: i64) []const u8 {
    const st = m.screens.boxes;
    var c: ui.Buf = .{};
    c.add(&.{common.descLines(m.cur().desc, inner)});
    if (st.stage > 0) {
        c.add(&.{ i18n.t("Image name, for example ghcr.io/you/image:latest"), "\n", views.inputBox(st.input, "", false), "\n" });
        if (st.err.len > 0) {
            c.add(&.{ common.warning(st.err), "\n" });
        } else if (m.net_online) {
            c.add(&.{ ui.fg(ui.c_dim, i18n.t("It is downloaded during the install.")), "\n" });
        } else {
            c.add(&.{ ui.fg(ui.c_yell, i18n.t("Not connected: boxes downloads it the first time you use it.")), "\n" });
        }
        c.add(&.{ ui.fg(ui.c_dim, i18n.t("enter to accept · esc back to the choices")), "\n" });
        return c.str();
    }
    c.add(&.{
        choice(st.sel == 0, i18n.t("Default image — recommended"), i18n.t("Built for this system and ready offline.")),
        "\n\n",
        choice(st.sel == 1, i18n.t("My own image"), i18n.t("Type the name of an image from a registry.")),
        "\n\n",
        choice(st.sel == 2, i18n.t("None"), i18n.t("Boxes is installed with no image; set one later.")),
        "\n\n",
        ui.fg(ui.c_dim, i18n.t("↑/↓ or 1/2/3 chooses · enter continues · esc back")),
        "\n",
    });
    return c.str();
}

pub fn hints(m: *const Model) []const []const u8 {
    if (m.screens.boxes.stage > 0) {
        return ui.fa.dupe([]const u8, &.{ keyHint("type", i18n.t("edit")), keyHint("enter", i18n.t("accept")), keyHint("esc", i18n.t("back")) }) catch app.oom();
    }
    return common.accountHints(m);
}

/// The value beside the done step on the rail.
pub fn railValue(m: *const Model) []const u8 {
    return reviewLabel(m);
}

/// Review's and the rail's wording of the choice.
pub fn reviewLabel(m: *const Model) []const u8 {
    const md = mode(m);
    if (eql(u8, md, mode_own)) return image(m);
    if (eql(u8, md, mode_none)) return i18n.t("none (no image)");
    return i18n.t("default image");
}
