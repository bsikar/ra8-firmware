//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the on-screen-keyboard leaf widget declared in
//! `fw_widget_keyboard`: `fw_widget_keyboard_vtable` and
//! `fw_widget_keyboard_init`.
//!
//! The keyboard draws a key grid and routes a tap into it, but it never links
//! `fw_keyboard`: the layout engine arrives through the injected
//! `fw_widget_keyboard_ops_t` seam (`count` / `key_info` / `hit` / `apply`),
//! exactly as pixels arrive through `fw_widget_paint_t`. So this file owns
//! only two decisions: what one key looks like, and what a tap does.
//!
//! Like every leaf so far it routes to key *indices*, not to child widgets:
//! the widget tree's child-array shape is still the container's problem.

const std = @import("std");
pub const types = @import("widget_abi_types.zig");
const paint_ops = @import("paint_ops.zig");
const text_field_abi = @import("widget_text_field.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Draw backend of the published ABI (`fw_widget_paint_t`).
pub const Paint = types.Paint;
/// Widget instance of the published ABI (`fw_widget_t`).
pub const Widget = types.Widget;
/// Behaviour table of the published ABI (`fw_widget_vtable_t`).
pub const Vtable = types.Vtable;
/// One input event of the published ABI (`fw_widget_event_t`).
pub const Event = types.Event;
/// E-ink-style refresh hint of the published ABI (`fw_widget_refresh_t`).
pub const Refresh = types.Refresh;
/// The `ra8_err_t` values this membrane answers with.
pub const err = types.err;
pub const KeyAction = types.KeyAction;
pub const text_field = text_field_abi;

/// Key indices the seam can answer with.
pub const key = struct {
    /// `k_ra8_widget_key_no_hit`: the tap landed on a gap or off the grid.
    pub const no_hit: u8 = 255;
    /// `glyph == 0`: this key carries a label, not a character.
    pub const no_glyph: u8 = 0;
};

/// Fixed geometry of a key's own text: centred, with no inset of its own,
/// because the key rect the seam hands back is already the text box.
pub const geometry = struct {
    pub const no_pad: i16 = 0;
};

const tag = "fw_widget_keyboard";

/// One key's drawable geometry plus glyph, filled by the seam
/// (`fw_widget_key_info_t`). `glyph` is mirrored as a byte rather than
/// `c_char` so the copy into the draw buffer stays signedness-free; the C
/// field is one `char` either way.
pub const KeyInfo = extern struct {
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    label: ?[*:0]const u8 = null,
    glyph: u8 = 0,
    pad0: u8 = 0,
    pad1: u16 = 0,
    action: KeyAction = .other,
};

/// The injected keyboard-engine seam (`fw_widget_keyboard_ops_t`). Every
/// callback is optional: an app that binds none leaves the widget inert but
/// still well-behaved, which is what the implementation nullptr checks buy.
pub const Ops = extern struct {
    user: ?*anyopaque,
    count: ?*const fn (user: ?*anyopaque) u8,
    key_info: ?*const fn (user: ?*anyopaque, idx: u8, out: *KeyInfo) void,
    hit: ?*const fn (user: ?*anyopaque, x: i32, y: i32) u8,
    apply: ?*const fn (user: ?*anyopaque, idx: u8) bool,
};

/// Caller-owned keyboard descriptor (`fw_widget_keyboard_t`).
pub const Keyboard = extern struct {
    paint: ?*const Paint,
    ops: ?*const Ops,
    on_commit: ?*const fn (w: *Widget) void,
    bg: u32,
    key_face: u32,
    key_border: u32,
    key_fg: u32,
    border_w: i16,
    reserved: u16,
    focused_field: ?*Widget = null,
    damage: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
};

/// Draw one key: its bordered face, then its centred glyph or label.
///
/// A character key wins over a label, matching the implementation precedence, and a key
/// with neither draws just its face.
fn drawKey(kbd: *const Keyboard, backend: *const Paint, info: *const KeyInfo) void {
    paint_ops.fillBox(backend, info.rect, kbd.key_face, kbd.key_border, kbd.border_w);

    if (!paint_ops.hasText(backend)) return;

    var glyph_buf: [1:0]u8 = .{key.no_glyph};
    var text: [*:0]const u8 = undefined;
    if (info.glyph != key.no_glyph) {
        glyph_buf[0] = info.glyph;
        text = &glyph_buf;
    } else {
        text = info.label orelse return;
    }

    paint_ops.drawTextInRect(backend, info.rect, text, geometry.no_pad, .center, .sans, .regular, .size_3, kbd.key_fg, kbd.key_face);
}

/// Fill the keyboard band, then paint every key the seam reports.
fn render(w: *Widget) void {
    const kbd: *const Keyboard = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = kbd.paint orelse return;

    paint_ops.fillBox(backend, w.rect, kbd.bg, kbd.bg, geometry.no_pad);

    const kbd_ops = kbd.ops orelse return;
    const count = kbd_ops.count orelse return;
    const key_info = kbd_ops.key_info orelse return;

    const n = count(kbd_ops.user);
    for (0..n) |i| {
        var info = KeyInfo{};
        key_info(kbd_ops.user, @intCast(i), &info);
        drawKey(kbd, backend, &info);
    }
}

/// Map a touch to a key, apply it, and fire the commit edge.
///
/// The keyboard owns its whole band, so every touch is consumed even when it
/// lands on a gap; a button event is declined so it can keep travelling.
fn onInput(w: *Widget, event: *const Event) bool {
    const kbd: *Keyboard = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch) return false;

    const ops = kbd.ops orelse return true;
    const hit = ops.hit orelse return true;
    const apply = ops.apply orelse return true;

    const idx = hit(ops.user, event.x, event.y);
    if (idx == key.no_hit) return true;

    if (kbd.focused_field) |field| {
        var info = KeyInfo{};
        info.action = .other;
        if (ops.key_info) |key_info| {
            key_info(ops.user, idx, &info);
            kbd.damage = info.rect;
            _ = text_field_abi.applyKey(field, info.action, info.glyph);
        }
    }
    const committed = apply(ops.user, idx);
    _ = types.fw_widget_invalidate(w, .quality);
    if (committed) {
        if (kbd.on_commit) |notify| notify(w);
    }
    return true;
}

