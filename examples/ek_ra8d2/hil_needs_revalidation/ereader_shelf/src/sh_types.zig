//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared constants, C ABI types, external symbols, and global app state
//! for ereader_shelf.
//! [Ring 6 / App] {World: NS}

pub const std = @import("std");

pub const k_ra8_ok: u32 = 0;
pub const k_ra8_err_invalid_arg: u32 = 0x103;
pub const k_ra8_err_invalid_state: u32 = 0x104;
pub const k_ra8_err_invalid_size: u32 = 0x105;
pub const k_ra8_err_out_of_range: u32 = 0x208;
pub const k_ra8_err_null_ptr: u32 = 0x504;

pub const k_book_nil: u32 = 0xFFFFFFFF;
pub const k_book_format_version: u32 = 1;
pub const k_book_image_gray4: u8 = 0;

pub const k_ra8_box_none: i32 = -1;
pub const k_ra8_box_grid: u8 = 2;
pub const k_ra8_box_leaf: u8 = 3;

pub const k_ra8_gfx_format_rgb565: u8 = 2;
pub const k_display_pixfmt_rgb565: u8 = 0;
pub const k_display_refresh_quality: u8 = 1;
pub const k_display_backlight_mode_binary: u8 = 0;
pub const k_display_backlight_default_active_pct: u8 = 100;

pub const k_ra8_board_pmod2_sci_channel: u8 = 0;
pub const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400000;
pub const k_fw_clock_module_uart: u8 = 2;
pub const k_ra8_fs_attr_directory: u8 = 16;
pub const k_ra8_fs_attr_volume_id: u8 = 8;
pub const k_ra8_fs_mode_read: u8 = 0;
pub const k_ra8_spi_mode_0: u8 = 0;
pub const k_ra8_touch_irq_pin_unset: u8 = 32;
pub const k_ra8_board_sw1: u8 = 0;
pub const k_ra8_board_sw2: u8 = 1;
pub const k_ra8_board_sw_released: u8 = 0;
pub const k_ra8_board_sw_pressed: u8 = 1;

pub const k_ra8_wdt0: u8 = 0;
pub const k_ra8_wdt_timeout_16384: u8 = 3;
pub const k_ra8_wdt_clkdiv_8192: u8 = 8;
pub const k_ra8_wdt_window_start_100: u8 = 3;
pub const k_ra8_wdt_window_end_0: u8 = 3;
pub const k_ra8_wdt_on_expiry_reset: u8 = 1;
pub const k_ra8_wdt_sleep_keep_count: u8 = 0;

pub const k_tinfl_flags: u32 = 5;

pub const k_sh_fb_w: u32 = 1024;
pub const k_sh_fb_h: u32 = 600;
pub const k_sh_glyph_w: u32 = 8;
pub const k_sh_glyph_h: u32 = 16;
pub const k_sh_line_h: u32 = 22;
pub const k_sh_bar_h: u32 = 56;
pub const k_sh_pad: u32 = 24;
pub const k_sh_gap: u32 = 24;
pub const k_sh_card_pad: u32 = 14;
pub const k_sh_thumb_w: u32 = 130;
pub const k_sh_thumb_h: u32 = 195;
pub const k_sh_grid_cols: u32 = 4;
pub const k_sh_toc_row_h: u32 = 40;
pub const k_sh_linebuf: usize = 160;
pub const k_sh_text_cap: usize = 48 * 1024;
pub const k_sh_max_lines: usize = 6144;
pub const k_sh_max_books: usize = 12;
pub const k_sh_thumb_bytes: usize = 150 * 225;
pub const k_sh_name_cap: usize = 128;
pub const k_sh_title_cap: usize = 72;
pub const k_sh_author_cap: usize = 56;
pub const k_sh_uart_baud: u32 = 115200;
pub const k_sh_poll_pts: usize = 5;
pub const k_sh_poll_ms: u32 = 30;
pub const k_sh_dec_base: usize = 10;

pub const k_sh_loupe_w: u32 = 320;
pub const k_sh_loupe_h: u32 = 320;
pub const k_sh_loupe_zoom: u32 = 2;
pub const k_sh_loupe_border: i32 = 2;
pub const k_sh_loupe_hold_ms: u32 = 350;

pub const k_sh_col_bg: u32 = 0x201A14;
pub const k_sh_col_bar: u32 = 0x3A2E22;
pub const k_sh_col_card: u32 = 0xF4ECDF;
pub const k_sh_col_card_hi: u32 = 0xFFF7E0;
pub const k_sh_col_ink: u32 = 0x1A140E;
pub const k_sh_col_sub: u32 = 0x6A5C4A;
pub const k_sh_col_edge: u32 = 0xB7A789;
pub const k_sh_col_sel: u32 = 0xC8762A;
pub const k_sh_col_barfg: u32 = 0xF4ECDF;
pub const k_sh_col_rowhi: u32 = 0xE7DCC6;

