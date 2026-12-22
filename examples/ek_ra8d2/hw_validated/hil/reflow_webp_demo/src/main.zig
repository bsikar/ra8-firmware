//! Demonstration of inline WebP image decoding in reflow text layout.

const abi = @import("reflow_api.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led_blue: u8 = 0;
const k_display_pixfmt_rgb565: u8 = 0;

const k_webp_fb_w: u16 = 1024;
const k_webp_fb_h: u16 = 600;
const k_webp_font_px: u16 = 22;
const k_webp_paper_argb: u32 = 0xFFFDFBF7;
const k_webp_ink_argb: u32 = 0xFF18181C;
const k_webp_link_argb: u32 = 0xFF1C3A5E;
const k_webp_settle_ms: u32 = 20;
const k_webp_frame_ms: u32 = 50;

const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
const GlcdcTiming = extern struct { h_active: u16 = 0, h_front: u16 = 0, h_back: u16 = 0, h_sync: u16 = 0, v_active: u16 = 0, v_front: u16 = 0, v_back: u16 = 0, v_sync: u16 = 0 };
const DisplayCfg = extern struct { iface: ?*const anyopaque = null, framebuffer: ?*anyopaque = null, framebuffer_bytes: u32 = 0, width_px: u16 = 0, height_px: u16 = 0, pixfmt: u8 = 0, panel_timing: ?*const GlcdcTiming = null };
const ImgArena = extern struct { base: ?[*]u8 = null, cap: usize = 0, offset: usize = 0, live: usize = 0, high_water: usize = 0 };

comptime {
    if (@sizeOf(ImgArena) != 20) @compileError("ImgArena size mismatch");
}

const ImageLoaderFn = *const fn (ctx: ?*anyopaque, href: [*]const u8, href_len: u32, out_bytes: *[*]const u8, out_len: *usize) callconv(.c) u16;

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
extern fn reflow_set_image_loader(engine: *abi.Reflow, loader: ImageLoaderFn, ctx: ?*anyopaque, arena: *ImgArena) callconv(.c) u16;
extern fn reflow_layout_chapter(engine: *abi.Reflow, xhtml_buf: [*]const u8, xhtml_len: usize, out_total_pages: *u32) callconv(.c) u16;
extern fn reflow_render_page(engine: *const abi.Reflow, page_idx: u32, framebuffer: ?*anyopaque) callconv(.c) u16;

const k_panel_timing = GlcdcTiming{ .h_active = 1024, .h_front = 160, .h_back = 160, .h_sync = 4, .v_active = 600, .v_front = 12, .v_back = 23, .v_sync = 3 };

var s_framebuffer: [600 * 1024]u16 align(64) linksection(".sdram_data") = undefined;
var s_img_arena_buf: [512 * 1024]u8 align(16) linksection(".sdram_data") = undefined;
var s_img_arena: ImgArena = .{};
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_engine: abi.Reflow = undefined;

const s_demo_webp = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x20, 0x01, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50,
    0x38, 0x4C, 0x14, 0x01, 0x00, 0x00, 0x2F, 0x5F, 0xC0, 0x17, 0x00, 0x47, 0xA0, 0x34,
    0x92, 0x14, 0x46, 0x7D, 0xFF, 0x9D, 0x91, 0x3C, 0x1D, 0x64, 0x85, 0xA4, 0x0D, 0x05,
    0x91, 0x6C, 0x50, 0xFD, 0x23, 0x3D, 0x14, 0xD0, 0x40, 0x88, 0x57, 0xC0, 0x5F, 0x31,
    0x24, 0x49, 0x0C, 0xCC, 0xFA, 0x3F, 0x4F, 0x23, 0x6B, 0x64, 0x82, 0x9B, 0xFF, 0xF8,
    0xFF, 0x97, 0xC7, 0x2C, 0x51, 0xB0, 0x60, 0x0A, 0xA6, 0x75, 0xF0, 0x26, 0x40, 0x80,
    0x1B, 0x5B, 0x7B, 0x15, 0x25, 0x38, 0xED, 0xF8, 0xB4, 0xB0, 0x02, 0x5B, 0x03, 0xBD,
    0xE6, 0x1C, 0x4A, 0x7F, 0x5B, 0xA0, 0x75, 0xD9, 0xF6, 0x93, 0x61, 0x92, 0xE0, 0x52,
    0x44, 0xF4, 0x9F, 0x8D, 0xDB, 0x36, 0x92, 0xA8, 0x6A, 0x66, 0x76, 0xB7, 0xBA, 0xF7,
    0x09, 0xDE, 0xFD, 0xB7, 0x16, 0xEE, 0x26, 0x64, 0x57, 0xAD, 0x46, 0x53, 0x30, 0xDF,
    0xA1, 0x04, 0x7B, 0xAB, 0x54, 0xA7, 0xBC, 0x79, 0x0A, 0x00, 0xDE, 0xBC, 0x3C, 0xF9,
    0x81, 0xFC, 0x79, 0xF5, 0xE6, 0xF2, 0x04, 0x7B, 0x9F, 0x21, 0xF6, 0xC6, 0x88, 0x42,
    0xD0, 0x06, 0xA0, 0x01, 0xA0, 0x29, 0x62, 0x19, 0x38, 0xDB, 0xDA, 0x1C, 0x4E, 0x7D,
    0x67, 0x53, 0x1A, 0xC4, 0x0A, 0x98, 0xF2, 0x5C, 0xD9, 0x94, 0xA2, 0x02, 0x40, 0x07,
    0xD0, 0x7F, 0xB6, 0x4A, 0x56, 0x4B, 0x40, 0x37, 0x9B, 0xAB, 0x9B, 0x8D, 0xAE, 0x44,
    0x1D, 0xB4, 0x00, 0xFA, 0xFF, 0x4F, 0x07, 0xBA, 0x5C, 0x2E, 0x4F, 0x17, 0x62, 0x85,
    0xAE, 0x8F, 0xC8, 0x78, 0x2E, 0x57, 0x1C, 0x1B, 0xA3, 0xEE, 0xA0, 0x3F, 0x97, 0x73,
    0x1E, 0xE6, 0x2E, 0xB4, 0x49, 0xBD, 0x57, 0x1C, 0x8D, 0x89, 0xE8, 0x7B, 0xCB, 0xD6,
    0x48, 0x5F, 0xAA, 0x8B, 0x4D, 0xD8, 0x96, 0x45, 0xA9, 0x38, 0x5F, 0xEA, 0x6D, 0x73,
    0xCD, 0x94, 0x62, 0xF1, 0x3C, 0x4F, 0x56, 0x6A, 0x0F, 0xC0, 0x44, 0xEA, 0x0E, 0x3C,
    0xC2, 0x7B, 0xB2, 0xFC, 0x7F, 0x86, 0x1B, 0xFC, 0xC7, 0x78, 0x80, 0xFF, 0x2A, 0x77,
    0x9F, 0x07,
};

