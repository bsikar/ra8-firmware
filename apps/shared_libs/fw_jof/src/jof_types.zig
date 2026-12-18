//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI types and constants for `apps/shared_libs/fw_jof`, replacing
//! C header imports / `seam_shim/`.

const fw_core = @import("fw_core");

pub const ra8_err_t = fw_core.err.ra8_err_t;
pub const k_ra8_ok = fw_core.err.k_ra8_ok;
pub const k_ra8_fail = fw_core.err.k_ra8_fail;
pub const k_ra8_err_no_mem = fw_core.err.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
pub const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
pub const k_ra8_err_not_supported = fw_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_protocol_error = fw_core.err.k_ra8_err_protocol_error;
pub const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
pub const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
pub const k_ra8_err_hw_error = fw_core.err.k_ra8_err_hw_error;

pub const tdefl_compressor = extern struct {
    m_opaque: [28672]u64 = @splat(0),
};
pub const ra8_webp_arena_t = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub const k_ra8_webp_max_dim: c_uint = 8192;

pub const k_jof_hdr_bytes: u8 = 32;
pub const k_jof_footer_bytes: u8 = 16;
pub const k_jof_index_entry: u8 = 8;
pub const k_jof_magic_len: u8 = 4;
pub const k_jof_ofs_magic: u8 = 0;
pub const k_jof_ofs_width: u8 = 4;
pub const k_jof_ofs_height: u8 = 6;
pub const k_jof_ofs_tile_w: u8 = 8;
pub const k_jof_ofs_tile_h: u8 = 10;
pub const k_jof_ofs_bpp: u8 = 12;
pub const k_jof_ofs_codec: u8 = 13;
pub const k_jof_ofs_reserved: u8 = 14;
pub const k_jof_ofs_tile_count: u8 = 16;
pub const k_jof_ofs_reserved2: u8 = 20;
pub const k_jof_ftr_index_off: u8 = 0;
pub const k_jof_ftr_tile_count: u8 = 4;
pub const k_jof_ftr_total_size: u8 = 8;
pub const k_jof_ftr_magic: u8 = 12;
pub const k_jof_idx_ofs_offset: u8 = 0;
pub const k_jof_idx_ofs_length: u8 = 4;

pub const k_jof_max_dim: c_uint = 32768;
pub const k_jof_max_tiles: c_uint = 65536;
pub const k_jof_bpp_max: c_uint = 4;
pub const k_jof_codec_raw: u8 = 0;
pub const k_jof_codec_deflate: u8 = 1;
pub const k_jof_bump_align: u8 = 8;
pub const k_jof_carve_slack: c_uint = 128;