pub const ShBookFmt = enum(u8) { rabook = 0, epub = 1, cbz = 2, cbr = 3, cbt = 4 };
pub const ShScreen = enum(u8) { shelf = 0, cover = 1, toc = 2, reader = 3, comic = 4 };
pub const ShCoverAct = enum(u8) { none = 0, read = 1, toc = 2 };

pub const ShLine = extern struct { off: u32 = 0, len: u16 = 0 };
pub const Ra8UiRect = extern struct { x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0 };

pub const BookHeader = extern struct {
    magic: [8]u8 = @splat(0),
    format_version: u32 = 0,
    total_size: u32 = 0,
    flags: u32 = 0,
    title_off: u32 = 0,
    author_off: u32 = 0,
    language_off: u32 = 0,
    identifier_off: u32 = 0,
    cover_image_index: u32 = 0,
    chapter_count: u32 = 0,
    chapter_off: u32 = 0,
    node_count: u32 = 0,
    node_off: u32 = 0,
    attr_count: u32 = 0,
    attr_off: u32 = 0,
    stylesheet_count: u32 = 0,
    stylesheet_off: u32 = 0,
    image_count: u32 = 0,
    image_off: u32 = 0,
    string_off: u32 = 0,
    string_size: u32 = 0,
    image_pool_off: u32 = 0,
    image_pool_size: u32 = 0,
    crc32_val: u32 = 0,
};

pub const BookChapter = extern struct { title_off: u32 = 0, href_off: u32 = 0, root_node: u32 = 0 };
pub const BookImage = extern struct {
    id_off: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
    pixel_format: u8 = 0,
    reserved2: u16 = 0,
    data_off: u32 = 0,
    data_size: u32 = 0,
    raw_size: u32 = 0,
};

pub const BookSrc = extern struct {
    base: ?[*]const u8 = null,
    vm: ?*Ra8Vmem = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u32 = 0,
    hdr: BookHeader = .{},
};

pub const Ra8VmemReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) u32;
pub const Ra8VmemLoaderFn = *const fn (?*anyopaque, u32, u64, [*]u8, u32) callconv(.c) u32;
pub const BookInflateFn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, *usize) callconv(.c) u32;

pub const BookChunked = extern struct {
    file_read: ?Ra8VmemReadFn = null,
    file_ctx: ?*anyopaque = null,
    inflate_cb: ?BookInflateFn = null,
    table: ?[*]const u64 = null,
    table_cap_entries: u32 = 0,
    staging: ?[*]u8 = null,
    staging_cap: u32 = 0,
    payload_off: u64 = 0,
    inflated_total: u64 = 0,
    chunk_bytes: u32 = 0,
    chunk_count: u32 = 0,
};

