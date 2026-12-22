// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/drw_dlist_demo/src/main.c`.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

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

const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_drw_writefmt_argb8888: u8 = 2;
const k_ra8_drw_status_buserr_mask: u32 = (1 << 8) | (1 << 9) | (1 << 10);

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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

const ra8_drw_dlist_t = extern struct {
    buf: ?[*]u32 = null,
    cap_words: u32 = 0,
    count: u32 = 0,
    overflow: bool = false,
    terminated: bool = false,
};

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_drw_init(cfg: *const ra8_drw_config_t) callconv(.c) ra8_err_t;
extern fn ra8_drw_get_hwrevision(out_rev: *u32) callconv(.c) ra8_err_t;
extern fn ra8_drw_wait_idle(budget: u32) callconv(.c) ra8_err_t;
extern fn ra8_drw_get_status(out_status: *u32) callconv(.c) ra8_err_t;
extern fn ra8_drw_dlist_begin(dl: *ra8_drw_dlist_t, buf: [*]u32, cap_words: u32) callconv(.c) ra8_err_t;
extern fn ra8_drw_dlist_add_fill(dl: *ra8_drw_dlist_t, rect: *const ra8_drw_rect_t) callconv(.c) ra8_err_t;
extern fn ra8_drw_dlist_end(dl: *ra8_drw_dlist_t) callconv(.c) ra8_err_t;
extern fn ra8_drw_dlist_run(dl: *const ra8_drw_dlist_t) callconv(.c) ra8_err_t;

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
    const cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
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
    const err = ra8_drw_init(&cfg);
    if (err != k_ra8_ok) return err;
    var rev: u32 = 0;
    if (ra8_drw_get_hwrevision(&rev) == k_ra8_ok) {
        @as(*volatile u32, &g_dlist_rev).* = rev;
    }
    return k_ra8_ok;
}

fn demo_build_dlist(out_dl: *ra8_drw_dlist_t) ra8_err_t {
    var err = ra8_drw_dlist_begin(out_dl, &g_dlist_buf, @intCast(k_demo_dlist_words));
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
    err = ra8_drw_dlist_add_fill(out_dl, &clear);
    if (err != k_ra8_ok) return err;
    err = ra8_drw_dlist_add_fill(out_dl, &box);
    if (err != k_ra8_ok) return err;
    return ra8_drw_dlist_end(out_dl);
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
    _ = ra8_board_uart_console_write(k_demo_prefix.ptr, k_demo_prefix.len);
    _ = ra8_board_uart_console_write(&hex, hex.len);
    if (match) {
        _ = ra8_board_uart_console_write(k_demo_ok_msg.ptr, k_demo_ok_msg.len);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    } else {
        _ = ra8_board_uart_console_write(k_demo_bad_msg.ptr, k_demo_bad_msg.len);
        _ = ra8_board_led_toggle(k_ra8_board_led2);
    }
}

pub fn main() noreturn {
    demo_setup_or_halt();
    ra8_isr_globals_enable();

    if (demo_configure() != k_ra8_ok) demo_panic_halt();

    var dl = ra8_drw_dlist_t{};
    if (demo_build_dlist(&dl) != k_ra8_ok) demo_panic_halt();

    for (&g_dlist_fb) |*px| {
        px.* = k_demo_poison;
    }

    while (true) {
        if (ra8_drw_dlist_run(&dl) == k_ra8_ok) {
            _ = ra8_drw_wait_idle(k_demo_idle_budget);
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
        ra8_delay_ms(k_demo_period_ms);
    }
}
