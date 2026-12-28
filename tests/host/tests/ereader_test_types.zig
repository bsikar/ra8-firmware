//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig test type and extern declarations for `tests/host/tests` ereader example tests:
//! verified extern structs, constants, and prototypes for the linked archives.

pub const Ra8Err = u16;

pub const k_ra8_ok: Ra8Err = 0;
pub const k_ra8_err_no_mem: Ra8Err = 0x0102;
pub const k_ra8_err_invalid_arg: Ra8Err = 0x0103;
pub const k_ra8_err_invalid_size: Ra8Err = 0x0105;
pub const k_ra8_err_not_supported: Ra8Err = 0x0107;
pub const k_ra8_err_busy: Ra8Err = 0x0109;
pub const k_ra8_err_not_initialized: Ra8Err = 0x010F;
pub const k_ra8_err_hw_init_failed: Ra8Err = 0x0201;
pub const k_ra8_err_hw_timeout: Ra8Err = 0x0203;
pub const k_ra8_err_out_of_range: Ra8Err = 0x0208;
pub const k_ra8_err_null_ptr: Ra8Err = 0x0504;

// ra8_log

pub const Ra8LogByteSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(fn_ptr: Ra8LogByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

// ra8_display_pal

pub const DisplayPixfmt = u8;
pub const k_display_pixfmt_rgb565: DisplayPixfmt = 0;

pub const DisplayRefreshHint = u8;
pub const k_display_refresh_fast: DisplayRefreshHint = 0;
pub const k_display_refresh_quality: DisplayRefreshHint = 1;
pub const k_display_refresh_init: DisplayRefreshHint = 2;

pub const DisplayCaps = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: DisplayPixfmt = 0,
};

pub const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const DisplayCfg = extern struct {
    iface: ?*const DisplayBackendIface = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const DisplayBackendIface = extern struct {
    init: ?*const fn (?*const DisplayCfg, ?*?*anyopaque) callconv(.c) Ra8Err = null,
    get_caps: ?*const fn (?*const anyopaque, ?*DisplayCaps) callconv(.c) Ra8Err = null,
    get_framebuffer: ?*const fn (?*anyopaque, ?*DisplayFb) callconv(.c) Ra8Err = null,
    flush: ?*const fn (?*anyopaque, DisplayRect, DisplayRefreshHint) callconv(.c) Ra8Err = null,
    clear: ?*const fn (?*anyopaque, u32) callconv(.c) Ra8Err = null,
    deinit: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
};

// fw_gfx

pub const FwGfxFormat = u8;
pub const k_ra8_gfx_format_rgb565: FwGfxFormat = 2;
pub const k_ra8_gfx_format_rgb888: FwGfxFormat = 3;
pub const k_ra8_gfx_format_argb8888: FwGfxFormat = 4;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: FwGfxFormat) callconv(.c) Ra8Err;
pub extern fn fw_gfx_deinit() callconv(.c) Ra8Err;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) Ra8Err;
pub extern fn fw_gfx_set_clip(x: i32, y: i32, w: i32, h: i32) callconv(.c) Ra8Err;
pub extern fn fw_gfx_reset_clip() callconv(.c) Ra8Err;
pub extern fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) Ra8Err;
pub extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) Ra8Err;
pub extern fn fw_gfx_blit(
    src: ?*const anyopaque,
    src_w: u16,
    src_h: u16,
    src_format: FwGfxFormat,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) Ra8Err;
pub extern fn fw_gfx_blit_gray8(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) Ra8Err;

// fw_ui & fw_box

pub const FwUiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const k_ra8_box_none: i32 = -1;
pub const k_ra8_box_grid: u8 = 2;
pub const k_ra8_box_leaf: u8 = 3;

pub const FwBox = extern struct {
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
    rect: FwUiRect = .{},
};

pub const FwBoxTree = extern struct {
    nodes: ?[*]FwBox = null,
    cap: u16 = 0,
    count: u16 = 0,
};

pub extern fn fw_box_tree_init(tree: ?*FwBoxTree, storage: ?[*]FwBox, cap: u16) callconv(.c) Ra8Err;
pub extern fn fw_box_add(tree: ?*FwBoxTree, parent: i16, node: ?*const FwBox) callconv(.c) i16;
pub extern fn fw_box_layout(tree: ?*FwBoxTree, root: i16, frame: ?*const FwUiRect) callconv(.c) Ra8Err;

