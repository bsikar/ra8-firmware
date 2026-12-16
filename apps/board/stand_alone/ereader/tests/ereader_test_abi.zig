//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C ABI declarations for `apps/board/stand_alone/ereader/tests`.
//! Replaces `@import("translate_c")` with verified extern structs, constants,
//! and extern function prototypes matching the linked archives in `tests/`.

pub const ra8_err_t = u16;

pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_no_mem: ra8_err_t = 0x0102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x0103;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x0105;
pub const k_ra8_err_not_supported: ra8_err_t = 0x0107;
pub const k_ra8_err_busy: ra8_err_t = 0x0109;
pub const k_ra8_err_not_initialized: ra8_err_t = 0x010F;
pub const k_ra8_err_hw_init_failed: ra8_err_t = 0x0201;
pub const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
pub const k_ra8_err_out_of_range: ra8_err_t = 0x0208;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x0504;

// ---------------------------------------------------------------------------
// ra8_log
// ---------------------------------------------------------------------------

pub const ra8_log_byte_sink_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(fn_ptr: ra8_log_byte_sink_fn_t, ctx: ?*anyopaque) callconv(.c) void;

// ---------------------------------------------------------------------------
// ra8_display_pal
// ---------------------------------------------------------------------------

pub const display_pixfmt_t = u8;
pub const k_display_pixfmt_rgb565: display_pixfmt_t = 0;

pub const display_refresh_hint_t = u8;
pub const k_display_refresh_fast: display_refresh_hint_t = 0;
pub const k_display_refresh_quality: display_refresh_hint_t = 1;
pub const k_display_refresh_init: display_refresh_hint_t = 2;

pub const display_caps_t = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const display_fb_t = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: display_pixfmt_t = 0,
};

pub const display_rect_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const display_cfg_t = extern struct {
    iface: ?*const display_backend_iface_t = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const display_backend_iface_t = extern struct {
    init: ?*const fn (?*const display_cfg_t, ?*?*anyopaque) callconv(.c) ra8_err_t = null,
    get_caps: ?*const fn (?*const anyopaque, ?*display_caps_t) callconv(.c) ra8_err_t = null,
    get_framebuffer: ?*const fn (?*anyopaque, ?*display_fb_t) callconv(.c) ra8_err_t = null,
    flush: ?*const fn (?*anyopaque, display_rect_t, display_refresh_hint_t) callconv(.c) ra8_err_t = null,
    clear: ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    deinit: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
};

// ---------------------------------------------------------------------------
// fw_gfx
// ---------------------------------------------------------------------------

pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_format_rgb888: fw_gfx_format_t = 3;
pub const k_ra8_gfx_format_argb8888: fw_gfx_format_t = 4;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_reset_clip() callconv(.c) ra8_err_t;
pub extern fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_blit(
    src: ?*const anyopaque,
    src_w: u16,
    src_h: u16,
    src_format: fw_gfx_format_t,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_blit_gray8(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// fw_ui & fw_box
// ---------------------------------------------------------------------------

pub const fw_ui_rect_t = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const k_ra8_box_none: i32 = -1;
pub const k_ra8_box_grid: u8 = 2;
pub const k_ra8_box_leaf: u8 = 3;

pub const fw_box_t = extern struct {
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
    rect: fw_ui_rect_t = .{},
};

pub const fw_box_tree_t = extern struct {
    nodes: ?[*]fw_box_t = null,
    cap: u16 = 0,
    count: u16 = 0,
};

pub extern fn fw_box_tree_init(tree: ?*fw_box_tree_t, storage: ?[*]fw_box_t, cap: u16) callconv(.c) ra8_err_t;
pub extern fn fw_box_add(tree: ?*fw_box_tree_t, parent: i16, node: ?*const fw_box_t) callconv(.c) i16;
pub extern fn fw_box_layout(tree: ?*fw_box_tree_t, root: i16, frame: ?*const fw_ui_rect_t) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// fw_fs
// ---------------------------------------------------------------------------

pub const k_ra8_fs_mode_read: u8 = 0;
pub const k_ra8_fs_attr_volume_id: u8 = 0x08;
pub const k_ra8_fs_attr_directory: u8 = 0x10;
pub const k_ra8_fs_type_fat16: u8 = 16;

pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) ra8_err_t = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) ra8_err_t = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) ra8_err_t = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_format_opts_t = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const ra8_fs_mount_t = extern struct {
    _opaque: [128]u8 align(8) = @splat(0),
};

pub const ra8_fs_file_t = extern struct {
    _opaque: [88]u8 align(8) = @splat(0),
};

