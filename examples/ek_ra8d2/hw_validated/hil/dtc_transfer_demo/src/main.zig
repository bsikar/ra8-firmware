// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dtc_transfer_demo/src/main.c`.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

const k_dtc_demo_baud: u32 = 115200;
const k_dtc_demo_period_ms: u32 = 1000;
const k_dtc_demo_buf_bytes: u32 = 1024;
const k_dtc_demo_buf_words: usize = 256;
const k_dtc_demo_poll_limit: u32 = 200000;
const k_dtc_demo_byte_sh: u5 = 8;
const k_dtc_demo_isr_prio: u8 = 12;

const k_dtc_demo_event_swevt0: u16 = 0x0CC;
const k_dtc_demo_swevt_index: u8 = 0;
const k_dtc_vt_entries: usize = 96;
const k_dtc_vt_align: usize = 1024;

const k_ra8_dtc_addr_inc: u8 = 0x2;
const k_ra8_dtc_unit_word: u8 = 0x2;
const k_ra8_dtc_mode_block: u8 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const r_dtc_xfer_info_t = extern struct {
    MR: u32 = 0,
    SAR: u32 = 0,
    DAR: u32 = 0,
    CRB: u16 = 0,
    CRA: u16 = 0,
};

const ra8_dtc_ti_t = extern struct {
    ti: r_dtc_xfer_info_t align(16) = .{},
};

const ra8_dtc_xfer_cfg_t = extern struct {
    src: ?*const anyopaque = null,
    dst: ?*anyopaque = null,
    src_mode: u8 = 0,
    dst_mode: u8 = 0,
    unit: u8 = 0,
    mode: u8 = 0,
    unit_count: u16 = 0,
    block_count: u16 = 0,
};

const ra8_dtc_event_fn_t = *const fn (?*anyopaque, u16) callconv(.c) void;
const ra8_isr_fn_t = *const fn (?*anyopaque) callconv(.c) void;

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_init(baud: u32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_init() callconv(.c) ra8_err_t;
extern fn ra8_elc_init() callconv(.c) ra8_err_t;
extern fn ra8_elc_software_trigger(index: u8) callconv(.c) ra8_err_t;
extern fn ra8_isr_register(event: u16, handler: ra8_isr_fn_t, ctx: ?*anyopaque, prio: u8, out_slot: *u16) callconv(.c) ra8_err_t;
extern fn ra8_dtc_init(vector_base: *anyopaque) callconv(.c) ra8_err_t;
extern fn ra8_dtc_enable() callconv(.c) ra8_err_t;
extern fn ra8_dtc_attach_handler(fn_ptr: ra8_dtc_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
extern fn ra8_dtc_dispatch() callconv(.c) void;
extern fn ra8_dtc_bind_activation(icu_slot: u16, cfg: *const ra8_dtc_xfer_cfg_t, ti: *ra8_dtc_ti_t) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_dtc_demo_ok_msg = "dtc: copied 1024B match=Y\r\n";
const k_dtc_demo_bad_msg = "dtc: copied 1024B match=N\r\n";

var s_src: [k_dtc_demo_buf_words]u32 = @splat(0);
var s_dst: [k_dtc_demo_buf_words]u32 = @splat(0);
var s_dtc_vt: [k_dtc_vt_entries]u32 align(k_dtc_vt_align) = @splat(0);
var s_dtc_ti: ra8_dtc_ti_t = .{};
var s_dtc_slot: u16 = 0;

export var g_dtc_match: u32 = 0;
export var g_dtc_bytes: u32 = 0;
export var g_dtc_activations: u32 = 0;
export var g_dtc_isr_count: u32 = 0;
export var g_dtc_heartbeat: u32 = 0;

fn dtc_demo_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn dtc_demo_complete_cb(ctx: ?*anyopaque, status: u16) callconv(.c) void {
    _ = ctx;
    _ = status;
    @as(*volatile u32, &g_dtc_isr_count).* +%= 1;
}

fn dtc_demo_swevt_isr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    ra8_dtc_dispatch();
}

fn dtc_demo_setup_or_halt() void {
    const cfg = ra8_board_bringup_cfg_t{};
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_isr_init() != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_elc_init() != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_board_uart_console_init(k_dtc_demo_baud) != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) dtc_demo_panic_halt();
}

