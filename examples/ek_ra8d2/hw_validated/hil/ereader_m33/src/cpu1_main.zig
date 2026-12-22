//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) held-page renderer + touch page-turn loop for ereader_m33.

const std = @import("std");
const fixture = @import("rabook_fixture.zig");

pub const panic = std.debug.no_panic;

const k_erm33_mailbox_addr: usize = 0x2210_0000;
const k_erm33_fb_width: u16 = 256;
const k_erm33_fb_height: u16 = 64;
const k_erm33_fb_stride: u32 = 512;
const k_erm33_fb_bytes: usize = 32_768;
const k_erm33_fb_cols: usize = 32;
const k_erm33_fb_rows: usize = 4;
const k_erm33_fb_format_rgb565: u8 = 2;
const k_erm33_glyph_h: i32 = 16;
const k_erm33_paper: u32 = 0xFFFFFF;
const k_erm33_ink: u32 = 0x000000;
const k_erm33_page_chars: usize = 128;
const k_erm33_m33_sig: u32 = 0x3352_4452;
const k_erm33_status_ok: u32 = 1;
const k_erm33_status_bad_book: u32 = 2;
const k_erm33_status_render_fail: u32 = 3;
const k_erm33_max_turns: u32 = 3;
const k_erm33_touch_dwell: u32 = 4096;
const k_m33_ack_budget: u32 = 50_000_000;

const k_walk_iter_max: usize = 4096;
const k_walk_stack_depth: usize = 64;
const k_max_chapters: u32 = 32;
const k_max_nodes: u32 = 4096;
const k_book_nil: u32 = 0xFFFF_FFFF;
const k_book_format_version: u32 = 1;
const k_book_sizeof_header: usize = 100;
const k_book_node_text: u8 = 1;

const k_crc32_init: u32 = 0xFFFF_FFFF;
const k_crc32_poly: u32 = 0xEDB8_8320;
const k_cpu1_ipc_wake_channel: u8 = 0;
const k_ra8_ipc_irq_event_0: u8 = 0;
const k_ra8_ok: c_int = 0;

const Erm33Mailbox = extern struct {
    magic: u32,
    m33_sig: u32,
    status: u32,
    fb_base: u32,
    fb_width: u32,
    fb_height: u32,
    fb_stride: u32,
    fb_format: u32,
    fb_crc: u32,
    glyph_count: u32,
    done: u32,
    turn_req: u32,
    turn_ack: u32,
    turn_done: u32,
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

const BookChapter = extern struct {
    title_off: u32,
    href_off: u32,
    root_node: u32,
};

const BookNode = extern struct {
    kind: u8,
    reserved: u8,
    attr_count: u16,
    name_off: u32,
    text_off: u32,
    first_attr: u32,
    first_child: u32,
    next_sibling: u32,
};

extern const fw_gfx_font_8x16: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u32;
extern const g_ra8_ls_cpu1_data_end: u32;
extern const g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern const g_ra8_ls_cpu1_bss_end: u32;

inline fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) c_int {
    const Abi = struct {
        extern fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init(fb, width, height, format));
}
inline fn fw_gfx_clear(color: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, str, font, fg, bg));
}
inline fn ra8_ipc_send_event(channel: u8, event_id: u8) c_int {
    const Abi = struct {
        extern fn ra8_ipc_send_event(channel: u8, event_id: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ipc_send_event(channel, event_id));
}

var s_framebuffer: [k_erm33_fb_bytes]u8 align(8) linksection(".sdram_bss") = undefined;

fn collectChapterText(base: [*]const u8, root: u32, node_count: u32, out: *[k_erm33_page_chars]u8) usize {
    if (root == k_book_nil) return 0;
    const hdr: *const BookHeader = @ptrCast(@alignCast(base));
    const nodes: [*]const BookNode = @ptrCast(@alignCast(base + hdr.node_off));
    var stack: [k_walk_stack_depth]u32 = @splat(0);
    var sp: usize = 0;
    const first = nodes[root].first_child;
    if (first != k_book_nil) {
        stack[0] = first;
        sp = 1;
    }
    var len: usize = 0;
    for (0..k_walk_iter_max) |_| {
        if (sp == 0 or len >= out.len) break;
        sp -= 1;
        const n = stack[sp];
        if (n >= node_count) continue;
        const node = &nodes[n];
        if (node.next_sibling != k_book_nil and sp < stack.len) {
            stack[sp] = node.next_sibling;
            sp += 1;
        }
        if (node.kind == k_book_node_text) {
            const txt_ptr: [*]const u8 = base + hdr.string_off + node.text_off;
            var i: usize = 0;
            while (i < 1024 and len < out.len and txt_ptr[i] != 0) : (i += 1) {
                out[len] = txt_ptr[i];
                len += 1;
            }
        } else if (node.first_child != k_book_nil and sp < stack.len) {
            stack[sp] = node.first_child;
            sp += 1;
        }
    }
    return len;
}

fn renderPage(text: *const [k_erm33_page_chars]u8, len: usize) bool {
    if (fw_gfx_init(&s_framebuffer, k_erm33_fb_width, k_erm33_fb_height, k_erm33_fb_format_rgb565) != k_ra8_ok) return false;
    if (fw_gfx_clear(k_erm33_paper) != k_ra8_ok) return false;
    for (0..k_erm33_fb_rows) |row| {
        var line: [k_erm33_fb_cols + 1]u8 = @splat(0);
        var cols: usize = 0;
        for (0..k_erm33_fb_cols) |col| {
            const idx = (row * k_erm33_fb_cols) + col;
            if (idx >= len) break;
            line[cols] = text[idx];
            cols += 1;
        }
        line[cols] = 0;
        if (cols == 0) continue;
        const y: i32 = @intCast(row * k_erm33_glyph_h);
        if (fw_gfx_text_out(0, y, @ptrCast(&line), &fw_gfx_font_8x16, k_erm33_ink, k_erm33_paper) != k_ra8_ok) return false;
    }
    return true;
}

fn fbCrc32() u32 {
    var crc = k_crc32_init;
    for (s_framebuffer) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = 0 -% (crc & 1);
            crc = (crc >> 1) ^ (k_crc32_poly & mask);
        }
    }
    return crc ^ k_crc32_init;
}

