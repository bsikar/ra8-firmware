// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! DTC memory transfer demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;

const dtc_demo_baud: u32 = 115200;
const dtc_demo_period_ms: u32 = 1000;
const dtc_demo_buf_bytes: u32 = 1024;
const dtc_demo_buf_words: usize = 256;
const dtc_demo_poll_limit: u32 = 200000;
const dtc_demo_byte_sh: u5 = 8;
const dtc_demo_isr_prio: u8 = 12;

const dtc_demo_event_swevt0: u16 = 0x0CC;
const dtc_demo_swevt_index: u8 = 0;
const dtc_vt_entries: usize = 96;
const dtc_vt_align: usize = 1024;

const dtc_demo_ok_msg = "dtc: copied 1024B match=Y\r\n";
const dtc_demo_bad_msg = "dtc: copied 1024B match=N\r\n";

var src_state: [dtc_demo_buf_words]u32 = @splat(0);
var dst_state: [dtc_demo_buf_words]u32 = @splat(0);
var dtc_vt: [dtc_vt_entries]u32 align(dtc_vt_align) = @splat(0);
var dtc_ti: hal.dtc.TiSlot = .{ .ti = .{} };
var dtc_slot: u16 = 0;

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
    if (board.bringup.run(&cfg, &out) != core.err.ok) dtc_demo_panic_halt();
    if (hal.isr.init() != core.err.ok) dtc_demo_panic_halt();
    if (hal.sys.elc.ra8_elc_init() != core.err.ok) dtc_demo_panic_halt();
    if (board.console.init(dtc_demo_baud) != core.err.ok) dtc_demo_panic_halt();
    if (board.leds.init(board.leds.led1) != core.err.ok) dtc_demo_panic_halt();
    if (board.leds.init(board.leds.led2) != core.err.ok) dtc_demo_panic_halt();
}

fn dtc_demo_fill_buffers() void {
    for (0..dtc_demo_buf_words) |i| {
        const idx: u32 = @intCast(i);
        src_state[i] = idx ^ (idx >> dtc_demo_byte_sh);
        dst_state[i] = 0;
    }
}

fn dtc_demo_bind_transfer() Ra8Err {
    const xfer = hal.dtc.Cfg{
        .src = &src_state,
        .dst = &dst_state,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_block,
        .unit_count = @intCast(dtc_demo_buf_words),
        .block_count = 1,
    };
    return hal.dtc.ra8_dtc_bind_activation(dtc_slot, &xfer, &dtc_ti);
}

fn dtc_demo_bringup_or_halt() void {
    if (hal.dtc.ra8_dtc_init(&dtc_vt) != core.err.ok) dtc_demo_panic_halt();
    if (hal.dtc.ra8_dtc_attach_handler(&dtc_demo_complete_cb, null) != core.err.ok) dtc_demo_panic_halt();
    if (hal.isr.register(dtc_demo_event_swevt0, @ptrCast(&dtc_demo_swevt_isr), null, dtc_demo_isr_prio, &dtc_slot) != core.err.ok) {
        dtc_demo_panic_halt();
    }
    if (dtc_slot >= dtc_vt_entries) dtc_demo_panic_halt();
    dtc_vt[dtc_slot] = @intCast(@intFromPtr(&dtc_ti.ti));
    if (hal.dtc.ra8_dtc_enable() != core.err.ok) dtc_demo_panic_halt();
}

fn dtc_demo_verify() bool {
    for (0..dtc_demo_buf_words) |i| {
        if (dst_state[i] != src_state[i]) return false;
    }
    return true;
}

fn dtc_demo_run_once(out_ok: *bool) Ra8Err {
    const arm = dtc_demo_bind_transfer();
    if (arm != core.err.ok) return arm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(dtc_demo_swevt_index);
    if (trig != core.err.ok) return trig;
    @as(*volatile u32, &g_dtc_activations).* +%= 1;

    const dst_last: *const volatile u32 = &dst_state[dtc_demo_buf_words - 1];
    const src_last: *const volatile u32 = &src_state[dtc_demo_buf_words - 1];
    var i: u32 = 0;
    while (i < dtc_demo_poll_limit) : (i += 1) {
        if (dst_last.* == src_last.*) break;
    }
    out_ok.* = dtc_demo_verify();
    return core.err.ok;
}

pub fn main() noreturn {
    dtc_demo_setup_or_halt();
    dtc_demo_bringup_or_halt();

    while (true) {
        dtc_demo_fill_buffers();
        var ok = false;
        const err = dtc_demo_run_once(&ok);
        const good = err == core.err.ok and ok;
        @as(*volatile u32, &g_dtc_match).* = if (good) 1 else 0;
        @as(*volatile u32, &g_dtc_bytes).* = if (good) dtc_demo_buf_bytes else 0;
        if (good) {
            _ = board.console.write(dtc_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(dtc_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        @as(*volatile u32, &g_dtc_heartbeat).* +%= 1;
        core.time.delayMs(dtc_demo_period_ms);
    }
}