fn dtc_demo_fill_buffers() void {
    for (0..k_dtc_demo_buf_words) |i| {
        const idx: u32 = @intCast(i);
        s_src[i] = idx ^ (idx >> k_dtc_demo_byte_sh);
        s_dst[i] = 0;
    }
}

fn dtc_demo_bind_transfer() ra8_err_t {
    const xfer = ra8_dtc_xfer_cfg_t{
        .src = &s_src,
        .dst = &s_dst,
        .src_mode = k_ra8_dtc_addr_inc,
        .dst_mode = k_ra8_dtc_addr_inc,
        .unit = k_ra8_dtc_unit_word,
        .mode = k_ra8_dtc_mode_block,
        .unit_count = @intCast(k_dtc_demo_buf_words),
        .block_count = 1,
    };
    return ra8_dtc_bind_activation(s_dtc_slot, &xfer, &s_dtc_ti);
}

fn dtc_demo_bringup_or_halt() void {
    if (ra8_dtc_init(&s_dtc_vt) != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_dtc_attach_handler(&dtc_demo_complete_cb, null) != k_ra8_ok) dtc_demo_panic_halt();
    if (ra8_isr_register(k_dtc_demo_event_swevt0, &dtc_demo_swevt_isr, null, k_dtc_demo_isr_prio, &s_dtc_slot) != k_ra8_ok) {
        dtc_demo_panic_halt();
    }
    if (s_dtc_slot >= k_dtc_vt_entries) dtc_demo_panic_halt();
    s_dtc_vt[s_dtc_slot] = @intCast(@intFromPtr(&s_dtc_ti.ti));
    if (ra8_dtc_enable() != k_ra8_ok) dtc_demo_panic_halt();
}

fn dtc_demo_verify() u8 {
    for (0..k_dtc_demo_buf_words) |i| {
        if (s_dst[i] != s_src[i]) return 0;
    }
    return 1;
}

fn dtc_demo_run_once(out_ok: *u8) ra8_err_t {
    const arm = dtc_demo_bind_transfer();
    if (arm != k_ra8_ok) return arm;
    const trig = ra8_elc_software_trigger(k_dtc_demo_swevt_index);
    if (trig != k_ra8_ok) return trig;
    @as(*volatile u32, &g_dtc_activations).* +%= 1;

    const dst_last: *const volatile u32 = &s_dst[k_dtc_demo_buf_words - 1];
    const src_last: *const volatile u32 = &s_src[k_dtc_demo_buf_words - 1];
    var i: u32 = 0;
    while (i < k_dtc_demo_poll_limit) : (i += 1) {
        if (dst_last.* == src_last.*) break;
    }
    out_ok.* = dtc_demo_verify();
    return k_ra8_ok;
}

pub fn main() noreturn {
    dtc_demo_setup_or_halt();
    dtc_demo_bringup_or_halt();

    while (true) {
        dtc_demo_fill_buffers();
        var ok: u8 = 0;
        const err = dtc_demo_run_once(&ok);
        const good: u8 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        @as(*volatile u32, &g_dtc_match).* = good;
        @as(*volatile u32, &g_dtc_bytes).* = if (good != 0) k_dtc_demo_buf_bytes else 0;
        if (good != 0) {
            _ = ra8_board_uart_console_write(k_dtc_demo_ok_msg.ptr, k_dtc_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(k_dtc_demo_bad_msg.ptr, k_dtc_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        @as(*volatile u32, &g_dtc_heartbeat).* +%= 1;
        ra8_delay_ms(k_dtc_demo_period_ms);
    }
}
