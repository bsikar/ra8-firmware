// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! End-to-end on-import EPUB -> .rabook compile + cache + read.

const fixture = @import("fixture.zig");

const k_imp_uart_baud: u32 = 115200;
const k_imp_spi_channel: u8 = 0;
const k_imp_format_version: u32 = 1;
const k_imp_importer_version: u32 = 1;
const k_imp_scratch_cap: usize = 4096;
const k_imp_path_cap: usize = 16;
const k_imp_dec_base: usize = 10;
const k_imp_str_max: usize = 256;

const k_imp_cache_frame_bytes: usize = 4096;
const k_imp_cache_frames: usize = 64;
const k_imp_cache_buckets: usize = 128;
const k_imp_chapter_cap: usize = 32;
const k_imp_node_cap: usize = 2048;
const k_imp_attr_cap: usize = 512;
const k_imp_style_cap: usize = 16;
const k_imp_image_cap: usize = 32;
const k_imp_string_cap: usize = 64 * 1024;
const k_imp_imgpool_cap: usize = 1024 * 1024;
const k_imp_out_cap: usize = 512 * 1024;
const k_imp_xhtml_cap: usize = 64 * 1024;
const k_imp_css_cap: usize = 16 * 1024;
const k_imp_imgraw_cap: usize = 2 * 1024 * 1024;
const k_imp_arena_cap: usize = 4 * 1024 * 1024;
const k_imp_gray_cap: usize = 2 * 1024 * 1024;
const k_imp_readback_cap: usize = 512 * 1024;

const k_imp_pin_sck: u16 = 1537;
const k_imp_pin_cipo: u16 = 1538;
const k_imp_pin_copi: u16 = 1539;
const k_imp_pin_cs: u16 = 1540;
const k_imp_epub_path: [*:0]const u8 = "BOOK.EPB";

const k_ra8_ok: u16 = 0;
const k_ra8_err_no_mem: u16 = 258;
const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_type_fat32: u8 = 32;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;
const k_rabook_import_hit: u8 = 0;
const k_rabook_import_compiled: u8 = 1;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const FwClockModule = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};

const SdmmcSpiSciPins = extern struct {
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
};

const SdmmcSpiTransport = extern struct {
    set_clock: ?*const anyopaque = null,
    cs: ?*const anyopaque = null,
    xfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const FsBackend = extern struct {
    read_block: ?*const anyopaque = null,
    write_block: ?*const anyopaque = null,
    get_capacity: ?*const anyopaque = null,
    erase_blocks: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

const FsMount = opaque {};
const FsFile = opaque {};

const KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

const KeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]KeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ?*const anyopaque = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: ?*const anyopaque = null,
    hash_ctx: ?*anyopaque = null,
};

const Keycache = extern struct {
    cfg: KeycacheCfg = .{},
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

const VmemFrame = KeycacheCell;

const VmemKey = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

const VmemCfg = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]VmemFrame = null,
    keys: ?[*]VmemKey = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: ?*const anyopaque = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

const Vmem = extern struct {
    cfg: VmemCfg = .{},
    kc: Keycache = .{},
    protected_cap: u32 = 0,
};

const XmlSpan = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
};

const XmlFrame = extern struct {
    name_offset: u32 = 0,
    name_length: u16 = 0,
    consumer: u16 = 0,
};

const XmlWorkspace = extern struct {
    frames: [512]XmlFrame = undefined,
};

const EpubMinizArena = extern struct {
    base: ?[*]u8 = null,
    capacity: usize = 0,
    initialized: u8 = 0,
};

const EpubMinizWorkspace = extern struct {
    bytes: [163840]u8 align(8) = undefined,
};

const EpubXmlWorkspace = extern struct {
    reader: XmlWorkspace = .{},
    references: [64]XmlSpan = undefined,
    legacy_cover_id: XmlSpan = .{},
    reference_count: u16 = 0,
};

