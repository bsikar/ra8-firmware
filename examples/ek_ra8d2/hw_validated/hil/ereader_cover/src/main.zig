//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: EPUB cover-art extraction + decode + render.

const std = @import("std");
const fixture = @import("epub_cover_fixture.zig");

pub const panic = std.debug.no_panic;

const k_ec_uart_baud: u32 = 115_200;
const k_ec_fb_w: u16 = 160;
const k_ec_fb_h: u16 = 120;
const k_ec_arena_bytes: usize = 128 * 1024;
const k_ec_cover_cap: usize = 64 * 1024;
const k_ec_col_bg: u32 = 0x202028;
const k_ec_fnv_offset: u32 = 0x811C9DC5;
const k_ec_fnv_prime: u32 = 0x01000193;
const k_ec_hex_nibbles: usize = 8;
const k_ec_dec_ten: usize = 10;

const k_ra8_ok: c_int = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;

const EpubBook = extern struct {
    raw: [233_424]u8 align(8),
};

const EpubMemMedia = extern struct {
    data: [*]const u8,
    size: usize,
};

const Ra8ImgArena = extern struct {
    base: [*]u8,
    cap: usize,
    offset: usize,
    live: usize,
    high_water: usize = 0,
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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
extern fn ra8_isr_globals_enable() void;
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
inline fn epub_open(media: *const anyopaque, path: [*:0]const u8, out_book: *EpubBook) c_int {
    const Abi = struct {
        extern fn epub_open(media: *const anyopaque, path: [*:0]const u8, out_book: *EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_open(media, path, out_book));
}
inline fn epub_get_cover_image(book: *EpubBook, out_buf: [*]u8, max_len: usize, got_len: *usize) c_int {
    const Abi = struct {
        extern fn epub_get_cover_image(book: *EpubBook, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_cover_image(book, out_buf, max_len, got_len));
}
extern fn ra8_img_decode_blit(
    arena: *Ra8ImgArena,
    bytes: [*]const u8,
    len: usize,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) c_int;

var s_book: EpubBook = undefined;
var s_cover: [k_ec_cover_cap]u8 = undefined;
var s_framebuffer: [@as(usize, k_ec_fb_h) * @as(usize, k_ec_fb_w)]u16 = undefined;
var s_img_arena: [k_ec_arena_bytes]u8 = undefined;

const k_msg_boot = "ereader-cover-hil: boot\r\n";
const k_msg_fail = "ereader-cover-hil: FAIL init\r\n";
const k_msg_open = "ereader-cover-hil: FAIL open\r\n";
const k_msg_cov = "ereader-cover-hil: FAIL cover\r\n";
const k_msg_derr = "ereader-cover-hil: FAIL decode\r\n";
const k_msg_pre = "ereader-cover-hil: cover ";
const k_msg_x = "x";
const k_msg_crc = " crc=";
const k_msg_ok = " PASS\r\n";

fn ecPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn ecPanicHalt(msg: []const u8) noreturn {
    ecPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn ecFramebufferHash() u32 {
    const bytes = std.mem.sliceAsBytes(&s_framebuffer);
    var hsh: u32 = k_ec_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ @as(u32, b)) *% k_ec_fnv_prime;
    }
    return hsh;
}

fn ecPrintHex(value: u32) void {
    var buf: [k_ec_hex_nibbles]u8 = undefined;
    for (0..k_ec_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_ec_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    ecPrint(&buf);
}

fn ecPrintUint(value_in: u32) void {
    var buf: [k_ec_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_ec_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ecPrint(buf[n - 1 - i .. n - i]);
    }
}

fn ecSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_ec_uart_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        ecPanicHalt(k_msg_fail);
    }
}

fn ecRenderCoverOrHalt(out_w: *i32, out_h: *i32) usize {
    @memset(&s_book.raw, 0);
    const media = EpubMemMedia{
        .data = &fixture.bytes,
        .size = fixture.bytes.len,
    };
    if (epub_open(&media, "book.epub", &s_book) != k_ra8_ok) {
        ecPanicHalt(k_msg_open);
    }
    var cover_len: usize = 0;
    if (epub_get_cover_image(&s_book, &s_cover, s_cover.len, &cover_len) != k_ra8_ok or cover_len == 0) {
        ecPanicHalt(k_msg_cov);
    }
    var arena = Ra8ImgArena{
        .base = &s_img_arena,
        .cap = s_img_arena.len,
        .offset = 0,
        .live = 0,
        .high_water = 0,
    };
    if (ra8_img_decode_blit(&arena, &s_cover, cover_len, 0, 0, k_ec_fb_w, k_ec_fb_h, out_w, out_h) != k_ra8_ok) {
        ecPanicHalt(k_msg_derr);
    }
    return cover_len;
}

pub fn main() void {
    ecSetupOrHalt();
    ra8_isr_globals_enable();
    ecPrint(k_msg_boot);

    if (fw_gfx_init(&s_framebuffer, k_ec_fb_w, k_ec_fb_h, k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        ecPanicHalt(k_msg_fail);
    }
    _ = fw_gfx_clear(k_ec_col_bg);

    var out_w: i32 = 0;
    var out_h: i32 = 0;
    _ = ecRenderCoverOrHalt(&out_w, &out_h);

    ecPrint(k_msg_pre);
    ecPrintUint(@intCast(out_w));
    ecPrint(k_msg_x);
    ecPrintUint(@intCast(out_h));
    ecPrint(k_msg_crc);
    ecPrintHex(ecFramebufferHash());
    ecPrint(k_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