pub const jof_info_t = extern struct {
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

pub const jof_pread_fn = ?*const fn (ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: usize, got: [*c]usize) callconv(.c) ra8_err_t;
pub const jof_pull_fn = ?*const fn (ctx: ?*anyopaque, buf: [*c]u8, cap: usize, got: [*c]usize) callconv(.c) ra8_err_t;
pub const jof_sink_fn = ?*const fn (ctx: ?*anyopaque, buf: [*c]const u8, len: usize) callconv(.c) ra8_err_t;
pub const jof_geom_fn = ?*const fn (ctx: ?*anyopaque, width: u16, height: u16, channels: u8) callconv(.c) ra8_err_t;
pub const jof_rows_fn = ?*const fn (ctx: ?*anyopaque, px: [*c]const u8, width: u16, y0: u16, nrows: u16, channels: u8) callconv(.c) ra8_err_t;

pub const jof_memstore_t = extern struct {
    buf: [*c]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub const jof_produce_cfg_t = extern struct {
    pull: jof_pull_fn = null,
    pull_ctx: ?*anyopaque = null,
    sink: jof_sink_fn = null,
    sink_ctx: ?*anyopaque = null,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    codec: u8 = 0,
    max_width: u16 = 0,
    max_height: u16 = 0,
    work: [*c]u8 = null,
    work_cap: usize = 0,
    webp_work: [*c]u8 = null,
    webp_work_cap: usize = 0,
};

pub const jof_bump_t = extern struct {
    base: [*c]u8 = null,
    cap: usize = 0,
    off: usize = 0,
};

pub const jof_prefix_pull_t = extern struct {
    head: [*c]const u8 = null,
    head_len: usize = 0,
    pos: usize = 0,
    inner: jof_pull_fn = null,
    inner_ctx: ?*anyopaque = null,
};

pub const jof_prod_state_t = extern struct {
    cfg: [*c]const jof_produce_cfg_t = null,
    bump_store: jof_bump_t = .{},
    bump: [*c]jof_bump_t = null,
    cap_w: u16 = 0,
    cap_h: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
    bpp: u8 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    tile_count: u32 = 0,
    geom_done: u8 = 0,
    band: [*c]u8 = null,
    stage: [*c]u8 = null,
    cmp: [*c]u8 = null,
    cmp_cap: u32 = 0,
    idx: [*c]u8 = null,
    dfl: [*c]u8 = null,
    dfl_len: u32 = 0,
    rows_seen: u32 = 0,
    band_fill: u32 = 0,
    tiles_done: u32 = 0,
    written: u32 = 0,
};

pub const jof_audit_record_t = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
    payload: u32 = 0,
    content_hash: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    uniform: bool = false,
};

pub const jof_audit_requirements_t = extern struct {
    record_count: u32 = 0,
    tile_bytes: u32 = 0,
    scratch_bytes: u32 = 0,
};

pub const jof_audit_workspace_t = extern struct {
    records: [*c]jof_audit_record_t = null,
    record_cap: u32 = 0,
    tile: [*c]u8 = null,
    tile_cap: u32 = 0,
    scratch: [*c]u8 = null,
    scratch_cap: u32 = 0,
};

pub const jof_audit_result_t = extern struct {
    info: jof_info_t = .{},
    decoded_tiles: u32 = 0,
    coverage_errors: u32 = 0,
    geometry_errors: u32 = 0,
    duplicate_candidates: u32 = 0,
};

pub const TINFL_FLAG_PARSE_ZLIB_HEADER: c_int = 1;
pub const TINFL_FLAG_HAS_MORE_INPUT: c_int = 2;
pub const TINFL_STATUS_DONE: i32 = 0;

pub const struct_tinfl_decompressor_tag = extern struct {
    m_state: u32 = 0,
    m_reserved: u32 = 0,
    m_opaque: [5119]u64 = @splat(0),
};

pub const k_ra8_png_sig_bytes: c_uint = 8;
pub const k_ra8_png_chunk_hdr: c_uint = 8;
pub const k_ra8_png_crc_bytes: c_uint = 4;
pub const k_ra8_png_ihdr_len: c_uint = 13;
pub const k_ra8_png_max_chunks: c_uint = 4096;
pub const k_ra8_png_max_len: c_uint = 2147483647;
pub const k_ra8_png_ring_bytes: c_uint = 65536;
pub const k_ra8_png_inbuf_bytes: c_uint = 4096;
pub const k_ra8_png_plte_max: c_uint = 768;
pub const k_ra8_png_trns_max: c_uint = 256;
pub const k_ra8_png_skip_chunk: c_uint = 256;
pub const k_ra8_png_type_ihdr: c_uint = 1229472850;
pub const k_ra8_png_type_plte: c_uint = 1347179589;
pub const k_ra8_png_type_idat: c_uint = 1229209940;
pub const k_ra8_png_type_iend: c_uint = 1229278788;
pub const k_ra8_png_type_trns: c_uint = 1951551059;
pub const k_ra8_png_sig_high: u8 = 137;
pub const k_ra8_png_sig_cr: u8 = 13;
pub const k_ra8_png_sig_lf: u8 = 10;
pub const k_ra8_png_sig_sub: u8 = 26;
pub const k_ra8_png_ihdr_ofs_depth: u8 = 8;
pub const k_ra8_png_ihdr_ofs_color: u8 = 9;
pub const k_ra8_png_ihdr_ofs_compress: u8 = 10;
pub const k_ra8_png_ihdr_ofs_filter: u8 = 11;
pub const k_ra8_png_ihdr_ofs_interlace: u8 = 12;
pub const k_ra8_png_depth_8: u8 = 8;
pub const k_ra8_png_color_gray: u8 = 0;
pub const k_ra8_png_color_rgb: u8 = 2;
pub const k_ra8_png_color_pal: u8 = 3;
pub const k_ra8_png_color_ga: u8 = 4;
pub const k_ra8_png_color_rgba: u8 = 6;
pub const k_ra8_png_ch_1: u8 = 1;
pub const k_ra8_png_ch_2: u8 = 2;
pub const k_ra8_png_ch_3: u8 = 3;
pub const k_ra8_png_ch_4: u8 = 4;
pub const k_ra8_png_filter_none: u8 = 0;
pub const k_ra8_png_filter_sub: u8 = 1;
pub const k_ra8_png_filter_up: u8 = 2;
pub const k_ra8_png_filter_avg: u8 = 3;
pub const k_ra8_png_filter_paeth: u8 = 4;
pub const k_ra8_png_opaque: u8 = 255;

pub const ra8_png_state_t = extern struct {
    pull: jof_pull_fn = null,
    pull_ctx: ?*anyopaque = null,
    on_geom: jof_geom_fn = null,
    on_rows: jof_rows_fn = null,
    cb_ctx: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    color_type: u8 = 0,
    src_ch: u8 = 0,
    dst_ch: u8 = 0,
    has_plte: u8 = 0,
    has_trns: u8 = 0,
    plte_count: u16 = 0,
    trns_count: u16 = 0,
    palette: [768]u8 = @splat(0),
    trns: [256]u8 = @splat(0),
    inflator: [*c]struct_tinfl_decompressor_tag = null,
    ring: [*c]u8 = null,
    inbuf: [*c]u8 = null,
    rowbuf: [*c]u8 = null,
    prevrow: [*c]u8 = null,
    xlat: [*c]u8 = null,
    ring_wr: u32 = 0,
    rowlen: u32 = 0,
    rowfill: u32 = 0,
    rows_done: u16 = 0,
    idat_rem: u32 = 0,
    source_done: u8 = 0,
    pending_valid: u8 = 0,
    pending_len: u32 = 0,
    pending_type: u32 = 0,
};