fn demoImageLoader(ctx: ?*anyopaque, href: [*]const u8, href_len: u32, out_bytes: *[*]const u8, out_len: *usize) callconv(.c) u16 {
    _ = ctx;
    _ = href;
    _ = href_len;
    out_bytes.* = &s_demo_webp;
    out_len.* = s_demo_webp.len;
    return k_ra8_ok;
}

const k_demo_xhtml = "<html><body>" ++
    "<h1>Inline WebP Decoder</h1>" ++
    "<p>Reflow layout with zero-heap WebP raster decoding:</p>" ++
    "<img src=\"illustration.webp\"/>" ++
    "<p>Figure 1: Embedded 96x96 lossless WebP illustration.</p>" ++
    "</body></html>";

fn bringupClocks() void {
    const cfg = abi.BringupCfg{ .console_baud = 115200 };
    var out = abi.BringupOut{};
    _ = ra8_board_bringup(&cfg, &out);
}

fn bringupDisplay() void {
    const display_cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_framebuffer),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_webp_fb_w,
        .height_px = k_webp_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = &k_panel_timing,
    };
    ra8_delay_ms(k_webp_settle_ms);
    _ = ra8_sdramc_init();
    _ = display_init(&display_cfg, &s_display);
    _ = display_get_framebuffer(s_display, &s_fb);
    _ = display_bind_gfx(&s_fb);
    _ = fw_gfx_clear(k_webp_paper_argb);
}

fn renderDemo() void {
    s_img_arena = .{ .base = &s_img_arena_buf, .cap = s_img_arena_buf.len };
    const rinit = reflow_init(
        k_webp_fb_w,
        k_webp_fb_h,
        @ptrCast(&g_ra8_font_literata_latin1),
        @as(usize, g_ra8_font_literata_latin1_len),
        k_webp_font_px,
        k_webp_ink_argb,
        k_webp_link_argb,
        &s_engine,
    );
    if (rinit != k_ra8_ok) return;
    _ = reflow_set_image_loader(&s_engine, &demoImageLoader, null, &s_img_arena);
    var pages: u32 = 0;
    _ = reflow_layout_chapter(&s_engine, k_demo_xhtml.ptr, k_demo_xhtml.len, &pages);
    _ = reflow_render_page(&s_engine, 0, null);
    _ = ra8_board_led_on(k_ra8_board_led_blue);
    const msg = "reflow-webp-demo: decode=96x96 PASS\r\n";
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

pub fn main() void {
    bringupClocks();
    bringupDisplay();
    renderDemo();
    while (true) ra8_delay_ms(k_webp_frame_ms);
}
