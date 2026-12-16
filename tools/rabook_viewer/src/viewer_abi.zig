//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI, constants, and cross-unit declarations for `tools/rabook_viewer`.
//! Zero libc/POSIX/OS imports so portable reader core modules remain bare-metal clean.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");
const fw_jof = @import("fw_jof");
const fw_book = @import("fw_book");
const fw_epub = @import("fw_epub");
const fw_unarch = @import("fw_unarch");

pub const k_c_max_align: usize = @max(@alignOf(u64), @alignOf(c_longdouble));

// ---- Error codes (libs/fw_core) --------------------------------------------
pub const ra8_err_t = fw_core.err.ra8_err_t;
pub const k_ra8_ok = fw_core.err.k_ra8_ok;
pub const k_ra8_fail = fw_core.err.k_ra8_fail;
pub const k_ra8_err_no_mem = fw_core.err.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = fw_core.err.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = fw_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
pub const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
pub const k_ra8_err_comm_error = fw_core.err.k_ra8_err_comm_error;
pub const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;

// ---- Shared core/mem/imgdec/io re-exports ----------------------------------
pub const ra8_decomp_limits_t = fw_core.decomp.Limits;
pub const ra8_decomp_limits_default = fw_core.decomp.abi.ra8_decomp_limits_default;
pub const ra8_decomp_check_declared = fw_core.decomp.abi.ra8_decomp_check_declared;

pub const ra8_log_byte_sink_fn_t = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(sink: ?ra8_log_byte_sink_fn_t, ctx: ?*anyopaque) callconv(.c) void;
pub const mz_uint8 = u8;

pub const fw_arena_t = fw_mem.arena.Arena;
pub const fw_arena_carve = fw_mem.abi.fw_arena_carve;
pub extern fn fw_arena_carve_remaining(arena: ?*fw_arena_t, alignment: u32, out_ptr: ?*?*anyopaque, out_bytes: ?*u32) callconv(.c) ra8_err_t;

pub const fw_keycache_cell_t = fw_mem.keycache.Cell;
pub const ra8_tile_key_t = fw_mem.tile_cache.Key;
pub const ra8_tile_dims_t = fw_mem.tile_cache.Dims;
pub const fw_tile_cache_t = fw_mem.Tiles;
pub const fw_tile_cache_cfg_t = fw_mem.tile_cache.Cfg;
pub const fw_tile_cache_init = fw_mem.abi.fw_tile_cache_init;

pub const fw_imgdec_name_t = fw_imgdec.abi.Name;
pub const k_ra8_imgdec_format_none = fw_imgdec.Format.none;
pub const k_ra8_imgdec_format_png = fw_imgdec.Format.png;
pub const k_ra8_imgdec_format_bmp = fw_imgdec.Format.bmp;
pub const k_ra8_imgdec_sniff_bytes = fw_imgdec.vocab.Limits.sniff_bytes;
pub extern fn fw_imgdec_identify(bytes: ?[*]const u8, byte_count: u32, out: ?*fw_imgdec_name_t) callconv(.c) ra8_err_t;

pub const ra8_img_arena_t = fw_imgdec.abi.Scratch;
pub extern fn ra8_img_arena_bind(arena: ?*ra8_img_arena_t) callconv(.c) void;
pub extern fn ra8_img_arena_unbind() callconv(.c) void;
pub extern fn ra8_stbtt_alloc_high_water() callconv(.c) usize;

