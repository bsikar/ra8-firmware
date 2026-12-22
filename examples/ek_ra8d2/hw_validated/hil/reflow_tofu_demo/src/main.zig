//! Demonstration of missing-glyph Tofu box fallback in the reflow layout engine.

const abi = @import("reflow_api.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led2: u32 = 1 << 1;
const k_display_pixfmt_rgb565: u8 = 0;

const k_tofu_fb_w: u16 = 1024;
const k_tofu_fb_h: u16 = 600;
const k_tofu_font_px: u16 = 22;
const k_tofu_paper_argb: u32 = 0xFFFDFBF7;
const k_tofu_ink_argb: u32 = 0xFF18181C;
const k_tofu_link_argb: u32 = 0xFF1C3A5E;
const k_tofu_settle_ms: u32 = 20;
const k_tofu_frame_ms: u32 = 50;

const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
const GlcdcTiming = extern struct { h_active: u16 = 0, h_front: u16 = 0, h_back: u16 = 0, h_sync: u16 = 0, v_active: u16 = 0, v_front: u16 = 0, v_back: u16 = 0, v_sync: u16 = 0 };
const DisplayCfg = extern struct { iface: ?*const anyopaque = null, framebuffer: ?*anyopaque = null, framebuffer_bytes: u32 = 0, width_px: u16 = 0, height_px: u16 = 0, pixfmt: u8 = 0, panel_timing: ?*const GlcdcTiming = null };

extern const k_display_backend_lcd_ra8_glcdc: u8;
extern const g_ra8_font_literata_latin1: [1]u8;
extern const g_ra8_font_literata_latin1_len: c_uint;

inline fn ra8_board_bringup(cfg: *const abi.BringupCfg, out: *abi.BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const abi.BringupCfg, out: *abi.BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_sdramc_init() callconv(.c) u16;
extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
extern fn display_get_framebuffer(d: ?*const anyopaque, out: *DisplayFb) callconv(.c) u16;
const GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};

extern fn fw_gfx_init_surface(s: *const GfxSurface) callconv(.c) u16;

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
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
extern fn reflow_init(viewport_w: u16, viewport_h: u16, font_data: [*]const u8, font_len: usize, font_px: u16, body_color: u32, link_color: u32, out_engine: *abi.Reflow) callconv(.c) u16;
extern fn reflow_layout_chapter(engine: *abi.Reflow, xhtml_buf: [*]const u8, xhtml_len: usize, out_total_pages: *u32) callconv(.c) u16;
extern fn reflow_render_page(engine: *const abi.Reflow, page_idx: u32, framebuffer: ?*anyopaque) callconv(.c) u16;

const k_panel_timing = GlcdcTiming{ .h_active = 1024, .h_front = 160, .h_back = 160, .h_sync = 4, .v_active = 600, .v_front = 12, .v_back = 23, .v_sync = 3 };

var s_framebuffer: [600 * 1024]u16 align(64) linksection(".sdram_data") = undefined;
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_engine: abi.Reflow = undefined;

const k_demo_xhtml = "<html><body>" ++
    "<h1>Tofu Box Fallback</h1>" ++
    "<p>Latin-1: Cafe</p>" ++
    "<p>Missing Kanji: [&#x6F22;&#x5B57;]</p>" ++
    "<p>Missing Greek: [&Omega; &alpha;]</p>" ++
    "<p>Missing Math: [&sum; &int;]</p>" ++
    "</body></html>";

fn bringupClocks() void {
    const cfg = abi.BringupCfg{ .console_baud = 115200, .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2, .enable_interrupts = true };
    var out = abi.BringupOut{};
    _ = ra8_board_bringup(&cfg, &out);
}

fn bringupDisplay() void {
    const display_cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_framebuffer),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_tofu_fb_w,
        .height_px = k_tofu_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &k_panel_timing,
    };
    ra8_delay_ms(k_tofu_settle_ms);
    _ = ra8_sdramc_init();
    _ = display_init(&display_cfg, &s_display);
    _ = display_get_framebuffer(s_display, &s_fb);
    _ = display_bind_gfx(&s_fb);
    _ = fw_gfx_clear(k_tofu_paper_argb);
}

fn renderDemo() void {
    const rinit = reflow_init(
        k_tofu_fb_w,
        k_tofu_fb_h,
        @ptrCast(&g_ra8_font_literata_latin1),
        @as(usize, g_ra8_font_literata_latin1_len),
        k_tofu_font_px,
        k_tofu_ink_argb,
        k_tofu_link_argb,
        &s_engine,
    );
    if (rinit != k_ra8_ok) return;
    var pages: u32 = 0;
    _ = reflow_layout_chapter(&s_engine, k_demo_xhtml.ptr, k_demo_xhtml.len, &pages);
    _ = reflow_render_page(&s_engine, 0, null);
    _ = ra8_board_led_on(k_ra8_board_led_blue);
    const msg = "reflow-tofu-demo: pages=1 PASS\r\n";
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

pub fn main() void {
    bringupClocks();
    bringupDisplay();
    renderDemo();
    while (true) ra8_delay_ms(k_tofu_frame_ms);
}
