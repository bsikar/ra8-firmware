//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Manga reader: baked PNG to JOF tile atlas, pan/zoom over fw_tile_cache.

const std = @import("std");
const part_a = @import("mg_page_fixture_a.zig");
const part_b = @import("mg_page_fixture_b.zig");

comptime {
    _ = @import("mg_reader.zig");
    _ = @import("mg_translate.zig");
    _ = @import("mg_translate_fixture.zig");
}

pub const panic = std.debug.no_panic;

const k_mg_png = part_a.bytes ++ part_b.bytes;

const k_mg_uart_baud: u32 = 115_200;
const k_mg_settle_ms: u32 = 500;
const k_mg_frame_ms: u32 = 25;
const k_mg_led_every: u32 = 16;
const k_mg_touch_max_points: u8 = 1;
const k_ra8_touch_irq_pin_unset: u8 = 32;

const k_mg_fb_w: u16 = 1024;
const k_mg_fb_h: u16 = 600;
const k_mg_statusbar_h: u32 = 48;
const k_mg_tile_edge: u32 = 256;
const k_mg_cap_edge: u16 = 2048;
const k_mg_cell_bytes: u32 = 256 * 256;
const k_mg_view_cols: u32 = ((k_mg_fb_w + k_mg_tile_edge - 1) / k_mg_tile_edge) + 1;
const k_mg_view_rows: u32 = (((k_mg_fb_h - k_mg_statusbar_h) + k_mg_tile_edge - 1) / k_mg_tile_edge) + 1;
const k_mg_cells: usize = (k_mg_view_cols + 1) * (k_mg_view_rows + 1);
const k_mg_buckets: usize = 64;
const k_mg_scratch: usize = 96 * 1024;
const k_mg_work_bytes: usize = 3_203_832;
const k_mg_store_bytes: usize = 4 * 1024 * 1024;
const k_mg_image_id: u32 = 1;
const k_mg_hex_nibbles: usize = 8;
const k_mg_dec_ten: usize = 10;
const k_mg_trn_label_cap: usize = 32;
const k_jof_codec_deflate: u8 = 1;

const k_ra8_ok: c_int = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led3: u32 = 0x4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_quality: u8 = 1;
const k_ra8_gfx_format_rgb565: u8 = 2;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const Ra8BoardTouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};
const Ra8TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};
const Ra8GlcdcTiming = extern struct {
    h_active: u16,
    h_front: u16,
    h_back: u16,
    h_sync: u16,
    v_active: u16,
    v_front: u16,
    v_back: u16,
    v_sync: u16,
};
const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: ?*anyopaque,
    framebuffer_bytes: u32,
    width_px: u16,
    height_px: u16,
    pixfmt: u8,
    panel_timing: ?*const anyopaque,
};
const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};
const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};
const Ra8GfxSurface = extern struct {
    pixels: ?*anyopaque,
    w: u16,
    h: u16,
    stride_bytes: u32,
    fmt: u8,
};
const JofMemstore = extern struct {
    buf: [*]u8,
    cap: usize,
    len: usize = 0,
};
const JofInfo = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    bpp: u8 = 0,
    codec: u8 = 0,
    tile_count: u32 = 0,
    index_off: u32 = 0,
    total_size: u32 = 0,
};
const JofProduceCfg = extern struct {
    pull: *const fn (?*anyopaque, [*]u8, usize, *usize) callconv(.c) c_int,
    pull_ctx: ?*anyopaque,
    sink: *const anyopaque,
    sink_ctx: ?*anyopaque,
    tile_w: u16,
    tile_h: u16,
    codec: u8,
    max_width: u16,
    max_height: u16,
    work: [*]u8,
    work_cap: usize,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
};
const Ra8TileKey = extern struct { raw: [12]u8 align(4) };
const Ra8TileDims = extern struct { raw: [4]u8 align(2) };
const Ra8KeycacheCell = extern struct { raw: [16]u8 align(4) };
const Ra8TileCache = extern struct { raw: [104]u8 align(4) };
const Ra8TileCacheCfg = extern struct {
    cell_mem: [*]u8,
    cell_bytes: u32,
    cell_count: u32,
    meta: [*]Ra8KeycacheCell,
    keys: [*]Ra8TileKey,
    dims: [*]Ra8TileDims,
    buckets: [*]i32,
    bucket_count: u32,
    decode: *const anyopaque,
    decode_ctx: ?*anyopaque,
};
const MgTileSrc = extern struct {
    info: *const JofInfo,
    pread: *const anyopaque,
    pread_ctx: ?*anyopaque,
    scratch: [*]u8,
    scratch_cap: u32,
};
const MgReaderCfg = extern struct {
    fb: [*]u16,
    fb_w: i32,
    fb_h: i32,
    cache: *Ra8TileCache,
    info: *const JofInfo,
    image_id: u32,
};
const MgReader = extern struct { raw: [48]u8 align(4) };
// Verified cortex-m85 ABI: sizeof(mg_translate_ctx_t) == 1928, popup @ 700, popup.open @ 0 of popup.
const MgTranslateCtx = extern struct { raw: [1928]u8 align(4) };
const k_off_trn_popup: usize = 700;