// fw_fs

pub const k_ra8_fs_mode_read: u8 = 0;
pub const k_ra8_fs_attr_volume_id: u8 = 0x08;
pub const k_ra8_fs_attr_directory: u8 = 0x10;
pub const k_ra8_fs_type_fat16: u8 = 16;

pub const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) Ra8Err = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) Ra8Err = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) Ra8Err = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Ra8FsMount = extern struct {
    _opaque: [128]u8 align(8) = @splat(0),
};

pub const Ra8FsFile = extern struct {
    _opaque: [88]u8 align(8) = @splat(0),
};

pub const Ra8FsListdirCb = *const fn (?[*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void;

pub extern fn ra8_fs_format(backend: ?*const Ra8FsBackend, opts: ?*const Ra8FsFormatOpts) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mount(backend: ?*const Ra8FsBackend, out_handle: ?*?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unmount(handle: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_open(
    handle: ?*Ra8FsMount,
    path: ?[*:0]const u8,
    mode: u8,
    out_file: ?*?*Ra8FsFile,
) callconv(.c) Ra8Err;
pub extern fn ra8_fs_close(file: ?*Ra8FsFile) callconv(.c) Ra8Err;
pub extern fn ra8_fs_write_file(
    handle: ?*Ra8FsMount,
    path: ?[*:0]const u8,
    data: ?[*]const u8,
    len: u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_fs_listdir(
    handle: ?*const Ra8FsMount,
    path: ?[*:0]const u8,
    cb: Ra8FsListdirCb,
    ctx: ?*anyopaque,
) callconv(.c) Ra8Err;

// fw_comic & reflow_image

pub const comic_read_fn = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub const ComicPage = extern struct {
    _opaque: [40]u8 align(8) = @splat(0),
};

pub const k_comic_kind_none: u8 = 0;

pub const Comic = extern struct {
    _head: [36]u8 align(16) = @splat(0),
    page_count: u32 = 0,
    _mid: [5328 - 40]u8 = @splat(0),
    kind: u8 = 0,
    _tail: [169472 - 5329]u8 = @splat(0),
};

pub const Ra8ImgArena = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub extern fn comic_open(
    c_ptr: ?*Comic,
    read: comic_read_fn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
) callconv(.c) Ra8Err;
pub inline fn comic_page_count(c_ptr: ?*const Comic) u32 {
    const comic = c_ptr orelse return 0;
    if (comic.kind == k_comic_kind_none) return 0;
    return comic.page_count;
}
pub extern fn comic_page_read(
    c_ptr: ?*Comic,
    page: u32,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) Ra8Err;
pub extern fn comic_close(c_ptr: ?*Comic) callconv(.c) Ra8Err;
pub extern fn ra8_img_decode_blit(
    arena: ?*Ra8ImgArena,
    bytes: ?[*]const u8,
    len: usize,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) callconv(.c) Ra8Err;

// fw_zoom

pub const k_zoom_settle_ms_default: u32 = 350;

// fw_mem (keycache, tile_cache, vmem, vmem_stream, ra8_vsource)

pub const FwKeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) Ra8Err;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;

pub const FwKeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const FwKeycache = extern struct {
    cfg: FwKeycacheCfg = .{},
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

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, ?*const Ra8TileKey, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) Ra8Err;

pub const FwTileCacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const FwTileCache = extern struct {
    kc: FwKeycache = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub extern fn fw_tile_cache_init(tc: ?*FwTileCache, cfg: ?*const FwTileCacheCfg) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_get(tc: ?*FwTileCache, key: ?*const Ra8TileKey, out_tile: ?*Ra8Tile) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_put(tc: ?*FwTileCache, pixels: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_stats(
    tc: ?*const FwTileCache,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) Ra8Err;

pub const FwVmemFrame = FwKeycacheCell;

pub const FwVmemKey = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const fw_vmem_loader_fn = ?*const fn (?*anyopaque, u32, u64, ?[*]u8, u32) callconv(.c) Ra8Err;

pub const FwVmemCfg = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]FwVmemFrame = null,
    keys: ?[*]FwVmemKey = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: fw_vmem_loader_fn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const FwVmem = extern struct {
    cfg: FwVmemCfg = .{},
    kc: FwKeycache = .{},
    protected_cap: u32 = 0,
};

pub const FwVmemStream = extern struct {
    vm: ?*FwVmem = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

pub extern fn fw_vmem_init(vm: ?*FwVmem, cfg: ?*const FwVmemCfg) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stats(
    vm: ?*const FwVmem,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stream_init(
    st: ?*FwVmemStream,
    vm: ?*FwVmem,
    object_id: u32,
    size: u64,
) callconv(.c) Ra8Err;
pub extern fn fw_vmem_stream_read_checked(
    st: ?*FwVmemStream,
    offset: u64,
    buf: ?[*]u8,
    len: u32,
    out_read: ?*u32,
) callconv(.c) Ra8Err;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) Ra8Err;

pub const Ra8VsourceObj = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const Ra8Vsource = extern struct {
    objs: ?[*]Ra8VsourceObj = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*Ra8Vsource, objs: ?[*]Ra8VsourceObj, cap: u32) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_add_paged(
    vs: ?*Ra8Vsource,
    read: ra8_vsource_read_fn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_loader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) Ra8Err;

// fw_jof & manga fixture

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

pub const JofInfo = extern struct {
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

pub const JofMemstore = extern struct {
    buf: ?[*]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub const jof_pread_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) Ra8Err;
pub const jof_pull_fn = ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) Ra8Err;
pub const jof_sink_fn = ?*const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) Ra8Err;

pub const JofProduceCfg = extern struct {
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

pub extern fn jof_memstore_sink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) Ra8Err;
pub extern fn jof_memstore_pread(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?[*]u8,
    len: usize,
    got: ?*usize,
) callconv(.c) Ra8Err;
pub extern fn jof_parse(
    pread: jof_pread_fn,
    pread_ctx: ?*anyopaque,
    total_size: u64,
    out_info: ?*JofInfo,
) callconv(.c) Ra8Err;
pub extern fn jof_read_tile(
    pread: jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const JofInfo,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32;
pub extern fn jof_produce(cfg: ?*const JofProduceCfg, out_info: ?*JofInfo) callconv(.c) Ra8Err;

const MgPngSym = struct {
    extern const k_mg_png: [1]u8;
};
pub const k_mg_png: [*]const u8 = @ptrCast(&MgPngSym.k_mg_png);
pub extern const k_mg_png_len: u32;

comptime {
    if (@sizeOf(usize) == 8) {
        if (@sizeOf(Comic) != 169472 or @alignOf(Comic) != 16) @compileError("comic_t layout mismatch");
        if (@offsetOf(Comic, "page_count") != 36 or @offsetOf(Comic, "kind") != 5328) @compileError("comic_t offset mismatch");
        if (@sizeOf(ComicPage) != 40) @compileError("comic_page_t layout mismatch");
        if (@sizeOf(Ra8FsMount) != 128) @compileError("ra8_fs_mount_t layout mismatch");
        if (@sizeOf(Ra8FsFile) != 88) @compileError("ra8_fs_file_t layout mismatch");
        if (@sizeOf(Ra8FsBackend) != 40) @compileError("ra8_fs_backend_t layout mismatch");
        if (@sizeOf(Ra8FsFormatOpts) != 24) @compileError("ra8_fs_format_opts_t layout mismatch");
        if (@sizeOf(FwTileCache) != 168) @compileError("fw_tile_cache_t layout mismatch");
        if (@sizeOf(FwVmem) != 232) @compileError("fw_vmem_t layout mismatch");
        if (@sizeOf(FwVmemStream) != 24) @compileError("fw_vmem_stream_t layout mismatch");
        if (@sizeOf(Ra8Vsource) != 16) @compileError("ra8_vsource_t layout mismatch");
        if (@sizeOf(JofInfo) != 28) @compileError("jof_info_t layout mismatch");
        if (@sizeOf(JofProduceCfg) != 80) @compileError("jof_produce_cfg_t layout mismatch");
        if (@sizeOf(JofMemstore) != 24) @compileError("jof_memstore_t layout mismatch");
    }
}