pub const ra8_io_stream_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};
pub const ra8_io_stream_ram_state_t = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};
pub extern fn ra8_io_stream_puts(s: ?*ra8_io_stream_t, str: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_putc(s: ?*ra8_io_stream_t, c: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_u32(s: ?*ra8_io_stream_t, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_u64(s: ?*ra8_io_stream_t, value: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_hex(s: ?*ra8_io_stream_t, value: u32, min_digits: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_init(s: ?*ra8_io_stream_t, state: ?*ra8_io_stream_ram_state_t, buf: ?[*]u8, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_used(state: ?*const ra8_io_stream_ram_state_t, out_used: ?*u32) callconv(.c) ra8_err_t;

// ---- fw_fmt_source_t (libs/fw_fmt) -----------------------------------------
pub const fw_fmt_pread_fn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) ra8_err_t;
pub const fw_fmt_source_validate_fn = *const fn (ctx: ?*anyopaque, expected_size: u64) callconv(.c) ra8_err_t;
pub const fw_fmt_source_t = extern struct {
    read_at: ?fw_fmt_pread_fn = null,
    validate: ?fw_fmt_source_validate_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

// ---- fw_gfx (libs/fw_gfx) --------------------------------------------------
pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_max_dim: u16 = 4096;
pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;

// ---- fw_fonts --------------------------------------------------------------
pub extern const g_ra8_font_literata_latin1: u8;
pub extern const g_ra8_font_literata_latin1_len: c_uint;

// ---- fw_jof & fw_longstrip -------------------------------------------------
pub const jof_info_t = fw_jof.Info;
pub const k_jof_codec_raw: u8 = 0;
pub extern fn jof_parse(pread: ?fw_jof.PreadFn, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*jof_info_t) callconv(.c) ra8_err_t;
pub extern fn jof_stored_bound(raw_bytes: u32) callconv(.c) u32;

pub const longstrip_blit_fn = ?*const fn (?*anyopaque, ?*const u8, u16, u16, u8, i32, i32) callconv(.c) ra8_err_t;
pub const longstrip_decode_ctx_t = extern struct {
    pread: ?fw_jof.PreadFn = null,
    pread_ctx: ?*anyopaque = null,
    info: jof_info_t = .{},
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};
pub const longstrip_cfg_t = extern struct {
    pread: ?fw_jof.PreadFn = null,
    pread_ctx: ?*anyopaque = null,
    atlas_size: u64 = 0,
    cache: ?*fw_tile_cache_t = null,
    image_id: u32 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};
pub const longstrip_t = extern struct {
    info: jof_info_t = .{},
    canvas_w: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    band_count: u16 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    scroll_y: i32 = 0,
    max_scroll: i32 = 0,
    velocity: i32 = 0,
    cache: ?*fw_tile_cache_t = null,
    image_id: u32 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};
pub const longstrip_render_stats_t = extern struct {
    bands_drawn: u16 = 0,
    skipped: u16 = 0,
    covered_rows: u32 = 0,
};
pub extern fn longstrip_tile_decode(ctx: ?*anyopaque, key: ?*const ra8_tile_key_t, cell: ?[*]u8, cell_bytes: u32, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
pub extern fn longstrip_open(wt: ?*longstrip_t, cfg: ?*const longstrip_cfg_t) callconv(.c) ra8_err_t;
pub extern fn longstrip_set_viewport(wt: ?*longstrip_t, viewport_w: u16, viewport_h: u16) callconv(.c) ra8_err_t;
pub extern fn longstrip_scroll_by(wt: ?*longstrip_t, delta: i32) callconv(.c) ra8_err_t;
pub extern fn longstrip_render(wt: ?*longstrip_t, stats: ?*longstrip_render_stats_t) callconv(.c) ra8_err_t;

// ---- fw_comic --------------------------------------------------------------
pub const k_comic_kind_none: u8 = 0;
pub const k_comic_zip_bytes: usize = 256;
pub const k_ra8_rar5_nc: usize = 306;
pub const k_ra8_rar5_max_filters: usize = 16;
pub const k_ra8_rar5_refill_bytes: usize = 512;
pub const k_ra8_rar5_delta_scratch: usize = 512;
pub const k_ra8_rar5_old_dist: usize = 4;

pub const comic_read_fn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;
pub const comic_page_t = extern struct {
    name_off: u32 = 0,
    name_len: u16 = 0,
    extractable: u8 = 0,
    rar_method: u8 = 0,
    zip_index: u32 = 0,
    data_off: u64 = 0,
    pack_size: u64 = 0,
    raw_size: u64 = 0,
};
pub const comic_stream_t = extern struct {
    read: ?comic_read_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};
pub const fw_rar_t = extern struct {
    read: ?comic_read_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    first_off: u64 = 0,
    version: u8 = 0,
};
pub const fw_rar5_dtab_t = extern struct {
    len: [16]u32 = @splat(0),
    pos: [16]u32 = @splat(0),
    num: [k_ra8_rar5_nc]u16 = @splat(0),
    max: u16 = 0,
};
pub const fw_rar5_filter_t = extern struct {
    start: u64 = 0,
    len: u32 = 0,
    type: u8 = 0,
    channels: u8 = 0,
};
pub const fw_rar5_state_t = extern struct {
    bd: fw_rar5_dtab_t = .{},
    ld: fw_rar5_dtab_t = .{},
    dd: fw_rar5_dtab_t = .{},
    ldd: fw_rar5_dtab_t = .{},
    rd: fw_rar5_dtab_t = .{},
    rar: ?*const fw_rar_t = null,
    base: u64 = 0,
    packlen: u64 = 0,
    fetched: u64 = 0,
    consumed: u64 = 0,
    acc: u64 = 0,
    nbits: u32 = 0,
    refill: [k_ra8_rar5_refill_bytes]u8 = @splat(0),
    refill_len: u32 = 0,
    refill_pos: u32 = 0,
    overrun: bool = false,
    old_dist: [k_ra8_rar5_old_dist]u64 = @splat(0),
    last_length: u32 = 0,
    tables_ready: bool = false,
    filters: [k_ra8_rar5_max_filters]fw_rar5_filter_t = @splat(.{}),
    filter_count: u16 = 0,
    delta: [k_ra8_rar5_delta_scratch]u8 = @splat(0),
};
pub const comic_t = extern struct {
    read: ?comic_read_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    pages: ?[*]comic_page_t = null,
    page_cap: u32 = 0,
    page_count: u32 = 0,
    names: ?[*]u8 = null,
    names_cap: u32 = 0,
    names_len: u32 = 0,
    stream: comic_stream_t = .{},
    rar: fw_rar_t = .{},
    rar5_state: fw_rar5_state_t = .{},
    tar: fw_unarch.Tar = .{},
    kind: u8 = k_comic_kind_none,
    zip_active: u8 = 0,
    zip_storage: [k_comic_zip_bytes]u8 align(k_c_max_align) = @splat(0),
    miniz_arena: fw_epub.EpubMinizArena = .{},
    miniz_workspace: fw_epub.EpubMinizWorkspace = .{},
};
pub extern fn comic_open(c: ?*comic_t, read: ?comic_read_fn, ctx: ?*anyopaque, size: u64, pages: ?[*]comic_page_t, page_cap: u32, names: ?[*]u8, names_cap: u32) callconv(.c) ra8_err_t;
pub extern fn comic_page_info(c: ?*const comic_t, page: u32, name_buf: ?[*]u8, name_cap: u16, out_name_len: ?*u16, out_raw_size: ?*u64, out_extractable: ?*u8) callconv(.c) ra8_err_t;
pub extern fn comic_page_read(c: ?*comic_t, page: u32, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) ra8_err_t;
pub extern fn comic_close(c: ?*comic_t) callconv(.c) ra8_err_t;
pub inline fn comic_page_count(c_ptr: ?*const comic_t) u32 {
    const c = c_ptr orelse return 0;
    if (c.kind == k_comic_kind_none) return 0;
    return c.page_count;
}

// ---- fw_epub ---------------------------------------------------------------
pub const epub_book_t = fw_epub.EpubBook;
pub const epub_stream_media_t = fw_epub.EpubStreamMedia;
pub const epub_metadata_t = fw_epub.EpubMetadata;
pub extern fn epub_open_streamed(media: ?*const epub_stream_media_t, path: ?[*:0]const u8, out_book: ?*epub_book_t) callconv(.c) ra8_err_t;
pub const epub_close = fw_epub.epub_close;
pub extern fn epub_get_chapter_count(book: ?*const epub_book_t, out_count: ?*u16) callconv(.c) ra8_err_t;
pub extern fn epub_get_metadata(book: ?*const epub_book_t, out_meta: ?*epub_metadata_t) callconv(.c) ra8_err_t;
pub extern fn epub_load_chapter(book: ?*epub_book_t, idx: u16, out_xhtml: ?[*]u8, max_len: usize, got_len: ?*usize) callconv(.c) ra8_err_t;

// ---- fw_book ---------------------------------------------------------------
pub const book_header_t = fw_book.BookHeader;
pub const book_chapter_t = fw_book.BookChapter;
pub const book_node_t = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    attr_count: u16 = 0,
    name_off: u32 = 0,
    text_off: u32 = 0,
    first_attr: u32 = 0,
    first_child: u32 = 0,
    next_sibling: u32 = 0,
};
pub const k_book_format_version: u32 = 1;
pub const k_book_container_magic_len: usize = 4;
pub const k_book_container_header_len: usize = 24;
pub const k_book_nil: u32 = 0xFFFF_FFFF;
pub const k_book_flag_rtl: u32 = 1;
pub const k_book_node_element: u8 = 0;
pub const k_book_node_text: u8 = 1;
pub const book_inflate_fn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, ?*usize) callconv(.c) ra8_err_t;
pub extern fn book_validate(base: ?*const anyopaque, size: usize) callconv(.c) ra8_err_t;
pub extern fn book_open(file: ?*const anyopaque, file_len: usize, inflate: ?book_inflate_fn, scratch: ?*anyopaque, scratch_cap: usize, out_base: ?*?*const anyopaque, out_size: ?*usize) callconv(.c) ra8_err_t;
pub extern fn book_chapter_to_xhtml(base: ?*const anyopaque, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t;

pub inline fn book_header(base: ?*const anyopaque) *const book_header_t {
    return @ptrCast(@alignCast(base));
}
pub inline fn book_is_rtl(base: ?*const anyopaque) bool {
    return (book_header(base).flags & k_book_flag_rtl) != 0;
}
pub inline fn book_string(base: ?*const anyopaque, off: u32) [*:0]const u8 {
    const bytes: [*]const u8 = @ptrCast(base);
    return @ptrCast(bytes + book_header(base).string_off + off);
}

// ---- fw_reflow -------------------------------------------------------------
pub const k_reflow_max_tokens = 4096;
pub const k_reflow_text_pool_bytes = 65536;
pub const k_reflow_max_glyphs = 32768;
pub const k_reflow_max_pages = 256;
pub const k_reflow_max_images = 64;
pub const k_reflow_max_links = 255;
pub const k_reflow_max_link_rects = 512;
pub const k_reflow_max_anchors = 256;
pub const k_reflow_max_faces = 8;
pub const k_ra8_css_max_rules = 128;
pub const k_ra8_css_max_faces = 16;
pub const k_ra8_css_max_anc = 4;
pub const k_ra8_css_name_pool = 2048;

pub const ReflowToken = extern struct {
    kind: u8,
    tag: u8,
    style: u8,
    reserved: u8,
    text_off: u32,
    text_len: u32,
    color: u32,
    css_font_px: u16,
    reserved16: u16,
};
pub const ReflowGlyph = extern struct {
    x: i32,
    y: i32,
    cp: i32,
    color: u32,
    font_px: u16,
    style: u8,
    reserved: u8,
};
pub const ReflowPage = extern struct {
    glyph_first: u32,
    glyph_count: u32,
};
pub const ReflowImageBox = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    src_off: u32,
    src_len: u32,
    page_index: u32,
    reserved: u32,
};
pub const ReflowLinkTarget = extern struct { href_off: u32, href_len: u32 };
pub const ReflowLinkRect = extern struct { x: i32, y: i32, w: i32, h: i32, target: u32, page_index: u32 };
pub const ReflowAnchor = extern struct { id_off: u32, id_len: u32, page_index: u32, y: i32 };
pub const ReflowFace = extern struct { blob: ?[*]const u8, len: usize, css_face_idx: u8, pad8: [7]u8 };
pub const CssAnc = extern struct { tag: u8, pad8: u8, class_off: u16, class_len: u16, id_off: u16, id_len: u16 };
pub const CssStyle = extern struct { set: u8, style: u8, @"align": u8, font_unit: u8, color: u32, font_val: u16, display: u8, pad: u8, family_off: u16, family_len: u16 };
pub const CssRule = extern struct { sel_tag: u8, anc_count: u8, class_off: u16, class_len: u16, id_off: u16, id_len: u16, order: u16, anc: [k_ra8_css_max_anc]CssAnc, decl: CssStyle };
pub const CssFontFace = extern struct { family_off: u16, family_len: u16, src_off: u16, src_len: u16, weight_bold: u8, style_italic: u8, pad: u16 };
pub const CssSheet = extern struct {
    rules: [k_ra8_css_max_rules]CssRule,
    faces: [k_ra8_css_max_faces]CssFontFace,
    rule_count: u16,
    face_count: u16,
    next_order: u16,
    names_used: u16,
    names: [k_ra8_css_name_pool]u8,
};
pub const reflow_t = extern struct {
    viewport_w: u16,
    viewport_h: u16,
    font_px: u16,
    reserved16: u16,
    body_color: u32,
    link_color: u32,
    font_data: ?[*]const u8,
    font_len: usize,
    faces: [k_reflow_max_faces]ReflowFace,
    face_count: u8,
    xhtml_buf: ?[*]const u8,
    xhtml_len: usize,
    tokens: [k_reflow_max_tokens]ReflowToken,
    token_count: u32,
    text_pool: [k_reflow_text_pool_bytes]u8,
    text_pool_used: u32,
    glyphs: [k_reflow_max_glyphs]ReflowGlyph,
    glyph_count: u32,
    pages: [k_reflow_max_pages]ReflowPage,
    page_count: u32,
    img_loader: ?*const anyopaque,
    img_loader_ctx: ?*anyopaque,
    img_arena: ?*anyopaque,
    css_loader: ?*const anyopaque,
    css_loader_ctx: ?*anyopaque,
    image_boxes: [k_reflow_max_images]ReflowImageBox,
    image_box_count: u32,
    link_targets: [k_reflow_max_links]ReflowLinkTarget,
    link_target_count: u32,
    link_rects: [k_reflow_max_link_rects]ReflowLinkRect,
    link_rect_count: u32,
    anchors: [k_reflow_max_anchors]ReflowAnchor,
    anchor_count: u32,
    css: CssSheet,
    glyph_atlas: ?*anyopaque,
    in_use: u8,
    reserved8: [3]u8,
};

const raw_reflow = struct {
    extern fn reflow_init(vw: u16, vh: u16, font_data: ?[*]const u8, font_len: usize, font_px: u16, body_color: u32, link_color: u32, out_engine: ?*reflow_t) callconv(.c) c_int;
    extern fn reflow_close(engine: ?*reflow_t) callconv(.c) c_int;
    extern fn reflow_layout_chapter(engine: ?*reflow_t, xhtml_buf: ?[*]const u8, xhtml_len: usize, out_total_pages: ?*u32) callconv(.c) c_int;
    extern fn reflow_render_page(engine: ?*const reflow_t, page_idx: u32, framebuffer: ?*anyopaque) callconv(.c) c_int;
    extern fn ra8_img_probe_size(bytes: ?[*]const u8, len: usize, out_w: ?*i32, out_h: ?*i32) callconv(.c) c_int;
    extern fn ra8_img_decode_blit(arena: ?*ra8_img_arena_t, bytes: ?[*]const u8, len: usize, dst_x: i32, dst_y: i32, box_w: i32, box_h: i32, out_w: ?*i32, out_h: ?*i32) callconv(.c) c_int;
};
inline fn errFromCInt(rc: c_int) ra8_err_t {
    return if (rc < 0) k_ra8_fail else @truncate(@as(u32, @bitCast(rc)));
}
pub inline fn reflow_init(vw: u16, vh: u16, font_data: ?[*]const u8, font_len: usize, font_px: u16, body_color: u32, link_color: u32, out_engine: ?*reflow_t) ra8_err_t {
    return errFromCInt(raw_reflow.reflow_init(vw, vh, font_data, font_len, font_px, body_color, link_color, out_engine));
}
pub inline fn reflow_close(engine: ?*reflow_t) ra8_err_t {
    return errFromCInt(raw_reflow.reflow_close(engine));
}
pub inline fn reflow_layout_chapter(engine: ?*reflow_t, xhtml_buf: ?[*]const u8, xhtml_len: usize, out_total_pages: ?*u32) ra8_err_t {
    return errFromCInt(raw_reflow.reflow_layout_chapter(engine, xhtml_buf, xhtml_len, out_total_pages));
}
pub inline fn reflow_render_page(engine: ?*const reflow_t, page_idx: u32, framebuffer: ?*anyopaque) ra8_err_t {
    return errFromCInt(raw_reflow.reflow_render_page(engine, page_idx, framebuffer));
}
pub inline fn ra8_img_probe_size(bytes: ?[*]const u8, len: usize, out_w: ?*i32, out_h: ?*i32) ra8_err_t {
    return errFromCInt(raw_reflow.ra8_img_probe_size(bytes, len, out_w, out_h));
}
pub inline fn ra8_img_decode_blit(arena: ?*ra8_img_arena_t, bytes: ?[*]const u8, len: usize, dst_x: i32, dst_y: i32, box_w: i32, box_h: i32, out_w: ?*i32, out_h: ?*i32) ra8_err_t {
    return errFromCInt(raw_reflow.ra8_img_decode_blit(arena, bytes, len, dst_x, dst_y, box_w, box_h, out_w, out_h));
}

// ---- tinfl / tdefl (fw_deflate) --------------------------------------------
pub const tinfl_decompressor = extern struct {
    state: [40960]u8 align(8) = @splat(0),
};
pub const tdefl_compressor = extern struct {
    state: [229376]u8 align(8) = @splat(0),
};
pub const TINFL_FLAG_PARSE_ZLIB_HEADER: u32 = 1;
pub const TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF: u32 = 4;
pub const TINFL_STATUS_DONE: i32 = 0;
pub extern fn tinfl_decompress(r: ?*tinfl_decompressor, in_buf_next: ?[*]const u8, in_buf_size: ?*usize, out_buf_start: ?[*]u8, out_buf_next: ?[*]u8, out_buf_size: ?*usize, decomp_flags: u32) callconv(.c) i32;

// ---- Viewer public & internal ABI (former inc/ra8_viewer_*.h) --------------
pub const k_ra8_viewer_fb_width: u16 = 720;
pub const k_ra8_viewer_fb_height: u16 = 1080;

pub const ra8_viewer_format_t = u32;
pub const k_ra8_viewer_format_unknown: ra8_viewer_format_t = 0;
pub const k_ra8_viewer_format_jof: ra8_viewer_format_t = 1;
pub const k_ra8_viewer_format_comic: ra8_viewer_format_t = 2;
pub const k_ra8_viewer_format_comic_wrap: ra8_viewer_format_t = 3;
pub const k_ra8_viewer_format_epub: ra8_viewer_format_t = 4;
pub const k_ra8_viewer_format_rabook: ra8_viewer_format_t = 5;

pub const ra8_viewer_reader_engine_t = u32;
pub const k_ra8_viewer_engine_jof: ra8_viewer_reader_engine_t = 1;
pub const k_ra8_viewer_engine_comic: ra8_viewer_reader_engine_t = 2;
pub const k_ra8_viewer_engine_reflow: ra8_viewer_reader_engine_t = 3;

pub const k_viewer_jof_cells: u32 = 1;
pub const k_viewer_jof_buckets: u32 = 64;
pub const k_viewer_layout_version: u32 = 0x5657_0003;
pub const k_viewer_background: u32 = 0x00FF_FFFF;
pub const k_viewer_white_byte: u8 = 0xFF;

pub const k_viewer_reflow_page_cap: u32 = 2048;
pub const k_viewer_reflow_xhtml_bytes: u32 = 512 * 1024;
pub const k_viewer_reflow_file_bytes: u32 = 4 * 1024 * 1024;
pub const k_viewer_reflow_book_bytes: u32 = 8 * 1024 * 1024;
pub const k_viewer_reflow_font_px: u16 = 24;
pub const k_viewer_reflow_body_color: u32 = 0xFF10_1010;
pub const k_viewer_reflow_link_color: u32 = 0xFF2A_52BE;

pub const k_viewer_comic_page_cap: u32 = 8192;
pub const k_viewer_comic_name_bytes: u32 = 512 * 1024;
pub const k_viewer_comic_page_bytes: u32 = 4 * 1024 * 1024;
pub const k_viewer_comic_arena_bytes: u32 = 8 * 1024 * 1024;

pub const ra8_viewer_reader_requirements_t = extern struct {
    required_bytes: usize = 0,
    required_alignment: usize = 0,
    framebuffer_bytes: usize = 0,
    dimensions_bytes: usize = 0,
    cell_bytes: usize = 0,
    scratch_bytes: usize = 0,
    comic_pages_bytes: usize = 0,
    comic_names_bytes: usize = 0,
    comic_page_bytes: usize = 0,
    comic_arena_bytes: usize = 0,
    reflow_epub_bytes: usize = 0,
    reflow_engine_bytes: usize = 0,
    reflow_pages_bytes: usize = 0,
    reflow_xhtml_bytes: usize = 0,
    reflow_file_bytes: usize = 0,
    reflow_book_bytes: usize = 0,
    tile_count: u32 = 0,
    engine: u32 = 0,
    layout_version: u32 = 0,
};

pub const ra8_viewer_workspace_report_t = extern struct {
    required_bytes: usize = 0,
    supplied_bytes: usize = 0,
};

pub const ra8_viewer_book_metadata_t = extern struct {
    title: [*:0]const u8 = "",
    author: [*:0]const u8 = "",
    language: [*:0]const u8 = "",
    identifier: [*:0]const u8 = "",
    chapter_count: u32 = 0,
    page_count: u32 = 0,
    is_rtl: bool = false,
};

pub const viewer_file_ctx_t = extern struct {
    size: u64 = 0,
    fd: c_int = -1,
    is_open: bool = false,
};

pub const viewer_source_close_fn = *const fn (?*anyopaque) callconv(.c) void;

pub const viewer_jof_t = extern struct {
    dctx: longstrip_decode_ctx_t = .{},
    cache: fw_tile_cache_t = std.mem.zeroes(fw_tile_cache_t),
    strip: longstrip_t = .{},
    cells: ?[*]u8 = null,
    meta: ?[*]fw_keycache_cell_t = null,
    keys: ?[*]ra8_tile_key_t = null,
    dims: ?[*]ra8_tile_dims_t = null,
    buckets: ?[*]i32 = null,
    scratch: ?[*]u8 = null,
    cell_cap: usize = 0,
    scratch_cap: usize = 0,
    viewport_h: u32 = 0,
    x_off: i32 = 0,
};

pub const viewer_comic_t = extern struct {
    archive: comic_t = .{},
    pages: ?[*]comic_page_t = null,
    names: ?[*]u8 = null,
    page: ?[*]u8 = null,
    arena: ?[*]u8 = null,
    page_cap: usize = 0,
    arena_cap: usize = 0,
};

pub const viewer_reflow_page_t = extern struct {
    chapter: u32 = 0,
    local_page: u32 = 0,
};

pub const viewer_reflow_t = extern struct {
    epub: ?*epub_book_t = null,
    engine: ?*reflow_t = null,
    pages: ?[*]viewer_reflow_page_t = null,
    xhtml: ?[*]u8 = null,
    file_buf: ?[*]u8 = null,
    book_buf: ?[*]u8 = null,
    xhtml_cap: usize = 0,
    file_cap: usize = 0,
    book_cap: usize = 0,
    book_base: ?*const anyopaque = null,
    book_size: usize = 0,
    chapter_count: u32 = 0,
    page_count: u32 = 0,
    loaded_chapter: u32 = 0,
    is_epub: bool = false,
};

pub const ra8_viewer_reader_t = extern struct {
    source: fw_fmt_source_t = .{},
    source_close: ?viewer_source_close_fn = null,
    host_file: viewer_file_ctx_t = .{},
    is_bound: bool = false,
    is_open: bool = false,
    engine: u32 = 0,
    limits: ra8_decomp_limits_t = .{},
    fb: ?[*]u16 = null,
    tile_wpx: ?[*]u32 = null,
    tile_hpx: ?[*]u32 = null,
    tile_cap: u32 = 0,
    tile_n: u32 = 0,
    rt565: ?[*]u16 = null,
    rt_w: u32 = 0,
    rt_h: u32 = 0,
    jof: viewer_jof_t = .{},
    comic: viewer_comic_t = .{},
    reflow: viewer_reflow_t = .{},
};

pub const ra8_viewer_view_t = opaque {};
pub const ra8_viewer_view_requirements_t = extern struct {
    required_bytes: usize = 0,
    required_alignment: usize = 0,
    pixel_bytes: usize = 0,
    layout_bytes: usize = 0,
    tile_count: u32 = 0,
    layout_version: u32 = 0,
};

// Cross-unit viewer functions
pub extern fn ra8_viewer_classify_path(path: ?[*:0]const u8) callconv(.c) ra8_viewer_format_t;
pub extern fn ra8_viewer_reader_requirements_source(format: ra8_viewer_format_t, source: ?*const fw_fmt_source_t, out: ?*ra8_viewer_reader_requirements_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_reader_requirements(path: ?[*:0]const u8, out: ?*ra8_viewer_reader_requirements_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_reader_bind(out: ?*?*ra8_viewer_reader_t, workspace: ?*anyopaque, workspace_bytes: usize, requirements: ?*const ra8_viewer_reader_requirements_t, report: ?*ra8_viewer_workspace_report_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_open_source(reader: ?*ra8_viewer_reader_t, format: ra8_viewer_format_t, source: ?*const fw_fmt_source_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_open(reader: ?*ra8_viewer_reader_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_page_count(reader: ?*const ra8_viewer_reader_t) callconv(.c) u32;
pub extern fn ra8_viewer_book_metadata(reader: ?*const ra8_viewer_reader_t, out: ?*ra8_viewer_book_metadata_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_render_page(reader: ?*ra8_viewer_reader_t, page: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_page_container(reader: ?*ra8_viewer_reader_t, page: u32, out: ?*fw_imgdec_name_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_tile_count(reader: ?*const ra8_viewer_reader_t) callconv(.c) u32;
pub extern fn ra8_viewer_tile_requirements(reader: ?*const ra8_viewer_reader_t, index: u32, out_bytes: ?*usize, out_alignment: ?*usize) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_render_tile565(reader: ?*ra8_viewer_reader_t, index: u32, workspace: ?*anyopaque, workspace_bytes: usize, width: ?*u32, height: ?*u32, out_pixels: ?*?[*]u16, report: ?*ra8_viewer_workspace_report_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_dump_ppm(reader: ?*const ra8_viewer_reader_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_write_ppm565(px: ?[*]const u16, w: u32, h: u32, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_close(reader: ?*ra8_viewer_reader_t) callconv(.c) void;

pub extern fn ra8_viewer_view_requirements(reader: ?*const ra8_viewer_reader_t, out: ?*ra8_viewer_view_requirements_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_view_open(out: ?*?*ra8_viewer_view_t, reader: ?*ra8_viewer_reader_t, title: ?[*:0]const u8, workspace: ?*anyopaque, workspace_bytes: usize, requirements: ?*const ra8_viewer_view_requirements_t, report: ?*ra8_viewer_workspace_report_t) callconv(.c) ra8_err_t;
pub extern fn ra8_viewer_view_pump(view: ?*ra8_viewer_view_t) callconv(.c) bool;
pub extern fn ra8_viewer_view_close(view: ?*ra8_viewer_view_t) callconv(.c) void;

pub extern fn priv_viewer_pread(ctx: ?*anyopaque, offset: u64, buffer: ?[*]u8, length: usize, out_read: ?*usize) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_engine_matches(reader: ?*const ra8_viewer_reader_t, format: ra8_viewer_format_t) callconv(.c) bool;
pub extern fn priv_viewer_open_bound_source(reader: ?*ra8_viewer_reader_t, format: ra8_viewer_format_t, source: ?*const fw_fmt_source_t, close_fn: ?viewer_source_close_fn) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_open_jof(reader: ?*ra8_viewer_reader_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_open_comic(reader: ?*ra8_viewer_reader_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_open_reflow(reader: ?*ra8_viewer_reader_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_close_reflow(reader: ?*ra8_viewer_reader_t) callconv(.c) void;
pub extern fn priv_viewer_render_jof(reader: ?*ra8_viewer_reader_t, page: u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_render_comic(reader: ?*ra8_viewer_reader_t, page: u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_render_reflow(reader: ?*ra8_viewer_reader_t, page: u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_tile_jof(reader: ?*ra8_viewer_reader_t, index: u32, pixels: ?[*]u16, pixel_bytes: usize, width: ?*u32, height: ?*u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_tile_comic(reader: ?*ra8_viewer_reader_t, index: u32, pixels: ?[*]u16, pixel_bytes: usize, width: ?*u32, height: ?*u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_tile_reflow(reader: ?*ra8_viewer_reader_t, index: u32, pixels: ?[*]u16, pixel_bytes: usize, width: ?*u32, height: ?*u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_reflow_metadata(reader: ?*const ra8_viewer_reader_t, out: ?*ra8_viewer_book_metadata_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_comic_container(reader: ?*ra8_viewer_reader_t, page: u32, out: ?*fw_imgdec_name_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_size_comic_tiles(reader: ?*ra8_viewer_reader_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_size_jof_tiles(reader: ?*ra8_viewer_reader_t, count: u32) callconv(.c) void;

pub extern fn priv_viewer_output_usage(output: ?*ra8_io_stream_t, executable: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_capacity(output: ?*ra8_io_stream_t, subject: ?[*:0]const u8, required: usize, supplied: usize) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_index_error(output: ?*ra8_io_stream_t, operation: ?[*:0]const u8, index: u32, err_code: ra8_err_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_error(output: ?*ra8_io_stream_t, operation: ?[*:0]const u8, err_code: ra8_err_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_open_error(output: ?*ra8_io_stream_t, path: ?[*:0]const u8, err_code: ra8_err_t) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_opened(output: ?*ra8_io_stream_t, path: ?[*:0]const u8, page_count: u32) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_wrote(output: ?*ra8_io_stream_t, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_tile(output: ?*ra8_io_stream_t, tile: u32, width: u32, height: u32, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_container(output: ?*ra8_io_stream_t, page: u32, ext: ?[*:0]const u8, mime: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_viewer_output_text(output: ?*ra8_io_stream_t, text: ?[*:0]const u8) callconv(.c) ra8_err_t;