pub const ra8_fs_listdir_cb_t = *const fn (?[*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void;

pub extern fn ra8_fs_format(backend: ?*const ra8_fs_backend_t, opts: ?*const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount(backend: ?*const ra8_fs_backend_t, out_handle: ?*?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(handle: ?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_open(
    handle: ?*ra8_fs_mount_t,
    path: ?[*:0]const u8,
    mode: u8,
    out_file: ?*?*ra8_fs_file_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_close(file: ?*ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write_file(
    handle: ?*ra8_fs_mount_t,
    path: ?[*:0]const u8,
    data: ?[*]const u8,
    len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_listdir(
    handle: ?*const ra8_fs_mount_t,
    path: ?[*:0]const u8,
    cb: ra8_fs_listdir_cb_t,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// fw_comic & reflow_image
// ---------------------------------------------------------------------------

pub const comic_read_fn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub const comic_page_t = extern struct {
    _opaque: [40]u8 align(8) = @splat(0),
};

pub const k_comic_kind_none: u8 = 0;

pub const comic_t = extern struct {
    _head: [36]u8 align(16) = @splat(0),
    page_count: u32 = 0,
    _mid: [5328 - 40]u8 = @splat(0),
    kind: u8 = 0,
    _tail: [169472 - 5329]u8 = @splat(0),
};

pub const ra8_img_arena_t = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub extern fn comic_open(
    c_ptr: ?*comic_t,
    read: comic_read_fn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]comic_page_t,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
) callconv(.c) ra8_err_t;
pub inline fn comic_page_count(c_ptr: ?*const comic_t) u32 {
    const comic = c_ptr orelse return 0;
    if (comic.kind == k_comic_kind_none) return 0;
    return comic.page_count;
}
pub extern fn comic_page_read(
    c_ptr: ?*comic_t,
    page: u32,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn comic_close(c_ptr: ?*comic_t) callconv(.c) ra8_err_t;
pub extern fn ra8_img_decode_blit(
    arena: ?*ra8_img_arena_t,
    bytes: ?[*]const u8,
    len: usize,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// fw_zoom
// ---------------------------------------------------------------------------

pub const k_zoom_settle_ms_default: u32 = 350;

// ---------------------------------------------------------------------------
// fw_mem (keycache, tile_cache, vmem, vmem_stream, ra8_vsource)
// ---------------------------------------------------------------------------

pub const fw_keycache_cell_t = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;

pub const fw_keycache_cfg_t = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]fw_keycache_cell_t = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const fw_keycache_t = extern struct {
    cfg: fw_keycache_cfg_t = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const ra8_tile_key_t = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const ra8_tile_dims_t = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const ra8_tile_t = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, ?*const ra8_tile_key_t, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) ra8_err_t;

pub const fw_tile_cache_cfg_t = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]fw_keycache_cell_t = null,
    keys: ?[*]ra8_tile_key_t = null,
    dims: ?[*]ra8_tile_dims_t = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const fw_tile_cache_t = extern struct {
    kc: fw_keycache_t = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub extern fn fw_tile_cache_init(tc: ?*fw_tile_cache_t, cfg: ?*const fw_tile_cache_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_get(tc: ?*fw_tile_cache_t, key: ?*const ra8_tile_key_t, out_tile: ?*ra8_tile_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_put(tc: ?*fw_tile_cache_t, pixels: ?[*]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_stats(
    tc: ?*const fw_tile_cache_t,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) ra8_err_t;

pub const fw_vmem_frame_t = fw_keycache_cell_t;

pub const fw_vmem_key_t = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const fw_vmem_loader_fn = ?*const fn (?*anyopaque, u32, u64, ?[*]u8, u32) callconv(.c) ra8_err_t;

pub const fw_vmem_cfg_t = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]fw_vmem_frame_t = null,
    keys: ?[*]fw_vmem_key_t = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: fw_vmem_loader_fn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const fw_vmem_t = extern struct {
    cfg: fw_vmem_cfg_t = .{},
    kc: fw_keycache_t = .{},
    protected_cap: u32 = 0,
};

pub const fw_vmem_stream_t = extern struct {
    vm: ?*fw_vmem_t = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

pub extern fn fw_vmem_init(vm: ?*fw_vmem_t, cfg: ?*const fw_vmem_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stats(
    vm: ?*const fw_vmem_t,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stream_init(
    st: ?*fw_vmem_stream_t,
    vm: ?*fw_vmem_t,
    object_id: u32,
    size: u64,
) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stream_read_checked(
    st: ?*fw_vmem_stream_t,
    offset: u64,
    buf: ?[*]u8,
    len: u32,
    out_read: ?*u32,
) callconv(.c) ra8_err_t;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_obj_t = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const ra8_vsource_t = extern struct {
    objs: ?[*]ra8_vsource_obj_t = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*ra8_vsource_t, objs: ?[*]ra8_vsource_obj_t, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(
    vs: ?*ra8_vsource_t,
    read: ra8_vsource_read_fn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// fw_jof & manga fixture
// ---------------------------------------------------------------------------

pub const k_jof_hdr_bytes: u8 = 32;
pub const k_jof_footer_bytes: u8 = 16;
pub const k_jof_index_entry: u8 = 8;
pub const k_jof_magic_len: u8 = 4;
pub const k_jof_ofs_width: u8 = 4;
pub const k_jof_ofs_height: u8 = 6;
pub const k_jof_ofs_tile_w: u8 = 8;
pub const k_jof_ofs_tile_h: u8 = 10;
pub const k_jof_ofs_bpp: u8 = 12;
pub const k_jof_ofs_codec: u8 = 13;
pub const k_jof_ofs_tile_count: u8 = 16;
pub const k_jof_ftr_index_off: u8 = 0;
pub const k_jof_ftr_tile_count: u8 = 4;
pub const k_jof_ftr_total_size: u8 = 8;
pub const k_jof_ftr_magic: u8 = 12;
pub const k_jof_idx_ofs_offset: u8 = 0;
pub const k_jof_idx_ofs_length: u8 = 4;
pub const k_jof_max_dim: u32 = 32768;
pub const k_jof_max_tiles: u32 = 65536;
pub const k_jof_codec_raw: u8 = 0;
pub const k_jof_codec_deflate: u8 = 1;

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

pub const jof_memstore_t = extern struct {
    buf: ?[*]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub const jof_pread_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t;
pub const jof_pull_fn = ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) ra8_err_t;
pub const jof_sink_fn = ?*const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) ra8_err_t;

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
    work: ?[*]u8 = null,
    work_cap: usize = 0,
    webp_work: ?[*]u8 = null,
    webp_work_cap: usize = 0,
};

pub extern fn jof_memstore_sink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
pub extern fn jof_memstore_pread(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn jof_parse(
    pread: jof_pread_fn,
    pread_ctx: ?*anyopaque,
    total_size: u64,
    out_info: ?*jof_info_t,
) callconv(.c) ra8_err_t;
pub extern fn jof_read_tile(
    pread: jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_info_t,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t;
pub extern fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32;
pub extern fn jof_produce(cfg: ?*const jof_produce_cfg_t, out_info: ?*jof_info_t) callconv(.c) ra8_err_t;

const MgPngSym = struct {
    extern const k_mg_png: [1]u8;
};
pub const k_mg_png: [*]const u8 = @ptrCast(&MgPngSym.k_mg_png);
pub extern const k_mg_png_len: u32;

comptime {
    if (@sizeOf(usize) == 8) {
        if (@sizeOf(comic_t) != 169472 or @alignOf(comic_t) != 16) @compileError("comic_t layout mismatch");
        if (@offsetOf(comic_t, "page_count") != 36 or @offsetOf(comic_t, "kind") != 5328) @compileError("comic_t offset mismatch");
        if (@sizeOf(comic_page_t) != 40) @compileError("comic_page_t layout mismatch");
        if (@sizeOf(ra8_fs_mount_t) != 128) @compileError("ra8_fs_mount_t layout mismatch");
        if (@sizeOf(ra8_fs_file_t) != 88) @compileError("ra8_fs_file_t layout mismatch");
        if (@sizeOf(ra8_fs_backend_t) != 40) @compileError("ra8_fs_backend_t layout mismatch");
        if (@sizeOf(ra8_fs_format_opts_t) != 24) @compileError("ra8_fs_format_opts_t layout mismatch");
        if (@sizeOf(fw_tile_cache_t) != 168) @compileError("fw_tile_cache_t layout mismatch");
        if (@sizeOf(fw_vmem_t) != 232) @compileError("fw_vmem_t layout mismatch");
        if (@sizeOf(fw_vmem_stream_t) != 24) @compileError("fw_vmem_stream_t layout mismatch");
        if (@sizeOf(ra8_vsource_t) != 16) @compileError("ra8_vsource_t layout mismatch");
        if (@sizeOf(jof_info_t) != 28) @compileError("jof_info_t layout mismatch");
        if (@sizeOf(jof_produce_cfg_t) != 80) @compileError("jof_produce_cfg_t layout mismatch");
        if (@sizeOf(jof_memstore_t) != 24) @compileError("jof_memstore_t layout mismatch");
    }
}
