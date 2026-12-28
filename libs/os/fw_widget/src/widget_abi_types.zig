//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The widget tree's published C types, mirrored once for every leaf-widget
//! membrane in this archive: the widget instance, its vtable, the input event,
//! the refresh hint, and the two `ra8_err_t` values a bind guard answers with.
//!
//! Each concrete widget owns its own descriptor struct in its own file; what
//! lives here is only what all of them share, so porting the next translation
//! unit does not re-declare `fw_widget_t` a tenth time.

const builtin = @import("builtin");
const fw_core = @import("fw_core");
const paint_abi = @import("widget_paint.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = paint_abi.Rect;
/// Alignment selector of the published ABI (`fw_widget_align_t`).
pub const Alignment = paint_abi.Alignment;
/// Pixel format selector of the published ABI (`fw_widget_pixel_format_t`).
pub const PixelFormat = paint_abi.PixelFormat;
/// Per-canvas capability descriptor of the published ABI (`fw_widget_canvas_caps_t`).
pub const CanvasCaps = paint_abi.CanvasCaps;
/// Draw backend of the published ABI (`fw_widget_paint_t`).
pub const Paint = paint_abi.Paint;

/// The `ra8_err_t` values these membranes answer with.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

/// `RA8_CHECK_NULL_PTR(ptr, s_tag, message)`: log under the caller's tag, then
/// answer null_ptr.
pub fn setTestLogErrorObserver(cb: ?*const fn ([*:0]const u8, [*:0]const u8) void) void {
    if (@hasDecl(fw_core.log, "on_error")) {
        fw_core.log.on_error = cb;
    }
}

pub fn refuseNull(tag: [*:0]const u8, message: [*:0]const u8) u16 {
    fw_core.log.emitError(tag, message);
    return err.null_ptr;
}

/// E-ink-style refresh hint of the published ABI (`fw_widget_refresh_t`).
pub const Refresh = enum(u8) {
    none = 0,
    fast = 1,
    quality = 2,
};

/// Input event kind of the published ABI (`fw_widget_ev_kind_t`).
pub const EventKind = enum(u8) {
    touch = 0,
    button = 1,
};

/// Semantic action supplied by the keyboard model to an editable field.
pub const KeyAction = enum(u8) { character = 0, space = 1, backspace = 2, enter = 3, other = 4 };

/// One input event of the published ABI (`fw_widget_event_t`).
pub const Event = extern struct {
    kind: EventKind,
    reserved: u8,
    button_id: u16,
    x: i32,
    y: i32,
};

/// Behaviour table of the published ABI (`fw_widget_vtable_t`). Every member
/// is optional because a vtable leaves out whatever its widget does not do.
pub const Vtable = extern struct {
    measure: ?*const fn (
        w: *Widget,
        avail_w: i32,
        avail_h: i32,
        out_w: *i32,
        out_h: *i32,
    ) void,
    render: ?*const fn (w: *Widget) void,
    on_input: ?*const fn (w: *Widget, event: *const Event) bool,
};

/// Widget instance of the published ABI (`fw_widget_t`).
pub const Widget = extern struct {
    vt: ?*const Vtable = null,
    ctx: ?*anyopaque = null,
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

/// Test-only observer hook for unit tests that assert invalidation counts/order.
/// Dead-code eliminated in all non-test builds.
pub const InvalidateObserver = *const fn (w: *Widget, refresh: Refresh) void;
pub var test_invalidate_observer: ?InvalidateObserver = null;

/// Mark `w` dirty and fold `refresh` upward in strength.
pub fn fw_widget_invalidate(w: *Widget, refresh: Refresh) u16 {
    if (builtin.is_test) {
        if (test_invalidate_observer) |obs| obs(w, refresh);
    }
    if (refresh == .none) return err.invalid_arg;
    w.dirty = true;
    const hint = @backingInt(refresh);
    if (hint > w.refresh) w.refresh = hint;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@sizeOf(Event) != 12) @compileError("fw_widget_event_t size");
    if (@alignOf(Event) != 4) @compileError("fw_widget_event_t alignment");
    if (@offsetOf(Event, "kind") != 0) @compileError("fw_widget_event_t kind offset");
    if (@offsetOf(Event, "button_id") != 2) @compileError("fw_widget_event_t button_id offset");
    if (@offsetOf(Event, "x") != 4) @compileError("fw_widget_event_t x offset");
    if (@offsetOf(Event, "y") != 8) @compileError("fw_widget_event_t y offset");

    if (@sizeOf(EventKind) != 1) @compileError("fw_widget_ev_kind_t width");
    if (@backingInt(EventKind.touch) != 0) @compileError("fw_widget_ev_kind_t touch value");
    if (@backingInt(EventKind.button) != 1) @compileError("fw_widget_ev_kind_t button value");

    if (@sizeOf(Refresh) != 1) @compileError("fw_widget_refresh_t width");
    if (@backingInt(Refresh.fast) != 1) @compileError("fw_widget_refresh_t fast value");
    if (@backingInt(Refresh.quality) != 2) @compileError("fw_widget_refresh_t quality value");

    if (@sizeOf(Vtable) != 3 * ptr) @compileError("fw_widget_vtable_t size");
    if (@offsetOf(Vtable, "measure") != 0) @compileError("fw_widget_vtable_t measure offset");
    if (@offsetOf(Vtable, "render") != ptr) @compileError("fw_widget_vtable_t render offset");
    if (@offsetOf(Vtable, "on_input") != 2 * ptr) @compileError("fw_widget_vtable_t on_input offset");

    if (@alignOf(Widget) != @alignOf(usize)) @compileError("fw_widget_t alignment");
    if (@offsetOf(Widget, "vt") != 0) @compileError("fw_widget_t vt offset");
    if (@offsetOf(Widget, "ctx") != ptr) @compileError("fw_widget_t ctx offset");
    if (@offsetOf(Widget, "rect") != 2 * ptr) @compileError("fw_widget_t rect offset");
    if (@offsetOf(Widget, "fixed") != 2 * ptr + 16) @compileError("fw_widget_t fixed offset");
    if (@offsetOf(Widget, "flex") != 2 * ptr + 18) @compileError("fw_widget_t flex offset");
    if (@offsetOf(Widget, "action_id") != 2 * ptr + 20) @compileError("fw_widget_t action_id offset");
    if (@offsetOf(Widget, "refresh") != 2 * ptr + 22) @compileError("fw_widget_t refresh offset");
    if (@offsetOf(Widget, "visible") != 2 * ptr + 23) @compileError("fw_widget_t visible offset");
    if (@offsetOf(Widget, "dirty") != 2 * ptr + 24) @compileError("fw_widget_t dirty offset");
}