fn publishPage(mb: *volatile Erm33Mailbox, crc: u32, glyphs: u32) void {
    mb.fb_base = @intFromPtr(&s_framebuffer);
    mb.fb_width = k_erm33_fb_width;
    mb.fb_height = k_erm33_fb_height;
    mb.fb_stride = k_erm33_fb_stride;
    mb.fb_format = k_erm33_fb_format_rgb565;
    mb.glyph_count = glyphs;
    mb.fb_crc = crc;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn bookIsValid(base: [*]const u8, size: usize) bool {
    if (size < k_book_sizeof_header) return false;
    const hdr: *const BookHeader = @ptrCast(@alignCast(base));
    if (!std.mem.eql(u8, hdr.magic[0..7], "RABOOK1")) return false;
    if (hdr.format_version != k_book_format_version or hdr.total_size != size) return false;
    if (hdr.chapter_count == 0 or hdr.chapter_count > k_max_chapters) return false;
    return hdr.node_count > 0 and hdr.node_count <= k_max_nodes;
}

fn renderHeldPage(base: [*]const u8, out_crc: *u32, out_glyphs: *u32) bool {
    const hdr: *const BookHeader = @ptrCast(@alignCast(base));
    const chapters: [*]const BookChapter = @ptrCast(@alignCast(base + hdr.chapter_off));
    var page_text: [k_erm33_page_chars]u8 = @splat(0);
    const glyphs = collectChapterText(base, chapters[0].root_node, hdr.node_count, &page_text);
    if (!renderPage(&page_text, glyphs)) return false;
    asm volatile ("dsb" ::: .{ .memory = true });
    out_crc.* = fbCrc32();
    out_glyphs.* = @intCast(glyphs);
    return true;
}

fn runPageTurns(mb: *volatile Erm33Mailbox, base: [*]const u8) void {
    var turn: u32 = 1;
    while (turn <= k_erm33_max_turns) : (turn += 1) {
        var spin: u32 = 0;
        var i: u32 = 0;
        while (i < k_erm33_touch_dwell) : (i += 1) {
            @as(*volatile u32, @ptrCast(&spin)).* +%= 1;
        }
        mb.turn_req = turn;
        asm volatile ("dsb" ::: .{ .memory = true });
        _ = ra8_ipc_send_event(k_cpu1_ipc_wake_channel, k_ra8_ipc_irq_event_0);
        var wait: u32 = 0;
        while (wait < k_m33_ack_budget) : (wait += 1) {
            if (mb.turn_ack >= turn) break;
        }
        if (mb.turn_ack < turn) return;
        var crc: u32 = 0;
        var glyphs: u32 = 0;
        if (renderHeldPage(base, &crc, &glyphs)) publishPage(mb, crc, glyphs);
        mb.turn_done = turn;
        asm volatile ("dsb" ::: .{ .memory = true });
    }
}

fn cpu1Park() noreturn {
    while (true) asm volatile ("nop");
}

fn cpu1Fail(mb: *volatile Erm33Mailbox, status: u32) noreturn {
    mb.status = status;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.done = 1;
    asm volatile ("dsb" ::: .{ .memory = true });
    cpu1Park();
}

fn cpu1RunReader() noreturn {
    const mb: *volatile Erm33Mailbox = @ptrFromInt(k_erm33_mailbox_addr);
    mb.m33_sig = k_erm33_m33_sig;
    asm volatile ("dsb" ::: .{ .memory = true });
    const base: [*]const u8 = &fixture.k_rabook_fixture;
    if (!bookIsValid(base, fixture.k_rabook_fixture.len)) {
        cpu1Fail(mb, k_erm33_status_bad_book);
    }
    var crc: u32 = 0;
    var glyphs: u32 = 0;
    if (!renderHeldPage(base, &crc, &glyphs)) {
        cpu1Fail(mb, k_erm33_status_render_fail);
    }
    publishPage(mb, crc, glyphs);
    mb.status = k_erm33_status_ok;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.done = 1;
    asm volatile ("dsb" ::: .{ .memory = true });
    runPageTurns(mb, base);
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
    cpu1RunReader();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    while (true) asm volatile ("nop");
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