const MgPngCursor = struct {
    data: [*]const u8,
    len: u32,
    pos: u32,
};

extern const k_display_backend_lcd_ra8_glcdc: u8;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) c_int {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_on(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) c_int {
    const Abi = struct {
        extern fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_touch_open(cfg));
}
extern fn ra8_delay_ms(ms: u32) void;
inline fn ra8_sdramc_init() c_int {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
inline fn ra8_touch_read(out_points: *Ra8TouchPoint, max_count: u8, got_count: *u8) c_int {
    const Abi = struct {
        extern fn ra8_touch_read(out_points: *Ra8TouchPoint, max_count: u8, got_count: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(out_points, max_count, got_count));
}
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) c_int {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) c_int {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
inline fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) c_int {
    const Abi = struct {
        extern fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
extern fn display_full_rect(d: *const anyopaque) DisplayRect;
inline fn fw_gfx_init_surface(s: *const Ra8GfxSurface) c_int {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const Ra8GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}

extern fn jof_work_bytes(max_w: u16, max_h: u16, tile_w: u16, tile_h: u16) u32;
fn jof_memstore_sink(ctx: ?*anyopaque, buf: [*]const u8, len: usize) callconv(.c) c_int {
    const Abi = struct {
        extern fn jof_memstore_sink(ctx: ?*anyopaque, buf: [*]const u8, len: usize) callconv(.c) u16;
    };
    return @intCast(Abi.jof_memstore_sink(ctx, buf, len));
}
fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: usize, got: *usize) callconv(.c) c_int {
    const Abi = struct {
        extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: usize, got: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.jof_memstore_pread(ctx, offset, buf, len, got));
}
inline fn jof_produce(cfg: *const JofProduceCfg, out_info: *JofInfo) c_int {
    const Abi = struct {
        extern fn jof_produce(cfg: *const JofProduceCfg, out_info: *JofInfo) callconv(.c) u16;
    };
    return @intCast(Abi.jof_produce(cfg, out_info));
}
inline fn jof_parse(pread: *const anyopaque, ctx: ?*anyopaque, total_size: u64, out_info: *JofInfo) c_int {
    const Abi = struct {
        extern fn jof_parse(pread: *const anyopaque, ctx: ?*anyopaque, total_size: u64, out_info: *JofInfo) callconv(.c) u16;
    };
    return @intCast(Abi.jof_parse(pread, ctx, total_size, out_info));
}
inline fn fw_tile_cache_init(tc: *Ra8TileCache, cfg: *const Ra8TileCacheCfg) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_init(tc: *Ra8TileCache, cfg: *const Ra8TileCacheCfg) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_init(tc, cfg));
}

extern fn mg_reader_init(r: *MgReader, cfg: *const MgReaderCfg) c_int;
extern fn mg_reader_tap(r: *MgReader, x: i32, y: i32) bool;
extern fn mg_reader_render(r: *MgReader) c_int;
extern fn mg_reader_prefetch(r: *MgReader) c_int;
extern fn mg_fnv1a(buf: *const anyopaque, len: u32) u32;
extern fn mg_tile_decode(ctx: ?*anyopaque, key: *const Ra8TileKey, cell: [*]u8, cell_bytes: u32, out_w: *u16, out_h: *u16) c_int;

extern fn mg_translate_fixture_attach(r: *MgReader) bool;
extern fn mg_translate_fixture_ctx() ?*const MgTranslateCtx;
extern fn mg_translate_format_mode_pill(ctx: *const MgTranslateCtx, buf: [*]u8, cap: u32) c_int;
extern fn mg_translate_format_chapter_pill(ctx: *const MgTranslateCtx, buf: [*]u8, cap: u32) c_int;
extern fn mg_translate_format_popup_header(popup: *const anyopaque, buf: [*]u8, cap: u32) c_int;

var s_framebuffer: [@as(usize, k_mg_fb_h) * @as(usize, k_mg_fb_w)]u16 align(64) linksection(".sdram_data") = undefined;
var s_work: [k_mg_work_bytes]u8 linksection(".sdram_data") = undefined;
var s_store_buf: [k_mg_store_bytes]u8 linksection(".sdram_data") = undefined;
var s_cell_mem: [k_mg_cells * k_mg_cell_bytes]u8 linksection(".sdram_data") = undefined;
var s_scratch: [k_mg_scratch]u8 linksection(".sdram_data") = undefined;

var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_store: JofMemstore = undefined;
var s_info: JofInfo = .{};
var s_cache: Ra8TileCache = undefined;
var s_tile_src: MgTileSrc = undefined;
var s_reader: MgReader = undefined;
var s_keys: [k_mg_cells]Ra8TileKey = undefined;
var s_dims: [k_mg_cells]Ra8TileDims = undefined;
var s_meta: [k_mg_cells]Ra8KeycacheCell = undefined;
var s_buckets: [k_mg_buckets]i32 = undefined;
var s_png_cursor: MgPngCursor = .{ .data = &k_mg_png, .len = k_mg_png.len, .pos = 0 };

const s_ra8_panel_ek_ra8d2_timing = Ra8GlcdcTiming{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

const k_mg_display_cfg = DisplayCfg{
    .iface = &k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_mg_fb_w,
    .height_px = k_mg_fb_h,
    .pixfmt = k_display_pixfmt_rgb565,
    .panel_timing = &s_ra8_panel_ek_ra8d2_timing,
};

fn mgPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn mgPrintCstr(buf: []const u8) void {
    const end = std.mem.indexOfScalar(u8, buf, 0) orelse buf.len;
    mgPrint(buf[0..end]);
}

fn mgPanicHalt(msg: []const u8) noreturn {
    mgPrint(msg);
    _ = ra8_board_led_on(k_ra8_board_led_red);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn mgPrintHex(value: u32) void {
    var buf: [k_mg_hex_nibbles]u8 = undefined;
    for (0..k_mg_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_mg_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    mgPrint(&buf);
}

fn mgPrintUint(value_in: u32) void {
    var buf: [k_mg_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_mg_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        mgPrint(buf[n - 1 - i .. n - i]);
    }
}

fn mgBringupClocks() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_mg_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL init\r\n");
}

fn mgBringupPanel() void {
    ra8_delay_ms(k_mg_settle_ms);
    if (ra8_sdramc_init() != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL init\r\n");
    if (display_init(&k_mg_display_cfg, &s_display) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL init\r\n");
    const disp = s_display orelse mgPanicHalt("ereader-manga: FAIL init\r\n");
    if (display_get_framebuffer(disp, &s_fb) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL init\r\n");
    const surface = Ra8GfxSurface{
        .pixels = s_fb.pixels,
        .w = s_fb.width_px,
        .h = s_fb.height_px,
        .stride_bytes = s_fb.stride_bytes,
        .fmt = k_ra8_gfx_format_rgb565,
    };
    if (fw_gfx_init_surface(&surface) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL init\r\n");
}

fn mgBringupTouch() void {
    const cfg = Ra8BoardTouchCfg{
        .max_points = k_mg_touch_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    if (ra8_board_touch_open(&cfg) != k_ra8_ok) {
        mgPrint("ereader-manga: FAIL touch\r\n");
    }
}

fn mgPngPull(ctx: ?*anyopaque, buf: [*]u8, cap: usize, got: *usize) callconv(.c) c_int {
    const c: *MgPngCursor = @ptrCast(@alignCast(ctx orelse return -1));
    const avail: usize = @intCast(c.len - c.pos);
    const take = @min(cap, avail);
    const p: usize = @intCast(c.pos);
    @memcpy(buf[0..take], c.data[p .. p + take]);
    c.pos += @intCast(take);
    got.* = take;
    return k_ra8_ok;
}

fn mgBuildAtlas() bool {
    const need = jof_work_bytes(k_mg_cap_edge, k_mg_cap_edge, k_mg_tile_edge, k_mg_tile_edge);
    if (need == 0 or need > s_work.len) return false;
    s_png_cursor = .{ .data = &k_mg_png, .len = k_mg_png.len, .pos = 0 };
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cfg = JofProduceCfg{
        .pull = mgPngPull,
        .pull_ctx = &s_png_cursor,
        .sink = &jof_memstore_sink,
        .sink_ctx = &s_store,
        .tile_w = k_mg_tile_edge,
        .tile_h = k_mg_tile_edge,
        .codec = k_jof_codec_deflate,
        .max_width = k_mg_cap_edge,
        .max_height = k_mg_cap_edge,
        .work = &s_work,
        .work_cap = s_work.len,
    };
    if (jof_produce(&cfg, &s_info) != k_ra8_ok) return false;
    return jof_parse(&jof_memstore_pread, &s_store, s_store.len, &s_info) == k_ra8_ok;
}

fn mgSetupCache() bool {
    @memset(&s_cache.raw, 0);
    s_tile_src = .{
        .info = &s_info,
        .pread = &jof_memstore_pread,
        .pread_ctx = &s_store,
        .scratch = &s_scratch,
        .scratch_cap = s_scratch.len,
    };
    const cfg = Ra8TileCacheCfg{
        .cell_mem = &s_cell_mem,
        .cell_bytes = k_mg_cell_bytes,
        .cell_count = k_mg_cells,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .bucket_count = k_mg_buckets,
        .decode = &mg_tile_decode,
        .decode_ctx = &s_tile_src,
    };
    return fw_tile_cache_init(&s_cache, &cfg) == k_ra8_ok;
}

fn mgPresent() void {
    const disp = s_display orelse return;
    _ = display_flush(disp, display_full_rect(disp), k_display_refresh_quality);
}

fn mgPrintBanner() void {
    mgPrint("ereader-manga: page ");
    mgPrintUint(s_info.width);
    mgPrint("x");
    mgPrintUint(s_info.height);
    mgPrint(" tiles=");
    mgPrintUint(s_info.tile_count);
    mgPrint(" atlas=");
    mgPrintUint(s_info.total_size);
    mgPrint(" view=0,0 zoom=1:1 crc=");
    mgPrintHex(mg_fnv1a(&s_framebuffer, @sizeOf(@TypeOf(s_framebuffer))));
    mgPrint(" ok\r\n");
}

fn mgPrintTapState() void {
    const trn = mg_translate_fixture_ctx() orelse return;
    var mode_lbl: [k_mg_trn_label_cap]u8 = @splat(0);
    var chap_lbl: [k_mg_trn_label_cap]u8 = @splat(0);
    _ = mg_translate_format_mode_pill(trn, &mode_lbl, mode_lbl.len);
    _ = mg_translate_format_chapter_pill(trn, &chap_lbl, chap_lbl.len);
    mgPrint("ereader-manga: trn mode=");
    mgPrintCstr(&mode_lbl);
    mgPrint(" chap=");
    mgPrintCstr(&chap_lbl);
    if (trn.raw[k_off_trn_popup] != 0) {
        var hdr: [k_mg_trn_label_cap]u8 = @splat(0);
        _ = mg_translate_format_popup_header(&trn.raw[k_off_trn_popup], &hdr, hdr.len);
        mgPrint(" popup=");
        mgPrintCstr(&hdr);
    }
    mgPrint(" crc=");
    mgPrintHex(mg_fnv1a(&s_framebuffer, @sizeOf(@TypeOf(s_framebuffer))));
    mgPrint("\r\n");
}

fn mgPollTouch() void {
    var pt = Ra8TouchPoint{};
    var got: u8 = 0;
    if (ra8_touch_read(&pt, 1, &got) != k_ra8_ok) return;
    if (got > 0) {
        if (mg_reader_tap(&s_reader, pt.x, pt.y)) {
            if (mg_reader_render(&s_reader) == k_ra8_ok) {
                mgPresent();
                mgPrintTapState();
                _ = mg_reader_prefetch(&s_reader);
            }
        }
    }
}

pub fn main() void {
    mgBringupClocks();
    mgPrint("ereader-manga: boot\r\n");
    mgBringupPanel();
    mgBringupTouch();
    if (!mgBuildAtlas()) mgPanicHalt("ereader-manga: FAIL atlas\r\n");
    if (!mgSetupCache()) mgPanicHalt("ereader-manga: FAIL atlas\r\n");
    @memset(&s_reader.raw, 0);
    const rcfg = MgReaderCfg{
        .fb = &s_framebuffer,
        .fb_w = k_mg_fb_w,
        .fb_h = k_mg_fb_h,
        .cache = &s_cache,
        .info = &s_info,
        .image_id = k_mg_image_id,
    };
    if (mg_reader_init(&s_reader, &rcfg) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL atlas\r\n");
    if (mg_reader_render(&s_reader) != k_ra8_ok) mgPanicHalt("ereader-manga: FAIL render\r\n");
    mgPresent();
    mgPrintBanner();
    if (mg_translate_fixture_attach(&s_reader) and mg_reader_render(&s_reader) == k_ra8_ok) {
        mgPresent();
        mgPrintTapState();
    }
    var ticks: u32 = 0;
    while (true) {
        mgPollTouch();
        if ((ticks % k_mg_led_every) == 0) {
            _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        }
        ticks += 1;
        ra8_delay_ms(k_mg_frame_ms);
    }
}
