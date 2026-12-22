//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: large-structure EPUB opens on the static arena.

const std = @import("std");
const part_a = @import("epub_stress_fixture_a.zig");
const part_b = @import("epub_stress_fixture_b.zig");

pub const panic = std.debug.no_panic;

const k_epub_stress_fixture = part_a.bytes ++ part_b.bytes;

const k_est_uart_baud: u32 = 115_200;
const k_est_expect_chap: u16 = 60;
const k_est_expect_toc: u16 = 60;
const k_est_dec_ten: usize = 10;

const k_ra8_ok: c_int = 0;

// Verified cortex-m85 ABI: sizeof(epub_book_t) == 233424, align == 8, offsetof(cover_path) == 181562.
const EpubBook = extern struct {
    raw: [233_424]u8 align(8),
};
const k_epub_off_cover_path: usize = 181_562;

const EpubMemMedia = extern struct {
    data: [*]const u8,
    size: usize,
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
inline fn epub_open(media: *const anyopaque, path: [*:0]const u8, out_book: *EpubBook) c_int {
    const Abi = struct {
        extern fn epub_open(media: *const anyopaque, path: [*:0]const u8, out_book: *EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_open(media, path, out_book));
}
inline fn epub_get_chapter_count(book: *const EpubBook, out_count: *u16) c_int {
    const Abi = struct {
        extern fn epub_get_chapter_count(book: *const EpubBook, out_count: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_chapter_count(book, out_count));
}
inline fn epub_get_toc_count(book: *const EpubBook, out_count: *u16) c_int {
    const Abi = struct {
        extern fn epub_get_toc_count(book: *const EpubBook, out_count: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_toc_count(book, out_count));
}

var s_book: EpubBook = undefined;

const k_msg_boot = "epub-stress-hil: boot\r\n";
const k_msg_fail = "epub-stress-hil: FAIL init\r\n";
const k_msg_open = "epub-stress-hil: FAIL open (arena no_mem?)\r\n";
const k_msg_chap = "epub-stress-hil: FAIL chapters\r\n";
const k_msg_toc = "epub-stress-hil: FAIL toc\r\n";
const k_msg_cov = "epub-stress-hil: FAIL cover\r\n";
const k_msg_pre = "epub-stress-hil: files=125 chapters=";
const k_msg_tocp = " toc=";
const k_msg_covp = " cover=ok";
const k_msg_ok = " PASS\r\n";

fn estPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn estPanicHalt(msg: []const u8) noreturn {
    estPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn estPrintUint(value_in: u32) void {
    var buf: [k_est_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_est_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        estPrint(buf[n - 1 - i .. n - i]);
    }
}

fn estSetupOrHalt() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_est_uart_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        estPanicHalt(k_msg_fail);
    }
}

fn estOpenOrHalt(out_chap: *u16, out_toc: *u16) void {
    @memset(&s_book.raw, 0);
    const media = EpubMemMedia{
        .data = &k_epub_stress_fixture,
        .size = k_epub_stress_fixture.len,
    };
    if (epub_open(&media, "stress.epub", &s_book) != k_ra8_ok) {
        estPanicHalt(k_msg_open);
    }
    var chapters: u16 = 0;
    if (epub_get_chapter_count(&s_book, &chapters) != k_ra8_ok or chapters != k_est_expect_chap) {
        estPanicHalt(k_msg_chap);
    }
    var toc: u16 = 0;
    if (epub_get_toc_count(&s_book, &toc) != k_ra8_ok or toc != k_est_expect_toc) {
        estPanicHalt(k_msg_toc);
    }
    if (s_book.raw[k_epub_off_cover_path] == 0) {
        estPanicHalt(k_msg_cov);
    }
    out_chap.* = chapters;
    out_toc.* = toc;
}

pub fn main() void {
    estSetupOrHalt();
    ra8_isr_globals_enable();
    estPrint(k_msg_boot);

    var chapters: u16 = 0;
    var toc: u16 = 0;
    estOpenOrHalt(&chapters, &toc);

    estPrint(k_msg_pre);
    estPrintUint(chapters);
    estPrint(k_msg_tocp);
    estPrintUint(toc);
    estPrint(k_msg_covp);
    estPrint(k_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