const EpubStreamMedia = extern struct {
    read: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

const EpubManifestItem = extern struct {
    id: [64]u8 = undefined,
    href: [192]u8 = undefined,
    media_type: [48]u8 = undefined,
};

const EpubTocEntry = extern struct {
    title: [128]u8 = undefined,
    href: [192]u8 = undefined,
    depth: u8 = 0,
};

const EpubBook = extern struct {
    zip_bytes: ?[*]const u8 = null,
    zip_size: usize = 0,
    zip_archive_storage: [256]u8 = undefined,
    zip_archive_active: u8 = 0,
    miniz_arena: EpubMinizArena = .{},
    miniz_workspace: EpubMinizWorkspace = .{},
    xml_workspace: EpubXmlWorkspace = .{},
    stream_media: EpubStreamMedia = .{},
    chapter_count: u16 = 0,
    chapter_paths: [64][192]u8 = undefined,
    title: [128]u8 = undefined,
    author: [128]u8 = undefined,
    language: [128]u8 = undefined,
    identifier: [128]u8 = undefined,
    cover_path: [192]u8 = undefined,
    embedded_font_count: u16 = 0,
    embedded_font_paths: [8][192]u8 = undefined,
    manifest_count: u16 = 0,
    manifest: [96]EpubManifestItem = undefined,
    opf_dir: [192]u8 = undefined,
    toc_path: [192]u8 = undefined,
    toc_kind: u8 = 0,
    toc_count: u16 = 0,
    toc: [64]EpubTocEntry = undefined,
    font_data: ?[*]const u8 = null,
    font_size: usize = 0,
    in_use: u8 = 0,
};

const BookHeader = extern struct {
    magic: [8]u8,
    format_version: u32,
    total_size: u32,
    flags: u32,
    title_off: u32,
    author_off: u32,
    language_off: u32,
    identifier_off: u32,
    cover_image_index: u32,
    chapter_count: u32,
    chapter_off: u32,
    node_count: u32,
    node_off: u32,
    attr_count: u32,
    attr_off: u32,
    stylesheet_count: u32,
    stylesheet_off: u32,
    image_count: u32,
    image_off: u32,
    string_off: u32,
    string_size: u32,
    image_pool_off: u32,
    image_pool_size: u32,
};

const BookChapter = extern struct {
    title_off: u32 = 0,
    href_off: u32 = 0,
    root_node: u32 = 0,
};

const BookNode = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    attr_count: u16 = 0,
    name_off: u32 = 0,
    text_off: u32 = 0,
    first_attr: u32 = 0,
    first_child: u32 = 0,
    next_sibling: u32 = 0,
};

const BookAttr = extern struct {
    name_off: u32 = 0,
    value_off: u32 = 0,
};

const BookStylesheet = extern struct {
    source_off: u32 = 0,
    scope_chapter: u32 = 0,
};

