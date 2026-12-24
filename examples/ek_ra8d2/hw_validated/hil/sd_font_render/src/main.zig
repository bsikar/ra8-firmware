//! Load a TTF/OTF font off an SD card and render text with reflow.

const abi = @import("example_helpers").reflow_api;
const board = @import("ra8_board");
const if_api = @import("fw_if_api");
const core = @import("fw_core");
const hal = @import("ra8_hal");
const display = @import("ra8_display_pal");
const gfx = @import("fw_gfx");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led3: u32 = 1 << 2;
const k_display_pixfmt_rgb565: u8 = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;

const k_sfr_fb_w: u16 = 1024;
const k_sfr_fb_h: u16 = 600;
const k_sfr_settle_ms: u32 = 500;
const k_sfr_frame_ms: u32 = 100;
const k_sfr_font_cap: usize = 512 * 1024;
const k_sfr_font_px: u16 = 18;
const k_sfr_spi_chan: u8 = 0;
const k_sfr_paper_argb: u32 = 0xFFFFFFFF;
const k_sfr_ink_argb: u32 = 0xFF101010;
const k_sfr_link_argb: u32 = 0xFF2A52BE;
const k_sfr_paper_rgb565: u16 = 0xFFFF;

const k_sfr_stage_boot: u32 = 0;
const k_sfr_stage_panel_ok: u32 = 1;
const k_sfr_stage_font_ok: u32 = 4;
const k_sfr_stage_layout_ok: u32 = 5;
const k_sfr_stage_render_ok: u32 = 6;
const k_sfr_stage_card_fail: u32 = 0x80;
const k_sfr_stage_reflow_fail: u32 = 0x83;

const k_sfr_pin_sck: u16 = 1537;
const k_sfr_pin_cipo: u16 = 1538;
const k_sfr_pin_copi: u16 = 1539;
const k_sfr_pin_cs: u16 = 1540;

const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
const GlcdcTiming = extern struct { h_active: u16 = 0, h_front: u16 = 0, h_back: u16 = 0, h_sync: u16 = 0, v_active: u16 = 0, v_front: u16 = 0, v_back: u16 = 0, v_sync: u16 = 0 };
const DisplayCfg = extern struct { iface: ?*const anyopaque = null, framebuffer: ?*anyopaque = null, framebuffer_bytes: u32 = 0, width_px: u16 = 0, height_px: u16 = 0, pixfmt: u8 = 0, panel_timing: ?*const GlcdcTiming = null };
const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
const SdfontCfg = extern struct {
    spi_channel: u8 = 0,
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
    pclka_hz: u32 = 0,
    filename: ?[*:0]const u8 = null,
    provision_blob: ?[*]const u8 = null,
    provision_len: u32 = 0,
};

comptime {
    if (@sizeOf(FwClockModule) != 2) @compileError("FwClockModule size mismatch");
    if (@sizeOf(SdfontCfg) != 28) @compileError("SdfontCfg size mismatch");
}

extern const k_display_backend_lcd_ra8_glcdc: u8;
extern const g_ra8_font_literata_latin1: [1]u8;
extern const g_ra8_font_literata_latin1_len: c_uint;

inline fn ra8_board_bringup(cfg: *const abi.BringupCfg, out: *abi.BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
const ra8_board_clock = board.clock.handle;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) u16 {
    return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = module.kind, .index = module.index }, out_hz);
}
const ra8_board_led_on = board.leds.on;
const ra8_delay_ms = core.time.delayMs;
const ra8_sdramc_init = hal.abi.ra8_sdramc_init;
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) u16 {
    return display.abi.display_init(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out_handle)));
}
inline fn display_get_framebuffer(d: ?*const anyopaque, out: *DisplayFb) u16 {
    return display.abi.display_get_framebuffer(if (d) |p| @ptrCast(@alignCast(p)) else null, @ptrCast(@alignCast(out)));
}
const GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};

const fw_gfx_init_surface = gfx.abi.fw_gfx_init_surface;

fn display_bind_gfx(fb: *const DisplayFb) u16 {
    if (fb.pixels == null) return 1284;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        0 => 2, // rgb565 -> k_ra8_gfx_format_rgb565
        1 => 3, // rgb888 -> k_ra8_gfx_format_rgb888
        2, 3 => return 263, // grey4/grey1 -> k_ra8_err_not_supported
        else => return 259, // k_ra8_err_invalid_arg
    };
    const surface = GfxSurface{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surface);
}
const fw_gfx_clear = gfx.abi.fw_gfx_clear;
extern fn ra8_sdfont_load(cfg: *const SdfontCfg, buf: [*]u8, cap: u32, out_len: *u32, out_source: *u8) callconv(.c) u16;
extern fn reflow_init(viewport_w: u16, viewport_h: u16, font_data: [*]const u8, font_len: usize, font_px: u16, body_color: u32, link_color: u32, out_engine: *abi.Reflow) callconv(.c) u16;
extern fn reflow_layout_chapter(engine: *abi.Reflow, xhtml_buf: [*]const u8, xhtml_len: usize, out_total_pages: *u32) callconv(.c) u16;
extern fn reflow_render_page(engine: *const abi.Reflow, page_idx: u32, framebuffer: ?*anyopaque) callconv(.c) u16;

const k_panel_timing = GlcdcTiming{ .h_active = 1024, .h_front = 160, .h_back = 160, .h_sync = 4, .v_active = 600, .v_front = 12, .v_back = 23, .v_sync = 3 };
const k_sfr_body = "<html><body><h1>SD font OK</h1><p>Read off the card.</p></body></html>";