pub const Ra8VsourceObj = extern struct {
    read: ?Ra8VmemReadFn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const Ra8Vsource = extern struct {
    objs: [*]Ra8VsourceObj = undefined,
    cap: u32 = 0,
    count: u32 = 0,
};

pub const Ra8VmemFrame = extern struct { data: [16]u8 = @splat(0) };
pub const Ra8VmemKey = extern struct { object_id: u32 = 0, offset: u64 = 0 };
pub const Ra8VmemCfg = extern struct {
    frame_mem: [*]u8,
    frame_bytes: u32,
    frame_count: u32,
    meta: [*]Ra8VmemFrame,
    keys: [*]Ra8VmemKey,
    buckets: [*]i32,
    bucket_count: u32,
    loader: Ra8VmemLoaderFn,
    loader_ctx: ?*anyopaque,
    protected_pct: u8 = 0,
};
pub const Ra8Vmem = extern struct { data: [140]u8 = @splat(0) };
pub const Ra8ImgArena = extern struct { base: [*]u8, cap: usize, offset: usize = 0, live: usize = 0 };

pub const Ra8Box = extern struct {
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
    rect: Ra8UiRect = .{},
};

pub const Ra8BoxTree = extern struct { nodes: [*]Ra8Box = undefined, cap: u16 = 0, count: u16 = 0 };

pub const ShEntry = extern struct {
    from_sd: bool = false,
    fmt: ShBookFmt = .rabook,
    blob: ?[*]const u8 = null,
    blob_len: u32 = 0,
    thumb: ?[*]const u8 = null,
    thumb_len: u32 = 0,
    thumb_w: u16 = 0,
    thumb_h: u16 = 0,
    sd_name: [k_sh_name_cap]u8 = @splat(0),
    title: [k_sh_title_cap]u8 = @splat(0),
    author: [k_sh_author_cap]u8 = @splat(0),
};

pub const ShState = extern struct {
    screen: ShScreen = .shelf,
    selected: u16 = 0,
    book_count: u16 = 0,
    sd_ready: bool = false,
    entry: [k_sh_max_books]ShEntry = @splat(.{}),
    open_fmt: ShBookFmt = .rabook,
    book_src: BookSrc = .{},
    chapter: u32 = 0,
    chapter_count: u32 = 0,
    page: u32 = 0,
    chap_pages: u32 = 0,
    toc_scroll: i32 = 0,
    comic_page: u32 = 0,
    comic_count: u32 = 0,
    comic_rtl: bool = false,
    loupe_active: bool = false,
    loupe_cx: i32 = 0,
    loupe_cy: i32 = 0,
    touch_down_ms: u32 = 0,
    touch_down_x: i32 = 0,
    touch_down_y: i32 = 0,
    text_len: usize = 0,
    line_count: u32 = 0,
    text: [k_sh_text_cap]u8 = @splat(0),
    lines: [k_sh_max_lines]ShLine = @splat(.{}),
    card_rect: [k_sh_max_books]Ra8UiRect = @splat(.{}),
    thumb: [k_sh_max_books][k_sh_thumb_bytes]u8 = @splat(@splat(0)),
    thumb_w: [k_sh_max_books]u16 = @splat(0),
    thumb_h: [k_sh_max_books]u16 = @splat(0),
};

pub const ShComicProbe = extern struct { ok: bool = false, pages: u32 = 0, w: i32 = 0, h: i32 = 0, crc: u32 = 0 };
pub const LibraryBook = extern struct { blob: ?[*]const u8, len: u32, thumb: ?[*]const u8, thumb_len: u32, thumb_w: u16, thumb_h: u16, title: [*:0]const u8, author: [*:0]const u8 };
pub const ComicPage = extern struct { name_off: u32 = 0, name_len: u16 = 0, extractable: u8 = 0, rar_method: u8 = 0, zip_index: u32 = 0, data_off: u64 = 0, pack_size: u64 = 0, raw_size: u64 = 0 };
pub const ComicT = extern struct { bytes: [169408]u8 = @splat(0) };
pub const EpubBook = extern struct { bytes: [233424]u8 = @splat(0) };
pub const EpubMetadata = extern struct { title: ?[*:0]const u8 = null, author: ?[*:0]const u8 = null, language: ?[*:0]const u8 = null, identifier: ?[*:0]const u8 = null };
pub const EpubTocEntry = extern struct { title: [128]u8 = @splat(0), href: [192]u8 = @splat(0), depth: u8 = 0 };
pub const EpubStreamFsCtx = extern struct { file: ?*anyopaque = null };
pub const Ra8GfxFont = extern struct { bytes: [12]u8 };
pub const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
pub const DisplayRect = extern struct { x: u16 = 0, y: u16 = 0, w: u16 = 0, h: u16 = 0 };
pub const DisplayCfg = extern struct { iface: *const anyopaque, framebuffer: *anyopaque, framebuffer_bytes: u32, width_px: u16, height_px: u16, pixfmt: u8, _pad: [3]u8 = @splat(0), panel_timing: *const anyopaque };
pub const Ra8GlcdcTiming = extern struct { h_active: u16, h_front: u16, h_back: u16, h_sync: u16, v_active: u16, v_front: u16, v_back: u16, v_sync: u16 };
pub const DisplayBacklight = extern struct { bytes: [24]u8 = @splat(0) };
pub const DisplayBacklightPolicy = extern struct { bytes: [20]u8 = @splat(0) };
pub const DisplayBacklightPolicyDecision = extern struct { bytes: [4]u8 = @splat(0) };
pub const DisplayBacklightCfg = extern struct { pwm: ?*const anyopaque = null, set_enable: ?*const fn (?*anyopaque, u8) callconv(.c) u32 = null, ctx: ?*anyopaque = null, pwm_period_ticks: u32 = 0, mode: u8 = 0, pwm_ch: u8 = 0, pwm_polarity: u8 = 0, reserved: u8 = 0 };
pub const DisplayBacklightPolicyCfg = extern struct { dim_after_ms: u32 = 0, off_after_ms: u32 = 0, active_pct: u8 = 0, dimmed_pct: u8 = 0, supports_dim: u8 = 0, reserved: u8 = 0 };
pub const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
pub const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
pub const Ra8BoardTouchCfg = extern struct { max_points: u8 = 0, irq_pin: u8 = 0 };
pub const Ra8TouchPoint = extern struct { x: u16 = 0, y: u16 = 0, track_id: u8 = 0, pressure: u8 = 0 };
pub const Ra8WdtCfg = extern struct { timeout: u8 = 0, clock_div: u8 = 0, window_start: u8 = 0, window_end: u8 = 0, on_expiry: u8 = 0, stop_in_sleep: u8 = 0 };
pub const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
pub const Ra8SciSpiCfg = extern struct { baud_hz: u32 = 0, pclk_hz: u32 = 0, mode: u8 = 0, lsb_first: bool = false };
pub const Ra8SdmmcSpiTransport = extern struct { set_clock: *const fn (?*anyopaque, u32) callconv(.c) u32, cs: *const fn (?*anyopaque, bool) callconv(.c) u32, xfer: *const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) u32, ctx: ?*anyopaque = null };
pub const Ra8FsBackend = extern struct { bytes: [20]u8 = @splat(0) };
pub const TinflDecompressor = extern struct { m_state: u32 = 0, m_reserved: u32 = 0, pad: [5119]u64 = @splat(0) };

