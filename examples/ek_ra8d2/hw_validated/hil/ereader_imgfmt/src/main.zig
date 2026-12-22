//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: BMP + GIF decode format-coverage gate.
//! [Ring 7 / App] {World: NS}

const imgfmt_fixtures = @import("imgfmt_fixtures.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_ef_uart_baud: u32 = 115200;
const k_ef_fb_w: u32 = 160;
const k_ef_fb_h: u32 = 120;
const k_ef_arena_bytes: usize = 128 * 1024;
const k_ef_col_bg: u32 = 0x202028;
const k_ef_fnv_offset: u32 = 0x811C9DC5;
const k_ef_fnv_prime: u32 = 0x01000193;
const k_ef_hex_nibbles: usize = 8;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8ImgArena = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

var s_framebuffer: [k_ef_fb_h * k_ef_fb_w]u16 = @splat(0);
var s_img_arena: [k_ef_arena_bytes]u8 = @splat(0);

const k_msg_boot = "ereader-imgfmt-hil: boot\r\n";
const k_msg_fail = "ereader-imgfmt-hil: FAIL init\r\n";
const k_msg_dbmp = "ereader-imgfmt-hil: FAIL bmp\r\n";
const k_msg_dgif = "ereader-imgfmt-hil: FAIL gif\r\n";
const k_msg_pre = "ereader-imgfmt-hil: bmp=";
const k_msg_gif = " gif=";
const k_msg_ok = " PASS\r\n";

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn fw_gfx_init(fb: ?*anyopaque, w: u16, h: u16, fmt: u8) callconv(.c) u16;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
extern fn ra8_img_decode_blit(arena: ?*Ra8ImgArena, bytes: ?[*]const u8, len: usize, dst_x: i32, dst_y: i32, box_w: i32, box_h: i32, out_w: ?*i32, out_h: ?*i32) callconv(.c) u16;

fn efPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn efPanicHalt(msg: []const u8) noreturn {
    efPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn framebufferHash() u32 {
    const p: [*]const u8 = @ptrCast(&s_framebuffer);
    const n: usize = @sizeOf(@TypeOf(s_framebuffer));
    var hsh: u32 = k_ef_fnv_offset;
    for (0..n) |i| {
        hsh = (hsh ^ p[i]) *% k_ef_fnv_prime;
    }
    return hsh;
}

fn efPrintHex(value: u32) void {
    var buf: [k_ef_hex_nibbles]u8 = undefined;
    for (0..k_ef_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_ef_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @truncate((value >> shift) & 0xF);
        buf[i] = if (nib < 10) '0' + nib else 'A' + (nib - 10);
    }
    efPrint(&buf);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_ef_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) efPanicHalt(k_msg_fail);
}

fn decodeAndHash(bytes: []const u8, fail_msg: []const u8) u32 {
    _ = fw_gfx_clear(k_ef_col_bg);
    var arena = Ra8ImgArena{
        .base = &s_img_arena,
        .cap = k_ef_arena_bytes,
    };
    var out_w: i32 = 0;
    var out_h: i32 = 0;
    if (ra8_img_decode_blit(&arena, bytes.ptr, bytes.len, 0, 0, @intCast(k_ef_fb_w), @intCast(k_ef_fb_h), &out_w, &out_h) != k_ra8_ok) {
        efPanicHalt(fail_msg);
    }
    return framebufferHash();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    efPrint(k_msg_boot);

    if (fw_gfx_init(&s_framebuffer, @intCast(k_ef_fb_w), @intCast(k_ef_fb_h), k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        efPanicHalt(k_msg_fail);
    }

    const bmp_crc = decodeAndHash(&imgfmt_fixtures.k_bmp, k_msg_dbmp);
    const gif_crc = decodeAndHash(&imgfmt_fixtures.k_gif, k_msg_dgif);

    efPrint(k_msg_pre);
    efPrintHex(bmp_crc);
    efPrint(k_msg_gif);
    efPrintHex(gif_crc);
    efPrint(k_msg_ok);

    while (true) {
        asm volatile ("wfi");
    }
}