var s_framebuffer: [600 * 1024]u16 align(64) linksection(".sdram_data") = undefined;
var s_font_buf: [k_sfr_font_cap]u8 linksection(".sdram_data") = undefined;
var s_engine: abi.Reflow = undefined;
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_pclka_hz: u32 = 0;

export var g_sfr_stage: u32 = k_sfr_stage_boot;
export var g_sfr_font_len: u32 = 0;
export var g_sfr_pages: u32 = 0;
export var g_sfr_ink: u32 = 0;
export var g_sfr_source: u32 = 0;
export var g_sfr_err: u32 = 0;
export var g_sfr_heartbeat: u32 = 0;

fn panicHalt(stage: u32) noreturn {
    const stage_ptr: *volatile u32 = &g_sfr_stage;
    stage_ptr.* = stage;
    _ = ra8_board_led_on(k_ra8_board_led_red);
    const lvl: u32 = 0x10 + ((stage & 0x0F) * 0x20);
    const argb: u32 = 0xFF000000 | (lvl << 16) | (lvl << 8) | lvl;
    _ = fw_gfx_clear(argb);
    while (true) {
        asm volatile ("wfi");
    }
}

fn bringupClocks() void {
    const cfg = abi.BringupCfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out = abi.BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt(k_sfr_stage_boot);
    const clk_spi = FwClockModule{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_pmod2 };
    if (fw_clock_rate_for(ra8_board_clock(), clk_spi, &s_pclka_hz) != k_ra8_ok) panicHalt(k_sfr_stage_boot);
}

fn bringupPanel() void {
    const display_cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_framebuffer),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_sfr_fb_w,
        .height_px = k_sfr_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &k_panel_timing,
    };
    ra8_delay_ms(k_sfr_settle_ms);
    if (ra8_sdramc_init() != k_ra8_ok) panicHalt(k_sfr_stage_boot);
    if (display_init(&display_cfg, &s_display) != k_ra8_ok) panicHalt(k_sfr_stage_boot);
    if (display_get_framebuffer(s_display, &s_fb) != k_ra8_ok) panicHalt(k_sfr_stage_boot);
    if (display_bind_gfx(&s_fb) != k_ra8_ok) panicHalt(k_sfr_stage_boot);
    _ = fw_gfx_clear(k_sfr_paper_argb);
    const stage_ptr: *volatile u32 = &g_sfr_stage;
    stage_ptr.* = k_sfr_stage_panel_ok;
}

fn loadFontOrHalt() void {
    const cfg = SdfontCfg{
        .spi_channel = k_sfr_spi_chan,
        .sck = k_sfr_pin_sck,
        .cipo = k_sfr_pin_cipo,
        .copi = k_sfr_pin_copi,
        .cs = k_sfr_pin_cs,
        .pclka_hz = s_pclka_hz,
        .filename = "FONT.OTF",
        .provision_blob = @ptrCast(&g_ra8_font_literata_latin1),
        .provision_len = @as(u32, g_ra8_font_literata_latin1_len),
    };
    var got: u32 = 0;
    var src: u8 = 0;
    const err = ra8_sdfont_load(&cfg, &s_font_buf, k_sfr_font_cap, &got, &src);
    const err_ptr: *volatile u32 = &g_sfr_err;
    err_ptr.* = err;
    if (err != k_ra8_ok) panicHalt(k_sfr_stage_card_fail);
    const fl_ptr: *volatile u32 = &g_sfr_font_len;
    const src_ptr: *volatile u32 = &g_sfr_source;
    const stage_ptr: *volatile u32 = &g_sfr_stage;
    fl_ptr.* = got;
    src_ptr.* = src;
    stage_ptr.* = k_sfr_stage_font_ok;
}

fn renderOrHalt() void {
    const fl_ptr: *const volatile u32 = &g_sfr_font_len;
    if (reflow_init(k_sfr_fb_w, k_sfr_fb_h, &s_font_buf, fl_ptr.*, k_sfr_font_px, k_sfr_ink_argb, k_sfr_link_argb, &s_engine) != k_ra8_ok) {
        panicHalt(k_sfr_stage_reflow_fail);
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, k_sfr_body.ptr, k_sfr_body.len, &pages) != k_ra8_ok) panicHalt(k_sfr_stage_reflow_fail);
    const pg_ptr: *volatile u32 = &g_sfr_pages;
    const stage_ptr: *volatile u32 = &g_sfr_stage;
    pg_ptr.* = pages;
    stage_ptr.* = k_sfr_stage_layout_ok;
    if (reflow_render_page(&s_engine, 0, null) != k_ra8_ok) panicHalt(k_sfr_stage_reflow_fail);

    var ink: u32 = 0;
    for (&s_framebuffer) |px| {
        if (px != k_sfr_paper_rgb565) ink += 1;
    }
    const ink_ptr: *volatile u32 = &g_sfr_ink;
    ink_ptr.* = ink;
    stage_ptr.* = k_sfr_stage_render_ok;
    _ = ra8_board_led_on(k_ra8_board_led_blue);
}

pub fn main() void {
    bringupClocks();
    bringupPanel();
    loadFontOrHalt();
    renderOrHalt();
    const hb_ptr: *volatile u32 = &g_sfr_heartbeat;
    while (true) {
        ra8_delay_ms(k_sfr_frame_ms);
        hb_ptr.* += 1;
    }
}
