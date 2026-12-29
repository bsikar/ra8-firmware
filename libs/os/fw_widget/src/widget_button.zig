//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the push-button leaf widget: what used to be
//! `fw_widget`. The interactive counterpart to the label -- a
//! bordered face that latches on a tap -- so unlike the label this vtable
//! carries an `on_input`. The widget tree's shared types live in
//! `widget_abi_types.zig` and the geometry in `internal/paint.zig`.
//!
//! Guard order, log lines and error codes are the C's, byte for byte.

pub const types = @import("widget_abi_types.zig");
const paint_abi = @import("widget_paint.zig");
const ops = @import("paint_ops.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Alignment selector of the published ABI (`fw_widget_align_t`).
pub const Alignment = types.Alignment;
/// Draw backend of the published ABI (`fw_widget_paint_t`).
pub const Paint = types.Paint;
/// Widget instance of the published ABI (`fw_widget_t`).
pub const Widget = types.Widget;
/// Behaviour table of the published ABI (`fw_widget_vtable_t`).
pub const Vtable = types.Vtable;
/// Input event of the published ABI (`fw_widget_event_t`).
pub const Event = types.Event;
/// Input event kind of the published ABI (`fw_widget_ev_kind_t`).
pub const EventKind = types.EventKind;
/// The `ra8_err_t` values this membrane answers with.
pub const err = types.err;

/// The C names this literal `s_tag`.
const tag = "fw_widget_button";

/// Button descriptor of the published ABI (`fw_widget_button_t`).
/// Caller-owned plain data; `presses` is observable by the app.
pub const Button = extern struct {
    paint: ?*const Paint,
    text: ?[*:0]const u8,
    on_press: ?*const fn (w: *Widget) void,
    fg: u32,
    face: u32,
    face_pressed: u32,
    border: u32,
    presses: u32,
    pad: i16,
    border_w: i16,
    alignment: Alignment,
    pressed: bool,
    reserved: u8,
    text_face: paint_abi.Face = .sans,
    text_weight: paint_abi.Weight = .regular,
    text_size: paint_abi.TextSize = .default,

    /// The face fill for the current latch state: the C's
    /// `internal_button_face`, kept a single decision.
    fn faceColor(button: *const Button) u32 {
        if (button.pressed) return button.face_pressed;
        return button.face;
    }
};

comptime {
    const ptr = @sizeOf(usize);

    if (@alignOf(Button) != @alignOf(usize)) @compileError("fw_widget_button_t alignment");
    if (@offsetOf(Button, "paint") != 0) @compileError("fw_widget_button_t paint offset");
    if (@offsetOf(Button, "text") != ptr) @compileError("fw_widget_button_t text offset");
    if (@offsetOf(Button, "on_press") != 2 * ptr) @compileError("fw_widget_button_t on_press offset");
    if (@offsetOf(Button, "fg") != 3 * ptr) @compileError("fw_widget_button_t fg offset");
    if (@offsetOf(Button, "face") != 3 * ptr + 4) @compileError("fw_widget_button_t face offset");
    if (@offsetOf(Button, "face_pressed") != 3 * ptr + 8) @compileError("fw_widget_button_t face_pressed offset");
    if (@offsetOf(Button, "border") != 3 * ptr + 12) @compileError("fw_widget_button_t border offset");
    if (@offsetOf(Button, "presses") != 3 * ptr + 16) @compileError("fw_widget_button_t presses offset");
    if (@offsetOf(Button, "pad") != 3 * ptr + 20) @compileError("fw_widget_button_t pad offset");
    if (@offsetOf(Button, "border_w") != 3 * ptr + 22) @compileError("fw_widget_button_t border_w offset");
    if (@offsetOf(Button, "alignment") != 3 * ptr + 24) @compileError("fw_widget_button_t align offset");
    if (@offsetOf(Button, "pressed") != 3 * ptr + 25) @compileError("fw_widget_button_t pressed offset");
    if (@offsetOf(Button, "reserved") != 3 * ptr + 26) @compileError("fw_widget_button_t reserved offset");
}

/// Vtable `render`: paint the bordered face for the current latch state, then
/// the label over it. The label is drawn on the face colour, not on a separate
/// background, so a pressed button's text sits on `face_pressed`.
fn renderButton(w: *Widget) void {
    const button: *const Button = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = button.paint orelse return;

    const face = button.faceColor();
    ops.fillBox(backend, w.rect, face, button.border, button.border_w);

    const text = button.text orelse return;
    ops.drawTextInRect(backend, w.rect, text, button.pad, button.alignment, button.text_face, button.text_weight, button.text_size, button.fg, face);
}

/// Vtable `on_input`: latch a touch, decline everything else.
///
/// The dispatcher has already hit-tested the touch onto this button, so the
/// latch is unconditional: flip `pressed`, bump `presses`, self-invalidate
/// with the fast hint so only this rect re-flushes, then fire `on_press`. A
/// button-kind event is declined so it keeps routing to other widgets.
fn onButtonInput(w: *Widget, event: *const Event) bool {
    const button: *Button = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch) return false;

    button.pressed = !button.pressed;
    button.presses +%= 1;
    _ = types.fw_widget_invalidate(w, .fast);

    if (button.on_press) |on_press| on_press(w);
    return true;
}

