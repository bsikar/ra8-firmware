// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dtc_transfer_demo/src/main.c`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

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

const k_dtc_demo_ok_msg = "dtc: copied 1024B match=Y\r\n";
const k_dtc_demo_bad_msg = "dtc: copied 1024B match=N\r\n";

var s_src: [k_dtc_demo_buf_words]u32 = @splat(0);
var s_dst: [k_dtc_demo_buf_words]u32 = @splat(0);
var s_dtc_vt: [k_dtc_vt_entries]u32 align(k_dtc_vt_align) = @splat(0);
var s_dtc_ti: hal.dtc.TiSlot = .{ .ti = .{} };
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
    hal.dtc.ra8_dtc_dispatch();
}

fn dtc_demo_setup_or_halt() void {
    const cfg = board.bringup.Cfg{};
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) dtc_demo_panic_halt();
    if (hal.isr.init() != k_ra8_ok) dtc_demo_panic_halt();
    if (hal.sys.elc.ra8_elc_init() != k_ra8_ok) dtc_demo_panic_halt();
    if (board.console.init(k_dtc_demo_baud) != k_ra8_ok) dtc_demo_panic_halt();
    if (board.leds.init(board.leds.led1) != k_ra8_ok) dtc_demo_panic_halt();
    if (board.leds.init(board.leds.led2) != k_ra8_ok) dtc_demo_panic_halt();
}

fn dtc_demo_fill_buffers() void {
    for (0..k_dtc_demo_buf_words) |i| {
        const idx: u32 = @intCast(i);
        s_src[i] = idx ^ (idx >> k_dtc_demo_byte_sh);
        s_dst[i] = 0;
    }
}

fn dtc_demo_bind_transfer() ra8_err_t {
    const xfer = hal.dtc.Cfg{
        .src = &s_src,
        .dst = &s_dst,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_block,
        .unit_count = @intCast(k_dtc_demo_buf_words),
        .block_count = 1,
    };
    return hal.dtc.ra8_dtc_bind_activation(s_dtc_slot, &xfer, &s_dtc_ti);
}

fn dtc_demo_bringup_or_halt() void {
    if (hal.dtc.ra8_dtc_init(&s_dtc_vt) != k_ra8_ok) dtc_demo_panic_halt();
    if (hal.dtc.ra8_dtc_attach_handler(&dtc_demo_complete_cb, null) != k_ra8_ok) dtc_demo_panic_halt();
    if (hal.isr.register(k_dtc_demo_event_swevt0, @ptrCast(&dtc_demo_swevt_isr), null, k_dtc_demo_isr_prio, &s_dtc_slot) != k_ra8_ok) {
        dtc_demo_panic_halt();
    }
    if (s_dtc_slot >= k_dtc_vt_entries) dtc_demo_panic_halt();
    s_dtc_vt[s_dtc_slot] = @intCast(@intFromPtr(&s_dtc_ti.ti));
    if (hal.dtc.ra8_dtc_enable() != k_ra8_ok) dtc_demo_panic_halt();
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
    const trig = hal.sys.elc.ra8_elc_software_trigger(k_dtc_demo_swevt_index);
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
            _ = board.console.write(k_dtc_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(k_dtc_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        @as(*volatile u32, &g_dtc_heartbeat).* +%= 1;
        core.time.delayMs(k_dtc_demo_period_ms);
    }
}