const vtable: Vtable = .{
    .measure = null,
    .render = render,
    .on_input = onInput,
};

/// Return the one immutable vtable shared by every on-screen keyboard.
pub fn fw_widget_keyboard_vtable() *const Vtable {
    return &vtable;
}

/// Bind `w` to keyboard `kbd`: vtable, context, visible.
pub fn fw_widget_keyboard_init(w: ?*Widget, kbd: ?*Keyboard) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = kbd orelse return types.refuseNull(tag, "kbd must not be nullptr");

    widget.vt = &vtable;
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@offsetOf(KeyInfo, "rect") != 0) @compileError("fw_widget_key_info_t rect offset");
    if (@offsetOf(KeyInfo, "label") != 16) @compileError("fw_widget_key_info_t label offset");
    if (@offsetOf(KeyInfo, "glyph") != 16 + ptr) @compileError("fw_widget_key_info_t glyph offset");
    if (@offsetOf(KeyInfo, "pad0") != 17 + ptr) @compileError("fw_widget_key_info_t pad0 offset");
    if (@offsetOf(KeyInfo, "pad1") != 18 + ptr) @compileError("fw_widget_key_info_t pad1 offset");
    if (@offsetOf(KeyInfo, "action") != 20 + ptr) @compileError("fw_widget_key_info_t action offset");
    if (@alignOf(KeyInfo) != @alignOf(usize)) @compileError("fw_widget_key_info_t alignment");
    const key_info_size = ((21 + ptr + ptr - 1) / ptr) * ptr;
    if (@sizeOf(KeyInfo) != key_info_size) @compileError("fw_widget_key_info_t size");

    if (@sizeOf(Ops) != 5 * ptr) @compileError("fw_widget_keyboard_ops_t size");
    if (@offsetOf(Ops, "user") != 0) @compileError("fw_widget_keyboard_ops_t user offset");
    if (@offsetOf(Ops, "count") != ptr) @compileError("fw_widget_keyboard_ops_t count offset");
    if (@offsetOf(Ops, "key_info") != 2 * ptr) @compileError("fw_widget_keyboard_ops_t key_info offset");
    if (@offsetOf(Ops, "hit") != 3 * ptr) @compileError("fw_widget_keyboard_ops_t hit offset");
    if (@offsetOf(Ops, "apply") != 4 * ptr) @compileError("fw_widget_keyboard_ops_t apply offset");

    if (@offsetOf(Keyboard, "paint") != 0) @compileError("fw_widget_keyboard_t paint offset");
    if (@offsetOf(Keyboard, "ops") != ptr) @compileError("fw_widget_keyboard_t ops offset");
    if (@offsetOf(Keyboard, "on_commit") != 2 * ptr) @compileError("fw_widget_keyboard_t on_commit offset");
    if (@offsetOf(Keyboard, "bg") != 3 * ptr) @compileError("fw_widget_keyboard_t bg offset");
    if (@offsetOf(Keyboard, "key_face") != 3 * ptr + 4) @compileError("fw_widget_keyboard_t key_face offset");
    if (@offsetOf(Keyboard, "key_border") != 3 * ptr + 8) @compileError("fw_widget_keyboard_t key_border offset");
    if (@offsetOf(Keyboard, "key_fg") != 3 * ptr + 12) @compileError("fw_widget_keyboard_t key_fg offset");
    if (@offsetOf(Keyboard, "border_w") != 3 * ptr + 16) @compileError("fw_widget_keyboard_t border_w offset");
    if (@offsetOf(Keyboard, "reserved") != 3 * ptr + 18) @compileError("fw_widget_keyboard_t reserved offset");
    const field_ptr_offset = ((3 * ptr + 20 + ptr - 1) / ptr) * ptr;
    if (@offsetOf(Keyboard, "focused_field") != field_ptr_offset) @compileError("fw_widget_keyboard_t focused_field offset");
    if (@offsetOf(Keyboard, "damage") != field_ptr_offset + ptr) @compileError("fw_widget_keyboard_t damage offset");
    if (@alignOf(Keyboard) != @alignOf(usize)) @compileError("fw_widget_keyboard_t alignment");
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const test_fw_core = @import("fw_core");

    /// Link-time substitutes for the two C symbols the library leaves undefined:
    /// the logger and `fw_widget_invalidate` from `fw_widget`.
    var last_message: ?[*:0]const u8 = null;
    var invalidations: u32 = 0;
    var last_refresh: u8 = 0xFF;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(_: *abi.Widget, refresh: abi.Refresh) void {
        invalidations += 1;
        last_refresh = @backingInt(refresh);
    }

    const Fill = struct {
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        color: u32,
    };

    /// The drawn text is copied, not aliased: a character key's glyph buffer is a
    /// transient local in the draw helper (as it is in the C), so keeping the
    /// pointer would read a dead stack frame.
    const Draw = struct {
        text: [16]u8,
        len: usize,
        x: i32,
        y: i32,
        fg: u32,
        bg: u32,

        fn str(self: *const Draw) []const u8 {
            return self.text[0..self.len];
        }
    };

    /// Recording paint backend.
    const Recorder = struct {
        var fills_buffer: [16]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        var draws_buffer: [16]Draw = undefined;
        var draws: std.ArrayList(Draw) = .initBuffer(&draws_buffer);

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
        }

        fn drawText(
            _: ?*anyopaque,
            x: i32,
            y: i32,
            str: [*:0]const u8,
            fg: u32,
            bg: u32,
        ) void {
            var record: Draw = .{ .text = undefined, .len = 0, .x = x, .y = y, .fg = fg, .bg = bg };
            const seen = std.mem.span(str);
            record.len = @min(seen.len, record.text.len);
            @memcpy(record.text[0..record.len], seen[0..record.len]);
            draws.appendBounded(record) catch unreachable;
        }

        /// Fixed-width measurement so centring has something to halve.
        fn textSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
            out_w.* = @intCast(std.mem.span(str).len * 6);
            out_h.* = 12;
        }
    };

    /// Recording keyboard-engine seam: a flat key list the test supplies.
    const Engine = struct {
        var keys_buffer: [8]abi.KeyInfo = undefined;
        var keys: std.ArrayList(abi.KeyInfo) = .initBuffer(&keys_buffer);
        var hit_answer: u8 = abi.key.no_hit;
        var hit_calls: u32 = 0;
        var last_hit_x: i32 = 0;
        var last_hit_y: i32 = 0;
        var applied_buffer: [8]u8 = undefined;
        var applied: std.ArrayList(u8) = .initBuffer(&applied_buffer);
        var commit_answer: bool = false;
        var info_calls: u32 = 0;

        fn count(_: ?*anyopaque) u8 {
            return @intCast(keys.items.len);
        }

        fn keyInfo(_: ?*anyopaque, idx: u8, out: *abi.KeyInfo) void {
            info_calls += 1;
            out.* = keys.items[idx];
        }

        fn hit(_: ?*anyopaque, x: i32, y: i32) u8 {
            hit_calls += 1;
            last_hit_x = x;
            last_hit_y = y;
            return hit_answer;
        }

        fn apply(_: ?*anyopaque, idx: u8) bool {
            applied.appendBounded(idx) catch unreachable;
            return commit_answer;
        }
    };

    var commits: u32 = 0;
    var field_submits: u32 = 0;

    fn noteCommit(_: *abi.Widget) void {
        commits += 1;
    }

    fn noteFieldSubmit(_: *abi.Widget) void {
        field_submits += 1;
    }

    fn reset() void {
        Recorder.fills.clearRetainingCapacity();
        Recorder.draws.clearRetainingCapacity();
        Engine.keys.clearRetainingCapacity();
        Engine.hit_answer = abi.key.no_hit;
        Engine.hit_calls = 0;
        Engine.applied.clearRetainingCapacity();
        Engine.commit_answer = false;
        Engine.info_calls = 0;
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        last_refresh = 0xFF;
        commits = 0;
        field_submits = 0;
    }

    const full_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = Recorder.drawText,
        .text_size = Recorder.textSize,
    };

    const fill_only_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = null,
        .text_size = null,
    };

    const full_ops: abi.Ops = .{
        .user = null,
        .count = Engine.count,
        .key_info = Engine.keyInfo,
        .hit = Engine.hit,
        .apply = Engine.apply,
    };

    const bg_color: u32 = 0x00202020;
    const face_color: u32 = 0x00404040;
    const key_border_color: u32 = 0x00101010;
    const key_fg_color: u32 = 0x00FFFFFF;

    fn charKey(rect: abi.Rect, glyph: u8) abi.KeyInfo {
        return .{ .rect = rect, .label = null, .glyph = glyph, .pad0 = 0, .pad1 = 0, .action = .character };
    }

    fn labelKey(rect: abi.Rect, label: [*:0]const u8) abi.KeyInfo {
        return .{ .rect = rect, .label = label, .glyph = abi.key.no_glyph, .pad0 = 0, .pad1 = 0 };
    }

    fn keyboardAt(paint: ?*const abi.Paint, ops: ?*const abi.Ops) abi.Keyboard {
        return .{
            .paint = paint,
            .ops = ops,
            .on_commit = noteCommit,
            .bg = bg_color,
            .key_face = face_color,
            .key_border = key_border_color,
            .key_fg = key_fg_color,
            .border_w = 1,
            .reserved = 0,
        };
    }

    fn widgetAt(rect: abi.Rect) abi.Widget {
        return .{
            .vt = null,
            .ctx = null,
            .rect = rect,
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = false,
            .dirty = false,
        };
    }

    const band: abi.Rect = .{ .x = 0, .y = 200, .w = 240, .h = 120 };

    fn touchAt(x: i32, y: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = y };
    }

    test "the descriptor mirrors fw_widget_keyboard_t" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(0, @offsetOf(abi.Keyboard, "paint"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.Keyboard, "ops"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Keyboard, "on_commit"));
        try std.testing.expectEqual(3 * ptr + 16, @offsetOf(abi.Keyboard, "border_w"));
        try std.testing.expectEqual(3 * ptr + 18, @offsetOf(abi.Keyboard, "reserved"));
    }

    test "the key info and seam mirror their C structs" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(0, @offsetOf(abi.KeyInfo, "rect"));
        try std.testing.expectEqual(16, @offsetOf(abi.KeyInfo, "label"));
        try std.testing.expectEqual(16 + ptr, @offsetOf(abi.KeyInfo, "glyph"));
        try std.testing.expectEqual(5 * ptr, @sizeOf(abi.Ops));
        try std.testing.expectEqual(4 * ptr, @offsetOf(abi.Ops, "apply"));
    }

    test "the no-hit sentinel is the C one" {
        try std.testing.expectEqual(255, abi.key.no_hit);
        try std.testing.expectEqual(0, abi.key.no_glyph);
    }

    test "init binds the vtable, the context and visibility" {
        reset();
        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_keyboard_init(&w, &kbd));
        try std.testing.expectEqual(abi.fw_widget_keyboard_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(*anyopaque, @ptrCast(&kbd)), w.ctx.?);
        try std.testing.expect(w.visible);
    }

    test "init refuses a null widget or descriptor and leaves nothing bound" {
        reset();
        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_keyboard_init(null, &kbd));
        try std.testing.expect(last_message != null);

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_keyboard_init(&w, null));
        try std.testing.expectEqual(null, w.vt);
        try std.testing.expect(!w.visible);
    }

    test "the vtable measures nothing and is shared by every keyboard" {
        const vt = abi.fw_widget_keyboard_vtable();
        try std.testing.expectEqual(null, vt.measure);
        try std.testing.expect(vt.render != null);
        try std.testing.expect(vt.on_input != null);
        try std.testing.expectEqual(vt, abi.fw_widget_keyboard_vtable());
    }

    test "render fills the band, then one framed face per key" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 4, .y = 204, .w = 20, .h = 20 }, 'a')) catch unreachable;
        Engine.keys.appendBounded(charKey(.{ .x = 28, .y = 204, .w = 20, .h = 20 }, 'b')) catch unreachable;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        // band, then border+face for each of the two keys.
        try std.testing.expectEqual(5, Recorder.fills.items.len);
        try std.testing.expectEqual(bg_color, Recorder.fills.items[0].color);
        try std.testing.expectEqual(band.w, Recorder.fills.items[0].w);
        try std.testing.expectEqual(key_border_color, Recorder.fills.items[1].color);
        try std.testing.expectEqual(face_color, Recorder.fills.items[2].color);
        // The face is inset by border_w on every edge.
        try std.testing.expectEqual(5, Recorder.fills.items[2].x);
        try std.testing.expectEqual(18, Recorder.fills.items[2].w);
        try std.testing.expectEqual(2, Engine.info_calls);
    }

    test "a character key draws its glyph centred, a label key its label" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 0, .y = 200, .w = 24, .h = 24 }, 'q')) catch unreachable;
        Engine.keys.appendBounded(labelKey(.{ .x = 24, .y = 200, .w = 60, .h = 24 }, "space")) catch unreachable;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(2, Recorder.draws.items.len);
        try std.testing.expectEqualStrings("q", Recorder.draws.items[0].str());
        try std.testing.expectEqualStrings("space", Recorder.draws.items[1].str());
        // 24 wide, one 6px glyph: (24 - 6) / 2. Vertically (24 - 12) / 2 below the top.
        try std.testing.expectEqual(9, Recorder.draws.items[0].x);
        try std.testing.expectEqual(206, Recorder.draws.items[0].y);
        // 60 wide, five glyphs at 6px: (60 - 30) / 2 from x = 24.
        try std.testing.expectEqual(39, Recorder.draws.items[1].x);
        try std.testing.expectEqual(key_fg_color, Recorder.draws.items[0].fg);
        try std.testing.expectEqual(face_color, Recorder.draws.items[0].bg);
    }

    test "a glyph wins over a label on the same key" {
        reset();
        var both = labelKey(.{ .x = 0, .y = 200, .w = 24, .h = 24 }, "shift");
        both.glyph = 'z';
        Engine.keys.appendBounded(both) catch unreachable;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(1, Recorder.draws.items.len);
        try std.testing.expectEqualStrings("z", Recorder.draws.items[0].str());
    }

    test "a key with neither glyph nor label draws only its face" {
        reset();
        Engine.keys.appendBounded(.{
            .rect = .{ .x = 0, .y = 200, .w = 24, .h = 24 },
            .label = null,
            .glyph = abi.key.no_glyph,
            .pad0 = 0,
            .pad1 = 0,
        }) catch unreachable;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(3, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Recorder.draws.items.len);
    }

    test "a backend with no draw_text still paints the grid" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 0, .y = 200, .w = 24, .h = 24 }, 'a')) catch unreachable;

        var kbd = keyboardAt(&fill_only_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(3, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Recorder.draws.items.len);
    }

    test "render draws nothing at all without a paint backend" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 0, .y = 200, .w = 24, .h = 24 }, 'a')) catch unreachable;

        var kbd = keyboardAt(null, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(0, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Engine.info_calls);
    }

    test "an inert seam still fills the band" {
        reset();
        var no_ops = keyboardAt(&full_backend, null);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &no_ops);
        abi.fw_widget_keyboard_vtable().render.?(&w);

        try std.testing.expectEqual(1, Recorder.fills.items.len);
        try std.testing.expectEqual(bg_color, Recorder.fills.items[0].color);

        reset();
        const partial: abi.Ops = .{
            .user = null,
            .count = Engine.count,
            .key_info = null,
            .hit = Engine.hit,
            .apply = Engine.apply,
        };
        var half = keyboardAt(&full_backend, &partial);
        var w2 = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w2, &half);
        abi.fw_widget_keyboard_vtable().render.?(&w2);

        try std.testing.expectEqual(1, Recorder.fills.items.len);
    }

    test "a tap on a key applies it and invalidates for a quality refresh" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 0, .y = 200, .w = 24, .h = 24 }, 'a')) catch unreachable;
        Engine.hit_answer = 0;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event = touchAt(12, 212);
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(1, Engine.hit_calls);
        try std.testing.expectEqual(12, Engine.last_hit_x);
        try std.testing.expectEqual(212, Engine.last_hit_y);
        try std.testing.expectEqual(1, Engine.applied.items.len);
        try std.testing.expectEqual(0, Engine.applied.items[0]);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.quality), last_refresh);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(0, commits);
    }

    test "on_commit fires exactly on the commit edge" {
        reset();
        Engine.hit_answer = 3;
        Engine.commit_answer = true;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event = touchAt(1, 201);
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(3, Engine.applied.items[0]);
        try std.testing.expectEqual(1, commits);

        Engine.commit_answer = false;
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(1, commits);
        try std.testing.expectEqual(2, invalidations);
    }

    test "a commit with no callback bound is still applied" {
        reset();
        Engine.hit_answer = 1;
        Engine.commit_answer = true;

        var kbd = keyboardAt(&full_backend, &full_ops);
        kbd.on_commit = null;
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event = touchAt(1, 201);
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(1, Engine.applied.items.len);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(0, commits);
    }

    test "a tap on a gap is consumed but changes nothing" {
        reset();
        Engine.hit_answer = abi.key.no_hit;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event = touchAt(5, 205);
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(1, Engine.hit_calls);
        try std.testing.expectEqual(0, Engine.applied.items.len);
        try std.testing.expectEqual(0, invalidations);
        try std.testing.expect(!w.dirty);
    }

    test "a button event is declined so it keeps travelling" {
        reset();
        Engine.hit_answer = 0;

        var kbd = keyboardAt(&full_backend, &full_ops);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 7, .x = 0, .y = 0 };
        try std.testing.expect(!abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0, Engine.hit_calls);
        try std.testing.expectEqual(0, invalidations);
    }

    test "an inert seam consumes the touch without hitting anything" {
        reset();
        var kbd = keyboardAt(&full_backend, null);
        var w = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&w, &kbd);

        const event = touchAt(5, 205);
        try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0, Engine.hit_calls);
        try std.testing.expectEqual(0, invalidations);
    }

    test "a widget with no context declines input and renders nothing" {
        reset();
        var w = widgetAt(band);
        const event = touchAt(5, 205);
        try std.testing.expect(!abi.fw_widget_keyboard_vtable().on_input.?(&w, &event));
        abi.fw_widget_keyboard_vtable().render.?(&w);
        try std.testing.expectEqual(0, Recorder.fills.items.len);
    }

    test "keyboard keys update the focused fixed-buffer field and report bounded damage" {
        reset();
        Engine.keys.appendBounded(charKey(.{ .x = 4, .y = 204, .w = 20, .h = 20 }, 'r')) catch unreachable;
        Engine.keys.appendBounded(charKey(.{ .x = 28, .y = 204, .w = 20, .h = 20 }, 'e')) catch unreachable;
        Engine.keys.appendBounded(charKey(.{ .x = 52, .y = 204, .w = 20, .h = 20 }, 'a')) catch unreachable;
        Engine.keys.appendBounded(charKey(.{ .x = 76, .y = 204, .w = 20, .h = 20 }, 'd')) catch unreachable;
        Engine.keys.appendBounded(charKey(.{ .x = 100, .y = 204, .w = 20, .h = 20 }, 'x')) catch unreachable;
        var backspace = labelKey(.{ .x = 124, .y = 204, .w = 28, .h = 20 }, "delete");
        backspace.action = .backspace;
        Engine.keys.appendBounded(backspace) catch unreachable;
        var enter = labelKey(.{ .x = 156, .y = 204, .w = 28, .h = 20 }, "enter");
        enter.action = .enter;
        Engine.keys.appendBounded(enter) catch unreachable;

        var buffer: [5]u8 = @splat(0);
        var field = abi.text_field.TextField{
            .paint = &full_backend,
            .buffer = &buffer,
            .capacity = @intCast(buffer.len),
            .len = 0,
            .placeholder = "Search",
            .fg = 0,
            .bg = 0xffffff,
            .caret = 0,
            .pad = 8,
            .face = .sans,
            .focused = false,
            .on_submit = noteFieldSubmit,
        };
        var field_widget = widgetAt(.{ .x = 20, .y = 30, .w = 120, .h = 40 });
        try std.testing.expectEqual(abi.err.ok, abi.text_field.fw_widget_text_field_init(&field_widget, &field));
        var kbd = keyboardAt(&full_backend, &full_ops);
        kbd.focused_field = &field_widget;
        var keyboard_widget = widgetAt(band);
        _ = abi.fw_widget_keyboard_init(&keyboard_widget, &kbd);

        Engine.hit_answer = 0;
        const ignored_event = touchAt(5, 205);
        _ = abi.fw_widget_keyboard_vtable().on_input.?(&keyboard_widget, &ignored_event);
        try std.testing.expectEqual(@as(u16, 0), field.len);
        const field_tap = touchAt(30, 40);
        try std.testing.expect(abi.text_field.fw_widget_text_field_vtable().on_input.?(&field_widget, &field_tap));

        for (0..5) |index| {
            Engine.hit_answer = @intCast(index);
            const event = touchAt(5, 205);
            try std.testing.expect(abi.fw_widget_keyboard_vtable().on_input.?(&keyboard_widget, &event));
        }
        try std.testing.expectEqualStrings("read", buffer[0..4]);
        try std.testing.expectEqual(@as(u16, 4), field.len);
        try std.testing.expectEqual(field_widget.rect.x + 8, field.damage.x);
        try std.testing.expectEqual(field_widget.rect.w - 16, field.damage.w);
        try std.testing.expectEqual(Engine.keys.items[4].rect, kbd.damage);

        Engine.hit_answer = 5;
        const backspace_event = touchAt(130, 205);
        _ = abi.fw_widget_keyboard_vtable().on_input.?(&keyboard_widget, &backspace_event);
        try std.testing.expectEqualStrings("rea", buffer[0..3]);
        try std.testing.expectEqual(@as(u8, 0), buffer[3]);

        Engine.hit_answer = 6;
        Engine.commit_answer = true;
        const enter_event = touchAt(160, 205);
        _ = abi.fw_widget_keyboard_vtable().on_input.?(&keyboard_widget, &enter_event);
        try std.testing.expect(field.submitted);
        try std.testing.expectEqual(@as(u32, 1), field_submits);
    }

    test "text field guards null buffer on render and u16 overflow on applyKey" {
        var field = abi.text_field.TextField{
            .paint = null,
            .buffer = null,
            .capacity = 0,
            .len = std.math.maxInt(u16),
            .placeholder = null,
            .fg = 0,
            .bg = 0,
            .caret = 0,
            .pad = 0,
            .face = .sans,
            .focused = true,
        };
        var w = abi.Widget{
            .vt = abi.text_field.fw_widget_text_field_vtable(),
            .ctx = &field,
            .rect = .{ .x = 0, .y = 0, .w = 100, .h = 20 },
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = true,
            .dirty = false,
        };
        try std.testing.expect(!abi.text_field.applyKey(&w, .character, 'a'));
        try std.testing.expect(!abi.text_field.applyKey(&w, .backspace, 0));
    }
};