pub var g_sh: ShState = .{};
pub var s_framebuffer: [k_sh_fb_h * k_sh_fb_w]u16 align(64) linksection(".sdram_data") = undefined;
var s_tinfl: TinflDecompressor = .{};

extern fn fw_inflate_step(r: *TinflDecompressor, in_buf: [*]const u8, in_buf_size: *usize, out_buf_start: [*]u8, out_buf_next: [*]u8, out_buf_size: *usize, decomp_flags: u32) callconv(.c) i32;

pub fn shInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, out_len: *usize) callconv(.c) u32 {
    const s = src orelse return k_ra8_err_null_ptr;
    const d = dst orelse return k_ra8_err_null_ptr;
    s_tinfl.m_state = 0;
    var in_n: usize = src_len;
    var out_n: usize = dst_cap;
    const d_bytes: [*]u8 = @ptrCast(d);
    if (fw_inflate_step(&s_tinfl, @ptrCast(s), &in_n, d_bytes, d_bytes, &out_n, k_tinfl_flags) != 0) {
        return k_ra8_err_invalid_size;
    }
    out_len.* = out_n;
    return k_ra8_ok;
}

pub fn shFbPixels() [*]u16 {
    return &s_framebuffer;
}

pub fn cStrLen(s: [*:0]const u8) usize {
    var n: usize = 0;
    while (s[n] != 0) : (n += 1) {}
    return n;
}

pub fn cStrCopy(dst: []u8, src: ?[*:0]const u8) void {
    if (dst.len == 0) return;
    const p = src orelse {
        dst[0] = 0;
        return;
    };
    var i: usize = 0;
    while (i + 1 < dst.len and p[i] != 0) : (i += 1) dst[i] = p[i];
    dst[i] = 0;
}

pub fn cBytesCopy(dst: [*]u8, src: [*]const u8, n: usize) void {
    for (0..n) |i| dst[i] = src[i];
}

pub extern const fw_gfx_font_8x16: Ra8GfxFont;
pub inline fn fw_gfx_init(framebuffer: ?*anyopaque, width: u16, height: u16, pixfmt: u8) u32 {
    const Abi = struct {
        extern fn fw_gfx_init(framebuffer: ?*anyopaque, width: u16, height: u16, pixfmt: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init(framebuffer, width, height, pixfmt));
}
pub inline fn fw_gfx_clear(color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
pub inline fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) u32 {
    const Abi = struct {
        extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_rect(x, y, w, h, color, filled));
}
pub inline fn fw_gfx_text_out(x: i32, y: i32, text: [*:0]const u8, font: *const Ra8GfxFont, fg: u32, bg: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, text: [*:0]const u8, font: *const Ra8GfxFont, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, text, font, fg, bg));
}
pub inline fn fw_gfx_blit_gray8(src: [*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) u32 {
    const Abi = struct {
        extern fn fw_gfx_blit_gray8(src: [*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_blit_gray8(src, w, h, dst_x, dst_y));
}
pub inline fn fw_gfx_blit_gray4_zoom(src: [*]const u8, src_w: i32, src_h: i32, sx: i32, sy: i32, w: i32, h: i32, zoom: i32, dst_x: i32, dst_y: i32) u32 {
    const Abi = struct {
        extern fn fw_gfx_blit_gray4_zoom(src: [*]const u8, src_w: i32, src_h: i32, sx: i32, sy: i32, w: i32, h: i32, zoom: i32, dst_x: i32, dst_y: i32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_blit_gray4_zoom(src, src_w, src_h, sx, sy, w, h, zoom, dst_x, dst_y));
}
pub inline fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) u32 {
    const Abi = struct {
        extern fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_set_clip(x, y, w, h));
}
pub inline fn fw_gfx_reset_clip() u32 {
    const Abi = struct {
        extern fn fw_gfx_reset_clip() callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_reset_clip());
}
pub extern fn ra8_time_ms() callconv(.c) u32;
pub extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
pub extern fn ra8_img_decode_blit(arena: *Ra8ImgArena, bytes: [*]const u8, len: usize, dst_x: i32, dst_y: i32, box_w: i32, box_h: i32, out_w: ?*i32, out_h: ?*i32) callconv(.c) u32;