const BookImage = extern struct {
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

const RabookBuffers = extern struct {
    chapters: ?[*]BookChapter = null,
    nodes: ?[*]BookNode = null,
    attrs: ?[*]BookAttr = null,
    stylesheets: ?[*]BookStylesheet = null,
    images: ?[*]BookImage = null,
    string_pool: ?[*]u8 = null,
    image_pool: ?[*]u8 = null,
    out: ?[*]u8 = null,
    chapter_cap: u32 = 0,
    node_cap: u32 = 0,
    attr_cap: u32 = 0,
    stylesheet_cap: u32 = 0,
    image_cap: u32 = 0,
    string_cap: u32 = 0,
    image_pool_cap: u32 = 0,
    out_cap: u32 = 0,
};

const ImgArena = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

const RabookXmlWorkspace = extern struct {
    xml: XmlWorkspace = .{},
    element_nodes: [512]u32 = undefined,
    last_children: [512]u32 = undefined,
    attributes: [32]BookAttr = undefined,
};

const RabookPipelineScratch = extern struct {
    xhtml: ?[*]u8 = null,
    xhtml_cap: usize = 0,
    image_raw: ?[*]u8 = null,
    image_cap: usize = 0,
    img_arena: ?*ImgArena = null,
    gray: ?[*]u8 = null,
    gray_cap: u32 = 0,
    css: ?[*]u8 = null,
    css_cap: usize = 0,
    skip_images: bool = false,
    max_image_edge: u16 = 0,
    pixel_format: u8 = 0,
    xml_workspace: ?*RabookXmlWorkspace = null,
};

const RabookImportCompileFn = ?*const fn (?*anyopaque, ?*FsMount, [*:0]const u8, [*:0]const u8) callconv(.c) u16;

const RabookImportCfg = extern struct {
    mount: ?*FsMount = null,
    compile: RabookImportCompileFn = null,
    compile_ctx: ?*anyopaque = null,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
    format_version: u32 = 0,
    importer_version: u32 = 0,
};

const RabookImportCompilerCtx = extern struct {
    epub: ?*EpubBook = null,
    cache: ?*Vmem = null,
    cache_frames: ?[*]u8 = null,
    cache_frame_bytes: u32 = 0,
    cache_frame_count: u32 = 0,
    cache_meta: ?[*]VmemFrame = null,
    cache_keys: ?[*]VmemKey = null,
    cache_buckets: ?[*]i32 = null,
    cache_bucket_count: u32 = 0,
    bufs: ?*const RabookBuffers = null,
    scr: ?*const RabookPipelineScratch = null,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn fw_clock_rate_for(tree: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
extern fn ra8_sdramc_init() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_sdmmc_spi_transport_sci(ch: u8, pclk_hz: u32, pins: *const SdmmcSpiSciPins, out: *SdmmcSpiTransport) callconv(.c) u16;
extern fn ra8_sdmmc_spi_init(transport: *const SdmmcSpiTransport) callconv(.c) u16;
extern fn ra8_sdmmc_spi_bind_fs_backend(out_backend: *FsBackend) callconv(.c) u16;
extern fn ra8_fs_mount(backend: *const FsBackend, out_handle: *?*FsMount) callconv(.c) u16;
extern fn ra8_fs_format(backend: *const FsBackend, opts: *const FsFormatOpts) callconv(.c) u16;
extern fn ra8_fs_write_file(handle: *FsMount, path: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_fs_unlink(handle: *FsMount, path: [*:0]const u8) callconv(.c) u16;
extern fn ra8_fs_open(handle: *FsMount, path: [*:0]const u8, mode: u8, out_file: *?*FsFile) callconv(.c) u16;
extern fn ra8_fs_close(file: *FsFile) callconv(.c) u16;
extern fn ra8_fs_read(file: *FsFile, buf: [*]u8, max_len: u32, got_len: *u32) callconv(.c) u16;
extern fn ra8_fs_size(file: *FsFile, out_bytes: *u64) callconv(.c) u16;
extern fn book_validate(base: *const anyopaque, size: usize) callconv(.c) u16;
extern fn book_chapter_text(base: *const anyopaque, chapter_idx: u32, out: [*]u8, cap: usize, out_len: *usize) callconv(.c) u16;
extern fn rabook_import_open(cfg: *const RabookImportCfg, epub_path: [*:0]const u8, out_cache_path: [*]u8, cache_path_cap: u32, out_outcome: *u8) callconv(.c) u16;
extern fn rabook_import_compile_adapter(compile_ctx: ?*anyopaque, mount: ?*FsMount, epub_path: [*:0]const u8, out_path: [*:0]const u8) callconv(.c) u16;

var s_imp_scratch: [k_imp_scratch_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_cache_frames: [k_imp_cache_frames * k_imp_cache_frame_bytes]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_cache_meta: [k_imp_cache_frames]VmemFrame = @splat(.{});
var s_imp_cache_keys: [k_imp_cache_frames]VmemKey = @splat(.{});
var s_imp_cache_buckets: [k_imp_cache_buckets]i32 = @splat(0);
var s_imp_cache: Vmem = .{};
var s_imp_epub: EpubBook align(8) linksection(".sdram_data") = undefined;

var s_imp_chapters: [k_imp_chapter_cap]BookChapter align(8) linksection(".sdram_data") = undefined;
var s_imp_nodes: [k_imp_node_cap]BookNode align(8) linksection(".sdram_data") = undefined;
var s_imp_attrs: [k_imp_attr_cap]BookAttr align(8) linksection(".sdram_data") = undefined;
var s_imp_styles: [k_imp_style_cap]BookStylesheet align(8) linksection(".sdram_data") = undefined;
var s_imp_images: [k_imp_image_cap]BookImage align(8) linksection(".sdram_data") = undefined;
var s_imp_strpool: [k_imp_string_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_imgpool: [k_imp_imgpool_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_out: [k_imp_out_cap]u8 align(8) linksection(".sdram_data") = undefined;

var s_imp_xhtml: [k_imp_xhtml_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_xml_workspace: RabookXmlWorkspace align(8) linksection(".sdram_data") = undefined;
var s_imp_image_raw: [k_imp_imgraw_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_img_scratch: [k_imp_arena_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_gray: [k_imp_gray_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_css: [k_imp_css_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_imp_readback: [k_imp_readback_cap]u8 align(8) linksection(".sdram_data") = undefined;

var s_imp_bufs: RabookBuffers = .{};
var s_imp_scr: RabookPipelineScratch = .{};
var s_imp_arena: ImgArena = .{};
var s_imp_cookie: RabookImportCompilerCtx = .{};

const k_msg_boot = "import_reader: boot\r\n";
const k_msg_card_ok = "import_reader: card ready\r\n";
const k_msg_mounted = "import_reader: volume mounted\r\n";
const k_msg_miss = "import_reader: first open MISS -> compiled, cache=";
const k_msg_hit = "import_reader: second open HIT (no recompile), cache=";
const k_msg_cbytes = "import_reader: cache bytes=";
const k_msg_title = "import_reader: title=";
const k_msg_chaps = " chapters=";
const k_msg_ch = "import_reader: ch";
const k_msg_textlen = " textlen=";
const k_msg_eol = "\r\n";
const k_msg_pass = "import_reader: miss->compile->cache->hit->read PASS\r\n";
const k_msg_fail = "import_reader: FAIL ";

fn impPrint(msg: []const u8) void {
    if (msg.len == 0) return;
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn impPrintCstr(str: [*:0]const u8) void {
    var n: usize = 0;
    while (n < k_imp_str_max and str[n] != 0) : (n += 1) {}
    impPrint(str[0..n]);
}

fn impPrintUint(value: u32) void {
    var buf: [k_imp_dec_base]u8 = @splat(0);
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (v > 0 and n < k_imp_dec_base) {
        buf[n] = '0' + @as(u8, @intCast(v % k_imp_dec_base));
        n += 1;
        v /= k_imp_dec_base;
    }
    for (0..n) |i| {
        impPrint(buf[n - 1 - i ..][0..1]);
    }
}

fn impPanic(stage: []const u8) noreturn {
    impPrint(k_msg_fail);
    impPrint(stage);
    impPrint(k_msg_eol);
    _ = ra8_board_uart_console_flush();
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn impSetupOrHalt(out_pclka_hz: *u32) void {
    var pclka_hz: u32 = 0;
    const bringup_cfg = BringupCfg{ .console_baud = k_imp_uart_baud };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) impPanic("bringup");
    if (ra8_sdramc_init() != k_ra8_ok) impPanic("sdram");
    const clk_sci = FwClockModule{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (fw_clock_rate_for(ra8_board_clock(), clk_sci, &pclka_hz) != k_ra8_ok) impPanic("clocks");
    out_pclka_hz.* = pclka_hz;
}

fn impInitCardOrHalt(pclka_hz: u32) void {
    const pins = SdmmcSpiSciPins{
        .sck = k_imp_pin_sck,
        .cipo = k_imp_pin_cipo,
        .copi = k_imp_pin_copi,
        .cs = k_imp_pin_cs,
    };
    var transport = SdmmcSpiTransport{};
    if (ra8_sdmmc_spi_transport_sci(k_imp_spi_channel, pclka_hz, &pins, &transport) != k_ra8_ok) {
        impPanic("sd transport");
    }
    if (ra8_sdmmc_spi_init(&transport) != k_ra8_ok) impPanic("sd init");
    impPrint(k_msg_card_ok);
}

var s_fs_backend = FsBackend{};

fn impMountOrHalt(out_mount: *?*FsMount) void {
    if (ra8_sdmmc_spi_bind_fs_backend(&s_fs_backend) != k_ra8_ok) impPanic("sd backend");
    if (ra8_fs_mount(&s_fs_backend, out_mount) != k_ra8_ok) {
        const opts = FsFormatOpts{ .type = k_ra8_fs_type_fat32, .label = "RABOOK" };
        if (ra8_fs_format(&s_fs_backend, &opts) != k_ra8_ok or
            ra8_fs_mount(&s_fs_backend, out_mount) != k_ra8_ok)
        {
            impPanic("mount");
        }
    }
    impPrint(k_msg_mounted);
}

fn impProvisionOrHalt(mount: *FsMount) void {
    _ = ra8_fs_unlink(mount, "BOOK.rabook");
    _ = ra8_fs_unlink(mount, "BOOK.rabook.tmp");
    _ = ra8_fs_unlink(mount, "BOOK.rabook.mrk");
    var file: ?*FsFile = null;
    if (ra8_fs_open(mount, k_imp_epub_path, k_ra8_fs_mode_read, &file) == k_ra8_ok) {
        var sz: u64 = 0;
        const ok = (file != null and ra8_fs_size(file.?, &sz) == k_ra8_ok and sz > 0);
        if (file) |f| _ = ra8_fs_close(f);
        if (ok) return;
    }
    if (ra8_fs_write_file(mount, k_imp_epub_path, &fixture.k_epub_fixture, fixture.k_epub_fixture.len) != k_ra8_ok) {
        impPanic("provision");
    }
}

fn impBuildCookie() void {
    s_imp_bufs = .{
        .chapters = &s_imp_chapters,
        .chapter_cap = @intCast(k_imp_chapter_cap),
        .nodes = &s_imp_nodes,
        .node_cap = @intCast(k_imp_node_cap),
        .attrs = &s_imp_attrs,
        .attr_cap = @intCast(k_imp_attr_cap),
        .stylesheets = &s_imp_styles,
        .stylesheet_cap = @intCast(k_imp_style_cap),
        .images = &s_imp_images,
        .image_cap = @intCast(k_imp_image_cap),
        .string_pool = &s_imp_strpool,
        .string_cap = @intCast(k_imp_string_cap),
        .image_pool = &s_imp_imgpool,
        .image_pool_cap = @intCast(k_imp_imgpool_cap),
        .out = &s_imp_out,
        .out_cap = @intCast(k_imp_out_cap),
    };
    s_imp_arena = .{
        .base = &s_imp_img_scratch,
        .cap = s_imp_img_scratch.len,
        .offset = 0,
        .live = 0,
        .high_water = 0,
    };
    s_imp_scr = .{
        .xhtml = &s_imp_xhtml,
        .xhtml_cap = s_imp_xhtml.len,
        .image_raw = &s_imp_image_raw,
        .image_cap = s_imp_image_raw.len,
        .img_arena = &s_imp_arena,
        .gray = &s_imp_gray,
        .gray_cap = @intCast(k_imp_gray_cap),
        .css = &s_imp_css,
        .css_cap = s_imp_css.len,
        .xml_workspace = &s_imp_xml_workspace,
    };
    s_imp_cookie = .{
        .epub = &s_imp_epub,
        .cache = &s_imp_cache,
        .cache_frames = &s_imp_cache_frames,
        .cache_frame_bytes = @intCast(k_imp_cache_frame_bytes),
        .cache_frame_count = @intCast(k_imp_cache_frames),
        .cache_meta = &s_imp_cache_meta,
        .cache_keys = &s_imp_cache_keys,
        .cache_buckets = &s_imp_cache_buckets,
        .cache_bucket_count = @intCast(k_imp_cache_buckets),
        .bufs = &s_imp_bufs,
        .scr = &s_imp_scr,
    };
}

fn impMakeCfg(mount: *FsMount) RabookImportCfg {
    return .{
        .mount = mount,
        .compile = rabook_import_compile_adapter,
        .compile_ctx = &s_imp_cookie,
        .scratch = &s_imp_scratch,
        .scratch_cap = @intCast(k_imp_scratch_cap),
        .format_version = k_imp_format_version,
        .importer_version = k_imp_importer_version,
    };
}

fn impReadCache(mount: *FsMount, path: [*:0]const u8, out_len: *u32) u16 {
    var file: ?*FsFile = null;
    var err = ra8_fs_open(mount, path, k_ra8_fs_mode_read, &file);
    if (err != k_ra8_ok) return err;
    const f = file orelse return k_ra8_err_no_mem;
    var size: u64 = 0;
    err = ra8_fs_size(f, &size);
    if (err != k_ra8_ok) {
        _ = ra8_fs_close(f);
        return err;
    }
    if (size > s_imp_readback.len) {
        _ = ra8_fs_close(f);
        return k_ra8_err_no_mem;
    }
    var got: u32 = 0;
    err = ra8_fs_read(f, &s_imp_readback, @intCast(s_imp_readback.len), &got);
    _ = ra8_fs_close(f);
    if (err != k_ra8_ok) return err;
    out_len.* = got;
    return k_ra8_ok;
}

fn impWalkBook(len: u32) u16 {
    const base: *const anyopaque = @ptrCast(&s_imp_readback);
    const err = book_validate(base, len);
    if (err != k_ra8_ok) return err;
    const hdr: *const BookHeader = @ptrCast(@alignCast(base));
    const bytes: [*]const u8 = @ptrCast(base);
    impPrint(k_msg_title);
    impPrintCstr(@ptrCast(bytes + hdr.title_off));
    impPrint(k_msg_chaps);
    impPrintUint(hdr.chapter_count);
    impPrint(k_msg_eol);

    for (0..hdr.chapter_count) |ci_u| {
        const ci: u32 = @intCast(ci_u);
        var tlen: usize = 0;
        const cerr = book_chapter_text(base, ci, &s_imp_xhtml, s_imp_xhtml.len, &tlen);
        if (cerr != k_ra8_ok) return cerr;
        impPrint(k_msg_ch);
        impPrintUint(ci);
        impPrint(k_msg_textlen);
        impPrintUint(@intCast(tlen));
        impPrint(k_msg_eol);
    }
    return k_ra8_ok;
}

fn impRun(mount: *FsMount) void {
    const cfg = impMakeCfg(mount);
    var out: u8 = k_rabook_import_hit;
    var path1: [k_imp_path_cap]u8 = @splat(0);
    var path2: [k_imp_path_cap]u8 = @splat(0);

    if (rabook_import_open(&cfg, k_imp_epub_path, &path1, @intCast(path1.len), &out) != k_ra8_ok) {
        impPanic("import compile");
    }
    if (out != k_rabook_import_compiled) impPanic("expected miss");
    impPrint(k_msg_miss);
    impPrintCstr(@ptrCast(&path1));
    impPrint(k_msg_eol);

    var cache_len: u32 = 0;
    if (impReadCache(mount, @ptrCast(&path1), &cache_len) != k_ra8_ok) impPanic("cache read");
    impPrint(k_msg_cbytes);
    impPrintUint(cache_len);
    impPrint(k_msg_eol);

    if (rabook_import_open(&cfg, k_imp_epub_path, &path2, @intCast(path2.len), &out) != k_ra8_ok) {
        impPanic("import reopen");
    }
    if (out != k_rabook_import_hit) impPanic("expected hit");
    impPrint(k_msg_hit);
    impPrintCstr(@ptrCast(&path2));
    impPrint(k_msg_eol);

    if (impReadCache(mount, @ptrCast(&path2), &cache_len) != k_ra8_ok) impPanic("cache reread");
    if (impWalkBook(cache_len) != k_ra8_ok) impPanic("book walk");
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    impSetupOrHalt(&pclka_hz);
    ra8_isr_globals_enable();
    ra8_log_init();
    impPrint(k_msg_boot);

    impInitCardOrHalt(pclka_hz);

    var mount: ?*FsMount = null;
    impMountOrHalt(&mount);

    const m = mount orelse impPanic("mount");
    impProvisionOrHalt(m);
    impBuildCookie();
    impRun(m);

    impPrint(k_msg_pass);
    _ = ra8_board_uart_console_flush();
    while (true) {
        asm volatile ("wfi");
    }
}
