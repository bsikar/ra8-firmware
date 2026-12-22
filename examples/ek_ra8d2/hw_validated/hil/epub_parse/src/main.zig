//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: epub parse layer runs on the target (ported from main.c).

const fixture = @import("fixture.zig");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

const k_ep_uart_baud: u32 = 115200;
const k_ep_expect_chap: u16 = 2;
const k_ep_chap_cap: usize = 4096;
const k_ep_crc_init: u32 = 0xFFFFFFFF;
const k_ep_crc_poly: u32 = 0xEDB88320;
const k_ep_crc_bits: u32 = 8;
const k_ep_hex_nibbles: u32 = 8;
const k_ep_nibble_bits: u5 = 4;
const k_ep_nibble_mask: u32 = 0x0F;
const k_ep_dec_ten: u32 = 10;

const epub_book_bytes: usize = 233424;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const epub_mem_media_t = extern struct {
    data: [*]const u8,
    size: usize,
};

const epub_metadata_t = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    language: ?[*:0]const u8 = null,
    identifier: ?[*:0]const u8 = null,
};

const epub_book_t = extern struct {
    raw: [epub_book_bytes]u8 align(8) = @splat(0),
};

comptime {
    if (@sizeOf(ra8_board_bringup_cfg_t) != 12) @compileError("bringup_cfg");
    if (@sizeOf(ra8_board_bringup_out_t) != 8) @compileError("bringup_out");
    if (@sizeOf(epub_metadata_t) != 16) @compileError("metadata");
    if (@sizeOf(epub_book_t) != 233424 or @alignOf(epub_book_t) != 8) @compileError("epub_book_t");
}

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn epub_open(media: *const epub_mem_media_t, path: [*:0]const u8, out_book: *epub_book_t) callconv(.c) ra8_err_t;
extern fn epub_get_chapter_count(book: *const epub_book_t, out_count: *u16) callconv(.c) ra8_err_t;
extern fn epub_load_chapter(book: *epub_book_t, chapter: u16, buf: [*]u8, cap: usize, out_len: *usize) callconv(.c) ra8_err_t;
extern fn epub_get_metadata(book: *const epub_book_t, out_meta: *epub_metadata_t) callconv(.c) ra8_err_t;

var s_book: epub_book_t = .{};
var s_chapter: [k_ep_chap_cap]u8 = @splat(0);

const k_msg_boot = "epub-parse-hil: boot\r\n";
const k_msg_fail = "epub-parse-hil: FAIL init\r\n";
const k_msg_open = "epub: FAIL open\r\n";
const k_msg_chap = "epub: FAIL chapters\r\n";
const k_msg_load = "epub: FAIL load\r\n";
const k_msg_meta = "epub: FAIL meta\r\n";
const k_msg_pre = "epub: chapters=";
const k_msg_crc = " ch0_crc=";
const k_msg_ok = " PASS\r\n";

fn epPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn epPanicHalt(msg: []const u8) noreturn {
    epPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn epCrc32(data: []const u8) u32 {
    var crc: u32 = k_ep_crc_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u32 = 0;
        while (bit < k_ep_crc_bits) : (bit += 1) {
            const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
            crc = (crc >> 1) ^ (k_ep_crc_poly & mask);
        }
    }
    return ~crc;
}

fn epPrintHex(value: u32) void {
    var buf: [k_ep_hex_nibbles]u8 = undefined;
    var i: u32 = 0;
    while (i < k_ep_hex_nibbles) : (i += 1) {
        const shift: u5 = @intCast((k_ep_hex_nibbles - 1 - i) * k_ep_nibble_bits);
        const nib: u8 = @intCast((value >> shift) & k_ep_nibble_mask);
        buf[i] = if (nib < k_ep_dec_ten) ('0' + nib) else ('A' + (nib - @as(u8, k_ep_dec_ten)));
    }
    epPrint(&buf);
}

fn epPrintUint(value_in: u32) void {
    var value = value_in;
    var buf: [k_ep_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_ep_dec_ten) {
        buf[n] = @intCast('0' + (value % k_ep_dec_ten));
        n += 1;
        value /= k_ep_dec_ten;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        epPrint(buf[n - 1 - i ..][0..1]);
    }
}

fn epSetupOrHalt() void {
    const bringup_cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_ep_uart_baud };
    var bringup_out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        epPanicHalt(k_msg_fail);
    }
}

fn epParseOrHalt(out_crc: *u32) u16 {
    const media: epub_mem_media_t = .{
        .data = &fixture.k_epub_fixture,
        .size = fixture.k_epub_fixture.len,
    };
    if (epub_open(&media, "book.epub", &s_book) != k_ra8_ok) {
        epPanicHalt(k_msg_open);
    }
    var chapters: u16 = 0;
    if (epub_get_chapter_count(&s_book, &chapters) != k_ra8_ok or chapters != k_ep_expect_chap) {
        epPanicHalt(k_msg_chap);
    }
    var got: usize = 0;
    if (epub_load_chapter(&s_book, 0, &s_chapter, s_chapter.len, &got) != k_ra8_ok or got == 0) {
        epPanicHalt(k_msg_load);
    }
    var meta: epub_metadata_t = .{};
    if (epub_get_metadata(&s_book, &meta) != k_ra8_ok) {
        epPanicHalt(k_msg_meta);
    }
    out_crc.* = epCrc32(s_chapter[0..got]);
    return chapters;
}

pub fn main() void {
    epSetupOrHalt();
    ra8_isr_globals_enable();
    epPrint(k_msg_boot);

    var ch0_crc: u32 = 0;
    const chapters = epParseOrHalt(&ch0_crc);

    epPrint(k_msg_pre);
    epPrintUint(chapters);
    epPrint(k_msg_crc);
    epPrintHex(ch0_crc);
    epPrint(k_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
