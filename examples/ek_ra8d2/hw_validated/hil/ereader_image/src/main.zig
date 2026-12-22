//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for the raster image decode pipeline.
//! [Ring 7 / App] {World: NS}

const cover_fixture = @import("cover_fixture.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_iv_fb_w: u32 = 160;
const k_iv_fb_h: u32 = 120;
const k_iv_uart_baud: u32 = 115200;
const k_iv_arena_bytes: usize = 128 * 1024;
const k_iv_fnv_offset: u32 = 2166136261;
const k_iv_fnv_prime: u32 = 16777619;
const k_iv_hex_nibbles: usize = 8;
const k_iv_dec_ten: usize = 10;
const k_iv_col_bg: u32 = 0x202028;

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

comptime {
    if (@sizeOf(Ra8ImgArena) != 20) @compileError("Ra8ImgArena");
}

var s_framebuffer: [k_iv_fb_h * k_iv_fb_w]u16 = @splat(0);
var s_img_arena: [k_iv_arena_bytes]u8 = @splat(0);

const k_msg_boot = "ereader-img-hil: boot\r\n";
const k_msg_fail = "ereader-img-hil: FAIL init\r\n";
const k_msg_derr = "ereader-img-hil: FAIL decode\r\n";
const k_msg_pre = "ereader-img-hil: img ";
const k_msg_x = "x";
const k_msg_crc = " crc=";
const k_msg_eol = "\r\n";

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

fn ivPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn ivPanicHalt() noreturn {
    ivPrint(k_msg_fail);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn ivPrintHex(value: u32) void {
    var buf: [k_iv_hex_nibbles]u8 = undefined;
    for (0..k_iv_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_iv_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @truncate((value >> shift) & 0xF);
        buf[i] = if (nib < 10) '0' + nib else 'A' + (nib - 10);
    }
    ivPrint(&buf);
}

fn ivPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_iv_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_iv_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ivPrint(buf[n - 1 - i .. n - i]);
    }
}

fn framebufferHash() u32 {
    const p: [*]const u8 = @ptrCast(&s_framebuffer);
    const n: usize = @sizeOf(@TypeOf(s_framebuffer));
    var hsh: u32 = k_iv_fnv_offset;
    for (0..n) |i| {
        hsh = (hsh ^ p[i]) *% k_iv_fnv_prime;
    }
    return hsh;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_iv_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) ivPanicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    ivPrint(k_msg_boot);

    if (fw_gfx_init(&s_framebuffer, @intCast(k_iv_fb_w), @intCast(k_iv_fb_h), k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        ivPanicHalt();
    }
    _ = fw_gfx_clear(k_iv_col_bg);

    var arena = Ra8ImgArena{
        .base = &s_img_arena,
        .cap = k_iv_arena_bytes,
    };
    var out_w: i32 = 0;
    var out_h: i32 = 0;
    const err = ra8_img_decode_blit(&arena, &cover_fixture.k_cover_png, cover_fixture.k_cover_png.len, 0, 0, @intCast(k_iv_fb_w), @intCast(k_iv_fb_h), &out_w, &out_h);
    if (err != k_ra8_ok) {
        ivPrint(k_msg_derr);
        ivPanicHalt();
    }

    ivPrint(k_msg_pre);
    ivPrintUint(@intCast(out_w));
    ivPrint(k_msg_x);
    ivPrintUint(@intCast(out_h));
    ivPrint(k_msg_crc);
    ivPrintHex(framebufferHash());
    ivPrint(k_msg_eol);

    while (true) {
        asm volatile ("wfi");
    }
}
