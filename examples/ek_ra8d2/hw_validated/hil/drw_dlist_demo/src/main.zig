// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/drw_dlist_demo/src/main.c`.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

const k_demo_baud: u32 = 115200;
const k_demo_period_ms: u32 = 1000;
const k_demo_fill_argb: u32 = 0xFF00FF00;
const k_demo_poison: u32 = 0xDEADBEEF;
const k_demo_idle_budget: u32 = 500000;
const k_demo_golden_crc: u32 = 0xE6B215C5;
const k_demo_fnv_offset: u32 = 2166136261;
const k_demo_fnv_prime: u32 = 16777619;

const k_demo_fb_dim: u16 = 32;
const k_demo_box_xy: i16 = 8;
const k_demo_box_wh: u16 = 16;

const k_demo_hex_digits: usize = 8;
const k_demo_nibble_bits: u5 = 4;
const k_demo_nibble_mask: u32 = 0x0F;
const k_demo_dlist_words: usize = 32;

const k_ra8_drw_writefmt_argb8888: u8 = 2;
const k_ra8_drw_status_buserr_mask: u32 = (1 << 8) | (1 << 9) | (1 << 10);

const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: u8 = k_ra8_drw_writefmt_argb8888,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

const ra8_drw_rect_t = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

extern fn ra8_drw_get_hwrevision(out_rev: *u32) callconv(.c) ra8_err_t;
extern fn ra8_drw_get_status(out_status: *u32) callconv(.c) ra8_err_t;

const k_demo_prefix = "drw: dlist crc=";
const k_demo_ok_msg = " PASS\r\n";
const k_demo_bad_msg = " FAIL\r\n";
const k_demo_hex_lut = "0123456789ABCDEF";

var g_dlist_fb: [@as(usize, k_demo_fb_dim) * @as(usize, k_demo_fb_dim)]u32 align(4) = @splat(0);
var g_dlist_buf: [k_demo_dlist_words]u32 align(4) = @splat(0);

export var g_dlist_crc: u32 = 0;
export var g_dlist_match: u32 = 0;
export var g_dlist_rev: u32 = 0;
export var g_dlist_buserr: u32 = 0;
export var g_dlist_heartbeat: u32 = 0;

fn demo_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demo_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = k_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        demo_panic_halt();
    }
}

fn demo_configure() ra8_err_t {
    const cfg = ra8_drw_config_t{
        .framebuffer_addr = @intFromPtr(&g_dlist_fb[0]),
        .pitch_px = k_demo_fb_dim,
        .format = k_ra8_drw_writefmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    const err = hal.abi.ra8_drw_init(&cfg);
    if (err != k_ra8_ok) return err;
    var rev: u32 = 0;
    if (ra8_drw_get_hwrevision(&rev) == k_ra8_ok) {
        @as(*volatile u32, &g_dlist_rev).* = rev;
    }
    return k_ra8_ok;
}

fn demo_build_dlist(out_dl: *hal.drw.Dlist) ra8_err_t {
    var err = hal.drw.ra8_drw_dlist_begin(out_dl, &g_dlist_buf, @intCast(k_demo_dlist_words));
    if (err != k_ra8_ok) return err;
    const clear = ra8_drw_rect_t{
        .x = 0,
        .y = 0,
        .width_px = k_demo_fb_dim,
        .height_px = k_demo_fb_dim,
        .color_argb8888 = 0x00000000,
    };
    const box = ra8_drw_rect_t{
        .x = k_demo_box_xy,
        .y = k_demo_box_xy,
        .width_px = k_demo_box_wh,
        .height_px = k_demo_box_wh,
        .color_argb8888 = k_demo_fill_argb,
    };
    err = hal.drw.ra8_drw_dlist_add_fill(out_dl, &clear);
    if (err != k_ra8_ok) return err;
    err = hal.drw.ra8_drw_dlist_add_fill(out_dl, &box);
    if (err != k_ra8_ok) return err;
    return hal.drw.ra8_drw_dlist_end(out_dl);
}

fn demo_fb_hash() u32 {
    const bytes: [*]const u8 = @ptrCast(&g_dlist_fb[0]);
    const total = @sizeOf(@TypeOf(g_dlist_fb));
    var hash: u32 = k_demo_fnv_offset;
    for (0..total) |i| {
        hash ^= bytes[i];
        hash *%= k_demo_fnv_prime;
    }
    return hash;
}

fn demo_fmt_hex(crc: u32, out: *[k_demo_hex_digits]u8) void {
    for (0..k_demo_hex_digits) |i| {
        const shift: u5 = @intCast((k_demo_hex_digits - 1 - i) * k_demo_nibble_bits);
        out[i] = k_demo_hex_lut[@intCast((crc >> shift) & k_demo_nibble_mask)];
    }
}

fn demo_report(crc: u32, match: bool) void {
    var hex: [k_demo_hex_digits]u8 = undefined;
    demo_fmt_hex(crc, &hex);
    _ = board.console.write(k_demo_prefix);
    _ = board.console.write(&hex);
    if (match) {
        _ = board.console.write(k_demo_ok_msg);
        _ = board.leds.toggle(board.leds.led1);
    } else {
        _ = board.console.write(k_demo_bad_msg);
        _ = board.leds.toggle(board.leds.led2);
    }
}

pub fn main() noreturn {
    demo_setup_or_halt();
    hal.isr.enableGlobals();

    if (demo_configure() != k_ra8_ok) demo_panic_halt();

    var dl: hal.drw.Dlist = std.mem.zeroes(hal.drw.Dlist);
    if (demo_build_dlist(&dl) != k_ra8_ok) demo_panic_halt();

    for (&g_dlist_fb) |*px| {
        px.* = k_demo_poison;
    }

    while (true) {
        if (hal.drw.ra8_drw_dlist_run(&dl) == k_ra8_ok) {
            _ = hal.abi.ra8_drw_wait_idle(k_demo_idle_budget);
        }
        var status: u32 = 0;
        if (ra8_drw_get_status(&status) == k_ra8_ok) {
            @as(*volatile u32, &g_dlist_buserr).* |= (status & k_ra8_drw_status_buserr_mask);
        }
        const crc = demo_fb_hash();
        const match = (crc == k_demo_golden_crc);
        @as(*volatile u32, &g_dlist_crc).* = crc;
        @as(*volatile u32, &g_dlist_match).* = if (match) 1 else 0;
        demo_report(crc, match);
        @as(*volatile u32, &g_dlist_heartbeat).* +%= 1;
        core.time.delayMs(k_demo_period_ms);
    }
}
