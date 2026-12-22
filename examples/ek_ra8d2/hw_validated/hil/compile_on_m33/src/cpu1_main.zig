//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) RABOOK1 emitter for compile_on_m33.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_board_shared_ram_base: usize = 0x2210_0000;
const k_com33_blob_addr: usize = k_ra8_board_shared_ram_base + 0x8100;
const k_com33_blob_cap: u32 = 8192;

const k_com33_req_magic: u32 = 0x5245_5130;
const k_com33_m33_sig: u32 = 0x4D33_C0DE;
const k_com33_status_ok: u32 = 1;
const k_com33_status_build_fail: u32 = 2;
const k_com33_status_no_request: u32 = 4;
const k_com33_status_fault: u32 = 5;

const k_arena_chapters: usize = 8;
const k_arena_nodes: usize = 256;
const k_arena_attrs: usize = 64;
const k_arena_styles: usize = 4;
const k_arena_images: usize = 8;
const k_arena_string: usize = 8 * 1024;
const k_arena_imgpool: usize = 64 * 1024;
const k_arena_xhtml: usize = 16 * 1024;
const k_arena_imgraw: usize = 16 * 1024;
const k_arena_css: usize = 16 * 1024;

const k_cpu1_ipc_wake_channel: u8 = 0;
const k_ra8_ipc_irq_event_0: u8 = 0;
const k_ra8_ok: c_int = 0;

const Com33Mailbox = extern struct {
    magic: u32,
    req_magic: u32,
    epub_base: u32,
    epub_len: u32,
    out_base: u32,
    out_cap: u32,
    m33_sig: u32,
    status: u32,
    blob_base: u32,
    blob_len: u32,
    blob_crc: u32,
    chapter_count: u32,
    done: u32,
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
    crc32_val: u32,
};

const EpubBook = extern struct { raw: [233_424]u8 align(8) };
const RabookXmlWorkspace = extern struct { raw: [8448]u8 align(4) };
const BookChapter = extern struct { raw: [12]u8 align(4) };
const BookNode = extern struct { raw: [24]u8 align(4) };
const BookAttr = extern struct { raw: [8]u8 align(4) };
const BookStylesheet = extern struct { raw: [8]u8 align(4) };
const BookImage = extern struct { raw: [24]u8 align(4) };

const EpubMemMedia = extern struct {
    data: [*]const u8,
    size: usize,
};

const Ra8RabookBuffers = extern struct {
    chapters: [*]BookChapter,
    nodes: [*]BookNode,
    attrs: [*]BookAttr,
    stylesheets: [*]BookStylesheet,
    images: [*]BookImage,
    string_pool: [*]u8,
    image_pool: [*]u8,
    out: [*]u8,
    chapter_cap: u32,
    node_cap: u32,
    attr_cap: u32,
    stylesheet_cap: u32,
    image_cap: u32,
    string_cap: u32,
    image_pool_cap: u32,
    out_cap: u32,
};

const Ra8RabookPipelineScratch = extern struct {
    xhtml: [*]u8,
    xhtml_cap: usize,
    image_raw: [*]u8,
    image_cap: usize,
    img_arena: ?*anyopaque = null,
    gray: ?*anyopaque = null,
    gray_cap: u32 = 0,
    css: [*]u8,
    css_cap: usize,
    skip_images: bool = false,
    max_image_edge: u16 = 0,
    pixel_format: u8 = 0,
    xml_workspace: *RabookXmlWorkspace,
};

extern const g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u32;
extern const g_ra8_ls_cpu1_data_end: u32;
extern const g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern const g_ra8_ls_cpu1_bss_end: u32;

