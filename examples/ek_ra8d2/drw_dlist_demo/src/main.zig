// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Dave2D (DRW) display-list render demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;

const demo_baud: u32 = 115200;
const demo_period_ms: u32 = 1000;
const demo_fill_argb: u32 = 0xFF00FF00;
const demo_poison: u32 = 0xDEADBEEF;
const demo_idle_budget: u32 = 500000;
const demo_golden_crc: u32 = 0xE6B215C5;
const demo_fnv_offset: u32 = 2166136261;
const demo_fnv_prime: u32 = 16777619;

const demo_fb_dim: u16 = 32;
const demo_box_xy: i16 = 8;
const demo_box_wh: u16 = 16;

const demo_hex_digits: usize = 8;
const demo_nibble_bits: u5 = 4;
const demo_nibble_mask: u32 = 0x0F;
const demo_dlist_words: usize = 32;

const ra8_drw_writefmt_argb8888: u8 = 2;
const ra8_drw_status_buserr_mask: u32 = (1 << 8) | (1 << 9) | (1 << 10);

const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: u8 = ra8_drw_writefmt_argb8888,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

const Ra8DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

fn ra8_drw_get_hwrevision(out_rev: *u32) Ra8Err {
    return hal.abi.ra8_drw_get_hwrevision(out_rev);
}
fn ra8_drw_get_status(out_status: *u32) Ra8Err {
    return hal.abi.ra8_drw_get_status(out_status);
}

const demo_prefix = "drw: dlist crc=";
const demo_ok_msg = " PASS\r\n";
const demo_bad_msg = " FAIL\r\n";
const demo_hex_lut = "0123456789ABCDEF";

var dlist_fb: [@as(usize, demo_fb_dim) * @as(usize, demo_fb_dim)]u32 align(4) = @splat(0);
var dlist_buf: [demo_dlist_words]u32 align(4) = @splat(0);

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
        .console_baud = demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        demo_panic_halt();
    }
}

fn demo_configure() Ra8Err {
    const cfg = Ra8DrwConfig{
        .framebuffer_addr = @intFromPtr(&dlist_fb[0]),
        .pitch_px = demo_fb_dim,
        .format = ra8_drw_writefmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    const err = hal.abi.ra8_drw_init(&cfg);
    if (err != core.err.ok) return err;
    var rev: u32 = 0;
    if (ra8_drw_get_hwrevision(&rev) == core.err.ok) {
        @as(*volatile u32, &g_dlist_rev).* = rev;
    }
    return core.err.ok;
}

fn demo_build_dlist(out_dl: *hal.drw.Dlist) Ra8Err {
    var err = hal.drw.ra8_drw_dlist_begin(out_dl, &dlist_buf, @intCast(demo_dlist_words));
    if (err != core.err.ok) return err;
    const clear = Ra8DrwRect{
        .x = 0,
        .y = 0,
        .width_px = demo_fb_dim,
        .height_px = demo_fb_dim,
        .color_argb8888 = 0x00000000,
    };
    const box = Ra8DrwRect{
        .x = demo_box_xy,
        .y = demo_box_xy,
        .width_px = demo_box_wh,
        .height_px = demo_box_wh,
        .color_argb8888 = demo_fill_argb,
    };
    err = hal.drw.ra8_drw_dlist_add_fill(out_dl, &clear);
    if (err != core.err.ok) return err;
    err = hal.drw.ra8_drw_dlist_add_fill(out_dl, &box);
    if (err != core.err.ok) return err;
    return hal.drw.ra8_drw_dlist_end(out_dl);
}

fn demo_fb_hash() u32 {
    const bytes: [*]const u8 = @ptrCast(&dlist_fb[0]);
    const total = @sizeOf(@TypeOf(dlist_fb));
    var hash: u32 = demo_fnv_offset;
    for (0..total) |i| {
        hash ^= bytes[i];
        hash *%= demo_fnv_prime;
    }
    return hash;
}

fn demo_fmt_hex(crc: u32, out: *[demo_hex_digits]u8) void {
    for (0..demo_hex_digits) |i| {
        const shift: u5 = @intCast((demo_hex_digits - 1 - i) * demo_nibble_bits);
        out[i] = demo_hex_lut[@intCast((crc >> shift) & demo_nibble_mask)];
    }
}

fn demo_report(crc: u32, match: bool) void {
    var hex: [demo_hex_digits]u8 = undefined;
    demo_fmt_hex(crc, &hex);
    _ = board.console.write(demo_prefix);
    _ = board.console.write(&hex);
    if (match) {
        _ = board.console.write(demo_ok_msg);
        _ = board.leds.toggle(board.leds.led1);
    } else {
        _ = board.console.write(demo_bad_msg);
        _ = board.leds.toggle(board.leds.led2);
    }
}

pub fn main() noreturn {
    demo_setup_or_halt();
    hal.isr.enableGlobals();

    if (demo_configure() != core.err.ok) demo_panic_halt();

    var dl: hal.drw.Dlist = .{ .buf = null, .cap_words = 0, .count = 0, .overflow = false, .terminated = false };
    if (demo_build_dlist(&dl) != core.err.ok) demo_panic_halt();

    for (&dlist_fb) |*px| {
        px.* = demo_poison;
    }

    while (true) {
        if (hal.drw.ra8_drw_dlist_run(&dl) == core.err.ok) {
            _ = hal.abi.ra8_drw_wait_idle(demo_idle_budget);
        }
        var status: u32 = 0;
        if (ra8_drw_get_status(&status) == core.err.ok) {
            @as(*volatile u32, &g_dlist_buserr).* |= (status & ra8_drw_status_buserr_mask);
        }
        const crc = demo_fb_hash();
        const match = (crc == demo_golden_crc);
        @as(*volatile u32, &g_dlist_crc).* = crc;
        @as(*volatile u32, &g_dlist_match).* = if (match) 1 else 0;
        demo_report(crc, match);
        @as(*volatile u32, &g_dlist_heartbeat).* +%= 1;
        core.time.delayMs(demo_period_ms);
    }
}
