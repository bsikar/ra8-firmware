//! Pure-Zig structs and externs for fw_widget / display / fw_app / board.

const display = @import("ra8_display_pal");
const gfx = @import("fw_gfx");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");
const fw_widget = @import("fw_widget");
const fw_app = @import("fw_app");

pub const k_ra8_ok: u32 = 0;
pub const k_ra8_err_null_ptr: u32 = 257;
pub const k_ra8_err_invalid_arg: u32 = 259;
pub const k_ra8_err_not_supported: u32 = 263;

pub const k_ra8_widget_ev_touch: u8 = 0;
pub const k_ra8_widget_ev_button: u8 = 1;
pub const k_ra8_widget_refresh_none: u8 = 0;
pub const k_ra8_widget_refresh_fast: u8 = 1;
pub const k_ra8_widget_refresh_quality: u8 = 2;
pub const k_ra8_widget_axis_col: u8 = 0;
pub const k_ra8_widget_axis_row: u8 = 1;
pub const k_ra8_widget_align_left: u8 = 0;
pub const k_ra8_widget_align_center: u8 = 1;
pub const k_ra8_app_none: i16 = -1;

pub const k_ra8_gfx_format_rgb565: u8 = 2;
pub const k_ra8_gfx_format_rgb888: u8 = 3;
pub const k_display_pixfmt_rgb565: u8 = 0;
pub const k_display_pixfmt_rgb888: u8 = 1;
pub const k_display_pixfmt_grey4: u8 = 2;
pub const k_display_pixfmt_grey1: u8 = 3;
pub const k_display_refresh_fast: u8 = 0;
pub const k_display_refresh_quality: u8 = 1;

pub const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
pub const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
pub const Rect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};
pub const Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Rect = .{},
};
pub const WidgetEvent = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};
pub const WidgetVtable = extern struct {
    measure: ?*const fn (?*Widget, i32, i32, *i32, *i32) void = null,
    render: ?*const fn (?*Widget) void = null,
    on_input: ?*const fn (?*Widget, *const WidgetEvent) bool = null,
};
pub const Widget = extern struct {
    vt: ?*const WidgetVtable = null,
    ctx: ?*anyopaque = null,
    rect: Rect = .{},
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};
pub const WidgetPaint = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u32, u32) void = null,
    text_size: ?*const fn (?*anyopaque, [*:0]const u8, *i32, *i32) void = null,
    draw_text_face: ?*const anyopaque = null,
    text_size_face: ?*const anyopaque = null,
    draw_text_style: ?*const anyopaque = null,
    text_size_style: ?*const anyopaque = null,
    draw_line: ?*const anyopaque = null,
    blit: ?*const anyopaque = null,
    push_clip: ?*const anyopaque = null,
    pop_clip: ?*const anyopaque = null,
    fill_rect_alpha: ?*const anyopaque = null,
    caps: ?*const anyopaque = null,
};
pub const WidgetPanel = extern struct {
    children: ?[*]Widget = null,
    box_scratch: ?[*]Box = null,
    count: u16 = 0,
    box_cap: u16 = 0,
    gap: i16 = 0,
    pad: i16 = 0,
    axis: u8 = 0,
    reserved: u8 = 0,
    paint: ?*const WidgetPaint = null,
    bg: u32 = 0,
};
pub const WidgetStatusBar = extern struct {
    paint: ?*const WidgetPaint = null,
    left: ?[*:0]const u8 = null,
    right: ?[*:0]const u8 = null,
    bg: u32 = 0,
    fg: u32 = 0,
    fg_right: u32 = 0,
    rule: u32 = 0,
    pad: i16 = 0,
    rule_h: i16 = 0,
};
pub const WidgetToolbar = extern struct {
    paint: ?*const WidgetPaint = null,
    hint: ?[*:0]const u8 = null,
    count: ?[*:0]const u8 = null,
    on_search: ?*const fn (?*Widget) void = null,
    bg: u32 = 0,
    field: u32 = 0,
    border: u32 = 0,
    hint_fg: u32 = 0,
    count_fg: u32 = 0,
    searches: u32 = 0,
    pad: i16 = 0,
    border_w: i16 = 0,
    count_w: i16 = 0,
};
pub const WidgetBook = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    cover: u32 = 0,
    percent: u16 = 0,
};
pub const WidgetBookGrid = extern struct {
    paint: ?*const WidgetPaint = null,
    books: ?[*]const WidgetBook = null,
    on_open: ?*const fn (?*Widget, u16) void = null,
    bg: u32 = 0,
    title_fg: u32 = 0,
    author_fg: u32 = 0,
    bar_track: u32 = 0,
    bar_fill: u32 = 0,
    count: u16 = 0,
    cols: u16 = 0,
    selected: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    label_h: i16 = 0,
    bar_h: i16 = 0,
};
pub const WidgetProgressBar = extern struct {
    paint: ?*const WidgetPaint = null,
    track: u32 = 0,
    fill: u32 = 0,
    value: u16 = 0,
    total: u16 = 0,
};
pub const WidgetNavBar = extern struct {
    paint: ?*const WidgetPaint = null,
    items: ?[*]const [*:0]const u8 = null,
    on_select: ?*const fn (?*Widget, u16) void = null,
    bg: u32 = 0,
    fg_active: u32 = 0,
    fg_muted: u32 = 0,
    count: u16 = 0,
    active: u16 = 0,
    selected: u16 = 0,
    text_face: u8 = 0,
    text_weight: u8 = 0,
    text_size: u8 = 0,
    icons: ?*const anyopaque = null,
};
pub const WidgetLabel = extern struct {
    paint: ?*const WidgetPaint = null,
    text: ?[*:0]const u8 = null,
    fg: u32 = 0,
    bg: u32 = 0,
    pad: i16 = 0,
    @"align": u8 = 0,
    face: u8 = 0,
    weight: u8 = 0,
    size: u8 = 0,
    wrap: u8 = 0,
};
pub const WidgetButton = extern struct {
    paint: ?*const WidgetPaint = null,
    text: ?[*:0]const u8 = null,
    on_press: ?*const fn (?*Widget) void = null,
    fg: u32 = 0,
    face: u32 = 0,
    face_pressed: u32 = 0,
    border: u32 = 0,
    presses: u32 = 0,
    pad: i16 = 0,
    border_w: i16 = 0,
    @"align": u8 = 0,
    pressed: bool = false,
    reserved: u8 = 0,
    text_face: u8 = 0,
    text_weight: u8 = 0,
    text_size: u8 = 0,
};
pub const AppVtable = extern struct {
    init: ?*const fn (?*App) callconv(.c) u32 = null,
    on_enter: ?*const fn (?*App) callconv(.c) void = null,
    tick: ?*const fn (?*App) callconv(.c) void = null,
    render: ?*const fn (?*const App) callconv(.c) void = null,
    on_input: ?*const fn (?*App, *const WidgetEvent) callconv(.c) bool = null,
    on_leave: ?*const fn (?*App) callconv(.c) void = null,
    deinit: ?*const fn (?*App) callconv(.c) void = null,
};
pub const App = extern struct {
    vt: ?*const AppVtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};