/// The single immutable vtable shared by every push button.
const button_vtable: Vtable = .{
    .measure = null,
    .render = renderButton,
    .on_input = onButtonInput,
};

/// `fw_widget_button_vtable`: the shared button vtable, in static storage.
pub fn fw_widget_button_vtable() *const Vtable {
    return &button_vtable;
}

/// `fw_widget_button_init`: bind `w` to render and latch `button`.
pub fn fw_widget_button_init(w: ?*Widget, button: ?*Button) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = button orelse return types.refuseNull(tag, "button must not be nullptr");

    widget.vt = fw_widget_button_vtable();
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const std = @import("std");
    const test_fw_core = @import("fw_core");

    /// Link-time substitutes for the two C symbols the library leaves undefined:
    /// the logger, and `fw_widget_invalidate` from `fw_widget`.
    var last_message: ?[*:0]const u8 = null;
    var invalidations: u32 = 0;
    var last_refresh: u8 = 0xFF;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(_: *abi.Widget, refresh: abi.types.Refresh) void {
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

    const Draw = struct {
        x: i32,
        y: i32,
        fg: u32,
        bg: u32,
    };

    /// Recording paint backend: every primitive appends to a module-level log.
    const Recorder = struct {
        var fills_buffer: [8]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        var draws_buffer: [8]Draw = undefined;
        var draws: std.ArrayList(Draw) = .initBuffer(&draws_buffer);

        fn reset() void {
            fills.clearRetainingCapacity();
            draws.clearRetainingCapacity();
            test_fw_core.log.on_error = observeLogError;
            last_message = null;
            abi.types.test_invalidate_observer = observeInvalidate;
            invalidations = 0;
            last_refresh = 0xFF;
            presses_seen = 0;
        }

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
        }

        fn drawText(
            _: ?*anyopaque,
            x: i32,
            y: i32,
            _: [*:0]const u8,
            fg: u32,
            bg: u32,
        ) void {
            draws.appendBounded(.{ .x = x, .y = y, .fg = fg, .bg = bg }) catch unreachable;
        }
    };

    /// Observed by the `on_press` hook so the callback order can be asserted.
    var presses_seen: u32 = 0;

    fn onPress(w: *abi.Widget) void {
        const button: *const abi.Button = @ptrCast(@alignCast(w.ctx.?));
        presses_seen = button.presses;
    }

    const full_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = Recorder.drawText,
        .text_size = null,
    };

    const fill_only_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = null,
        .text_size = null,
    };

    fn emptyWidget() abi.Widget {
        return .{
            .vt = null,
            .ctx = null,
            .rect = .{ .x = 10, .y = 20, .w = 100, .h = 40 },
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = false,
            .dirty = false,
        };
    }

    fn buttonOn(backend: *const abi.Paint, text: ?[*:0]const u8) abi.Button {
        return .{
            .paint = backend,
            .text = text,
            .on_press = null,
            .fg = 0x111111,
            .face = 0x222222,
            .face_pressed = 0x333333,
            .border = 0x444444,
            .presses = 0,
            .pad = 4,
            .border_w = 2,
            .alignment = .left,
            .pressed = false,
            .reserved = 0,
        };
    }

    fn touch() abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = 15, .y = 25 };
    }

    fn buttonEvent() abi.Event {
        return .{ .kind = .button, .reserved = 0, .button_id = 7, .x = 0, .y = 0 };
    }

    fn bind(w: *abi.Widget, button: *abi.Button) !void {
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_button_init(w, button));
    }

    test "init binds the vtable, the context and visibility" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");

        try bind(&w, &button);
        try std.testing.expectEqual(abi.fw_widget_button_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&button)), w.ctx);
        try std.testing.expect(w.visible);
        try std.testing.expectEqual(@as(?[*:0]const u8, null), last_message);
    }

    test "init refuses a null widget and a null descriptor by their own messages" {
        Recorder.reset();
        var button = buttonOn(&full_backend, "ok");
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_button_init(null, &button));
        try std.testing.expectEqualStrings("w must not be nullptr", std.mem.span(last_message.?));

        var w = emptyWidget();
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_button_init(&w, null));
        try std.testing.expectEqualStrings("button must not be nullptr", std.mem.span(last_message.?));
        try std.testing.expectEqual(@as(?*const abi.Vtable, null), w.vt);
    }

    test "the button vtable latches input and is shared by every button" {
        const vt = abi.fw_widget_button_vtable();
        try std.testing.expectEqual(vt, abi.fw_widget_button_vtable());
        try std.testing.expect(vt.measure == null);
        try std.testing.expect(vt.render != null);
        try std.testing.expect(vt.on_input != null);
    }

    test "a released button paints border then face, and the label over the face" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");
        try bind(&w, &button);
        w.vt.?.render.?(&w);

        try std.testing.expectEqual(@as(usize, 2), Recorder.fills.items.len);
        const frame = Recorder.fills.items[0];
        try std.testing.expectEqual(@as(u32, 0x444444), frame.color);
        try std.testing.expectEqual(@as(i32, 100), frame.w);
        const face = Recorder.fills.items[1];
        try std.testing.expectEqual(@as(u32, 0x222222), face.color);
        try std.testing.expectEqual(@as(i32, 12), face.x);
        try std.testing.expectEqual(@as(i32, 96), face.w);

        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(i32, 14), draw.x);
        try std.testing.expectEqual(@as(u32, 0x111111), draw.fg);
        try std.testing.expectEqual(@as(u32, 0x222222), draw.bg);
    }

    test "a pressed button paints the pressed face and draws the label on it" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");
        button.pressed = true;
        try bind(&w, &button);
        w.vt.?.render.?(&w);

        try std.testing.expectEqual(@as(u32, 0x333333), Recorder.fills.items[1].color);
        try std.testing.expectEqual(@as(u32, 0x333333), Recorder.draws.items[0].bg);
    }

    test "a borderless button paints one fill" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");
        button.border_w = 0;
        try bind(&w, &button);
        w.vt.?.render.?(&w);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(u32, 0x222222), Recorder.fills.items[0].color);
    }

    test "render stops at no descriptor, no backend, no text and no draw_text" {
        Recorder.reset();
        var w = emptyWidget();
        w.vt = abi.fw_widget_button_vtable();
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var unpainted = buttonOn(&full_backend, "ok");
        unpainted.paint = null;
        try bind(&w, &unpainted);
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var textless = buttonOn(&full_backend, null);
        try bind(&w, &textless);
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 2), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);

        Recorder.reset();
        var mute = buttonOn(&fill_only_backend, "ok");
        try bind(&w, &mute);
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 2), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "a touch latches: pressed flips, presses grows, the rect self-invalidates fast" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");
        button.on_press = onPress;
        try bind(&w, &button);

        const event = touch();
        try std.testing.expect(w.vt.?.on_input.?(&w, &event));
        try std.testing.expect(button.pressed);
        try std.testing.expectEqual(@as(u32, 1), button.presses);
        try std.testing.expectEqual(@as(u32, 1), invalidations);
        try std.testing.expectEqual(@as(u8, 1), last_refresh);
        try std.testing.expect(w.dirty);

        // The callback sees the already-bumped counter, as it did in the C.
        try std.testing.expectEqual(@as(u32, 1), presses_seen);

        try std.testing.expect(w.vt.?.on_input.?(&w, &event));
        try std.testing.expect(!button.pressed);
        try std.testing.expectEqual(@as(u32, 2), button.presses);
        try std.testing.expectEqual(@as(u32, 2), invalidations);
    }

    test "a button event is declined and changes nothing" {
        Recorder.reset();
        var w = emptyWidget();
        var button = buttonOn(&full_backend, "ok");
        try bind(&w, &button);

        const event = buttonEvent();
        try std.testing.expect(!w.vt.?.on_input.?(&w, &event));
        try std.testing.expect(!button.pressed);
        try std.testing.expectEqual(@as(u32, 0), button.presses);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }

    test "input on a widget with no descriptor is declined" {
        Recorder.reset();
        var w = emptyWidget();
        w.vt = abi.fw_widget_button_vtable();
        const event = touch();
        try std.testing.expect(!w.vt.?.on_input.?(&w, &event));
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }

    test "the mirrored descriptor layout is the one the header publishes" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Button, "on_press"));
        try std.testing.expectEqual(3 * ptr + 16, @offsetOf(abi.Button, "presses"));
        try std.testing.expectEqual(3 * ptr + 22, @offsetOf(abi.Button, "border_w"));
        try std.testing.expectEqual(3 * ptr + 25, @offsetOf(abi.Button, "pressed"));
        try std.testing.expectEqual(@as(usize, 12), @sizeOf(abi.Event));
    }
};