inline fn epub_open(media: *const EpubMemMedia, path: [*:0]const u8, out_book: *EpubBook) c_int {
    const Abi = struct {
        extern fn epub_open(media: *const EpubMemMedia, path: [*:0]const u8, out_book: *EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_open(media, path, out_book));
}
inline fn epub_close(book: *EpubBook) c_int {
    const Abi = struct {
        extern fn epub_close(book: *EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_close(book));
}
extern fn rabook_compile_from_epub_to_buffer(
    epub: *EpubBook,
    bufs: *const Ra8RabookBuffers,
    scr: *const Ra8RabookPipelineScratch,
    out_blob: *?*const anyopaque,
    out_len: *u32,
) c_int;
inline fn ra8_ipc_send_event(channel: u8, event_id: u8) c_int {
    const Abi = struct {
        extern fn ra8_ipc_send_event(channel: u8, event_id: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ipc_send_event(channel, event_id));
}

var s_book: EpubBook align(8) linksection(".sdram_bss") = undefined;
var s_chapters: [k_arena_chapters]BookChapter align(8) linksection(".sdram_bss") = undefined;
var s_nodes: [k_arena_nodes]BookNode align(8) linksection(".sdram_bss") = undefined;
var s_attrs: [k_arena_attrs]BookAttr align(8) linksection(".sdram_bss") = undefined;
var s_styles: [k_arena_styles]BookStylesheet align(8) linksection(".sdram_bss") = undefined;
var s_images: [k_arena_images]BookImage align(8) linksection(".sdram_bss") = undefined;
var s_string_pool: [k_arena_string]u8 align(8) linksection(".sdram_bss") = undefined;
var s_image_pool: [k_arena_imgpool]u8 align(8) linksection(".sdram_bss") = undefined;
var s_xhtml: [k_arena_xhtml]u8 align(8) linksection(".sdram_bss") = undefined;
var s_xml_workspace: RabookXmlWorkspace align(8) linksection(".sdram_bss") = undefined;
var s_image_raw: [k_arena_imgraw]u8 align(8) linksection(".sdram_bss") = undefined;
var s_css: [k_arena_css]u8 align(8) linksection(".sdram_bss") = undefined;

fn compileFixture(mb: *const volatile Com33Mailbox, out_blob: *?*const anyopaque, out_len: *u32) bool {
    @memset(&s_book.raw, 0);
    const media = EpubMemMedia{
        .data = @ptrFromInt(mb.epub_base),
        .size = mb.epub_len,
    };
    if (epub_open(&media, "rabook.epub", &s_book) != k_ra8_ok) return false;
    const out_ptr: [*]u8 = @ptrFromInt(k_com33_blob_addr);
    const buf = Ra8RabookBuffers{
        .chapters = &s_chapters,
        .nodes = &s_nodes,
        .attrs = &s_attrs,
        .stylesheets = &s_styles,
        .images = &s_images,
        .string_pool = &s_string_pool,
        .image_pool = &s_image_pool,
        .out = out_ptr,
        .chapter_cap = k_arena_chapters,
        .node_cap = k_arena_nodes,
        .attr_cap = k_arena_attrs,
        .stylesheet_cap = k_arena_styles,
        .image_cap = k_arena_images,
        .string_cap = k_arena_string,
        .image_pool_cap = k_arena_imgpool,
        .out_cap = k_com33_blob_cap,
    };
    const scr = Ra8RabookPipelineScratch{
        .xhtml = &s_xhtml,
        .xhtml_cap = s_xhtml.len,
        .image_raw = &s_image_raw,
        .image_cap = s_image_raw.len,
        .css = &s_css,
        .css_cap = s_css.len,
        .xml_workspace = &s_xml_workspace,
    };
    const rc = rabook_compile_from_epub_to_buffer(&s_book, &buf, &scr, out_blob, out_len);
    _ = epub_close(&s_book);
    return rc == k_ra8_ok;
}

fn publishResult(mb: *volatile Com33Mailbox, blob: ?*const anyopaque, len: u32, ok: bool) void {
    if (ok and len > 0 and blob != null) {
        const ptr = blob.?;
        const hdr: *const BookHeader = @ptrCast(@alignCast(ptr));
        mb.blob_base = @intFromPtr(ptr);
        mb.blob_len = len;
        mb.blob_crc = hdr.crc32_val;
        mb.chapter_count = hdr.chapter_count;
        asm volatile ("dsb" ::: .{ .memory = true });
        mb.status = k_com33_status_ok;
    } else {
        mb.status = k_com33_status_build_fail;
    }
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.done = 1;
}

fn notifyM85() void {
    _ = ra8_ipc_send_event(k_cpu1_ipc_wake_channel, k_ra8_ipc_irq_event_0);
}

fn cpu1Park() noreturn {
    while (true) asm volatile ("nop");
}

fn cpu1RunCompile() noreturn {
    const mb: *volatile Com33Mailbox = @ptrFromInt(k_ra8_board_shared_ram_base);
    mb.m33_sig = k_com33_m33_sig;
    asm volatile ("dsb" ::: .{ .memory = true });
    asm volatile ("dmb" ::: .{ .memory = true });
    if (mb.req_magic != k_com33_req_magic) {
        mb.status = k_com33_status_no_request;
        asm volatile ("dsb" ::: .{ .memory = true });
        mb.done = 1;
        asm volatile ("dsb" ::: .{ .memory = true });
        notifyM85();
        cpu1Park();
    }
    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    const ok = compileFixture(mb, &blob, &len);
    publishResult(mb, blob, len, ok);
    notifyM85();
    cpu1Park();
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    var dst: [*]u32 = @ptrCast(&g_ra8_ls_cpu1_data_start);
    const dst_end: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_end);
    var src: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_load);
    while (@intFromPtr(dst) < @intFromPtr(dst_end)) {
        dst[0] = src[0];
        dst += 1;
        src += 1;
    }
    var bss: [*]u32 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
    const bss_end: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_bss_end);
    while (@intFromPtr(bss) < @intFromPtr(bss_end)) {
        bss[0] = 0;
        bss += 1;
    }
    cpu1RunCompile();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    const mb: *volatile Com33Mailbox = @ptrFromInt(k_ra8_board_shared_ram_base);
    mb.status = k_com33_status_fault;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.done = 1;
    asm volatile ("dsb" ::: .{ .memory = true });
    notifyM85();
    cpu1Park();
}

export const g_cpu1_vector_table: [8]*const anyopaque linksection(".cpu1_vectors") = .{
    &g_ra8_ls_cpu1_stack_top,
    &cpu1_reset_handler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
};