pub const AppRegistry = extern struct {
    apps: ?[*]?*App = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = 0,
};
pub const DisplayCfg = extern struct {
    iface: ?*const anyopaque = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const anyopaque = null,
};
pub const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};
pub const DisplayRect = display.Rect;
pub const GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};
pub const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 4,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,
};
pub const GfxFont = opaque {};
pub const PinInterface = extern struct {
    output_init: ?*const anyopaque = null,
    input_init: ?*const anyopaque = null,
    write: ?*const anyopaque = null,
    read: ?*const fn (?*anyopaque, u16, *u8) callconv(.c) u32 = null,
    toggle: ?*const anyopaque = null,
    release: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const k_ek_ra8d2_timing: GlcdcTiming = .{};

pub const k_display_backend_lcd_ra8_glcdc = display.backend_lcd_ra8_glcdc;
pub const fw_gfx_font_8x16 = gfx.font.font_8x16;
pub inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
pub inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(data, len);
}
pub const ra8_isr_globals_enable = hal.isr.enableGlobals;
pub const ra8_delay_ms = core.time.delayMs;
pub const ra8_board_sw_pin = board.switches.pin;
pub const ra8_board_sw_init = board.switches.init;
pub inline fn ra8_pin_interface_default() *const PinInterface {
    return @ptrCast(@alignCast(hal.abi.ra8_pin_interface_default()));
}

pub inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) u32 {
    return display.abi.display_init(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out_handle)));
}
pub inline fn display_get_framebuffer(d: ?*const anyopaque, out: *DisplayFb) u32 {
    return display.abi.display_get_framebuffer(if (d) |p| @ptrCast(@alignCast(p)) else null, @ptrCast(@alignCast(out)));
}
pub inline fn display_flush(d: ?*const anyopaque, rect: DisplayRect, hint: u8) u32 {
    return display.abi.display_flush(@ptrCast(@alignCast(d)), rect, hint);
}
pub inline fn display_full_rect(d: ?*const anyopaque) DisplayRect {
    return display.abi.display_full_rect(@ptrCast(@alignCast(d)));
}

pub const fw_gfx_init = gfx.abi.fw_gfx_init;
pub const fw_gfx_init_surface = gfx.abi.fw_gfx_init_surface;
pub const fw_gfx_clear = gfx.abi.fw_gfx_clear;
pub const fw_gfx_rect = gfx.abi.fw_gfx_rect;
pub const fw_gfx_text_out = gfx.abi.fw_gfx_text_out;
pub const fw_gfx_text_size = gfx.abi.fw_gfx_text_size;

pub fn fw_widget_layout_stack(widgets: [*]Widget, count: u16, frame: *const Rect, axis: u8, gap: i16, pad: i16, scratch: [*]Box, cap: u16) u16 {
    return fw_widget.core.fw_widget_layout_stack(@ptrCast(widgets), count, @ptrCast(frame), @fromBackingInt(@intCast(axis)), gap, pad, @ptrCast(scratch), cap);
}
pub fn fw_widget_dispatch(widgets: [*]Widget, count: u16, ev: *const WidgetEvent, out_handled: *bool) u16 {
    return fw_widget.core.fw_widget_dispatch(@ptrCast(widgets), count, @ptrCast(ev), out_handled);
}
pub fn fw_widget_invalidate(w: *Widget, refresh: u8) u16 {
    return fw_widget.core.fw_widget_invalidate(@ptrCast(w), @fromBackingInt(@intCast(refresh)));
}
pub fn fw_widget_damage(widgets: [*]const Widget, count: u16, out_rect: *Rect, out_hint: *u8, out_count: *u16) u16 {
    var hint_val: fw_widget.types.Refresh = .none;
    const rc = fw_widget.core.fw_widget_damage(@ptrCast(widgets), count, @ptrCast(out_rect), &hint_val, out_count);
    out_hint.* = @backingInt(hint_val);
    return rc;
}
pub fn fw_widget_render_dirty(widgets: [*]Widget, count: u16) u16 {
    return fw_widget.core.fw_widget_render_dirty(@ptrCast(widgets), count);
}
pub fn fw_widget_panel_init(w: *Widget, panel: *WidgetPanel) u16 {
    return fw_widget.panel.fw_widget_panel_init(@ptrCast(w), @ptrCast(panel));
}
pub fn fw_widget_panel_compose(panel_w: *Widget, frame: *const Rect, dmg: *Rect, hint: *u8, dirty: *u16) u16 {
    var hint_val: fw_widget.types.Refresh = .none;
    const rc = fw_widget.panel.fw_widget_panel_compose(@ptrCast(panel_w), @ptrCast(frame), @ptrCast(dmg), &hint_val, dirty);
    hint.* = @backingInt(hint_val);
    return rc;
}
pub fn fw_widget_status_bar_vtable() *const WidgetVtable {
    return @ptrCast(fw_widget.status_bar.fw_widget_status_bar_vtable());
}
pub fn fw_widget_toolbar_vtable() *const WidgetVtable {
    return @ptrCast(fw_widget.toolbar.fw_widget_toolbar_vtable());
}
pub fn fw_widget_book_grid_vtable() *const WidgetVtable {
    return @ptrCast(fw_widget.book.fw_widget_book_grid_vtable());
}
pub fn fw_widget_progress_bar_vtable() *const WidgetVtable {
    return @ptrCast(fw_widget.progress_bar.fw_widget_progress_bar_vtable());
}
pub fn fw_widget_nav_bar_vtable() *const WidgetVtable {
    return @ptrCast(fw_widget.nav_bar.fw_widget_nav_bar_vtable());
}
pub fn fw_widget_label_init(w: *Widget, lbl: *WidgetLabel) u16 {
    return fw_widget.label.fw_widget_label_init(@ptrCast(w), @ptrCast(lbl));
}
pub fn fw_widget_button_init(w: *Widget, btn: *WidgetButton) u16 {
    return fw_widget.button.fw_widget_button_init(@ptrCast(w), @ptrCast(btn));
}

pub fn fw_app_registry_init(reg: *AppRegistry, storage: [*]?*App, cap: u16) u16 {
    return fw_app.fw_app_registry_init(@ptrCast(reg), @ptrCast(storage), cap);
}
pub fn fw_app_register(reg: *AppRegistry, app: *App) u16 {
    return fw_app.fw_app_register(@ptrCast(reg), @ptrCast(app));
}
pub fn fw_app_launch(reg: *AppRegistry, id: u16) u16 {
    return fw_app.fw_app_launch(@ptrCast(reg), id);
}
pub fn fw_app_active(reg: *const AppRegistry, out_app: *?*App) u16 {
    return fw_app.fw_app_active(@ptrCast(reg), @ptrCast(out_app));
}
pub fn fw_app_route_input(reg: *AppRegistry, ev: *const WidgetEvent, out_handled: *bool) u16 {
    return fw_app.fw_app_route_input(@ptrCast(reg), @ptrCast(ev), out_handled);
}
pub fn fw_app_render(reg: *AppRegistry) u16 {
    return fw_app.fw_app_render(@ptrCast(reg));
}
pub fn fw_app_count(reg: *const AppRegistry, out_count: *u16) u16 {
    return fw_app.fw_app_count(@ptrCast(reg), out_count);
}
pub fn fw_app_at(reg: *const AppRegistry, idx: u16, out_app: *?*App) u16 {
    return fw_app.fw_app_at(@ptrCast(reg), idx, @ptrCast(out_app));
}

pub fn displayBindGfx(fb: *const DisplayFb) u32 {
    if (fb.pixels == null) return k_ra8_err_null_ptr;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        k_display_pixfmt_rgb565 => k_ra8_gfx_format_rgb565,
        k_display_pixfmt_rgb888 => k_ra8_gfx_format_rgb888,
        k_display_pixfmt_grey4, k_display_pixfmt_grey1 => return k_ra8_err_not_supported,
        else => return k_ra8_err_invalid_arg,
    };
    const surf: GfxSurface = .{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surf);
}
