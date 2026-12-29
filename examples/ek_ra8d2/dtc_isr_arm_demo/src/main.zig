//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DTC block-transfer demo driven through ra8_isr_set_dtc() (IELSRn.DTCE).

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const baud: u32 = 115_200;
const period_ms: u32 = 1000;
const buf_words: usize = 256;
const poll_limit: u32 = 200_000;
const settle: u32 = 20_000;
const dst_sentinel: u32 = 0xA5A5_A5A5;
const byte_sh: u5 = 8;
const isr_prio: u8 = 12;
const event_swevt0: u16 = 0x0CC;
const swevt_index: u8 = 0;
const block_units: u16 = 256;
const block_count_val: u16 = 1;
const vector_entries: usize = 96;

comptime {
    if (@sizeOf(hal.dtc.TiSlot) != 16 or @alignOf(hal.dtc.TiSlot) != 16) {
        @compileError("DtcTi must match 16-byte / 16-aligned r_dtc_xfer_info_t");
    }
}

fn ra8_isr_set_dtc(slot: u16, enable: bool) u16 {
    return hal.abi.ra8_isr_set_dtc(slot, enable);
}

var src_state: [buf_words]u32 = @splat(0);
var dst_state: [buf_words]u32 = @splat(0);
var dtc_vt: [vector_entries]u32 align(1024) = @splat(0);
var dtc_ti: hal.dtc.TiSlot = .{ .ti = .{} };
var dtc_slot: u16 = 0;

pub export var g_dtc_armed_ok: u32 = 0;
pub export var g_dtc_disarmed_ok: u32 = 0;
pub export var g_dtc_activations: u32 = 0;
pub export var g_dtc_isr_count: u32 = 0;
pub export var g_dtc_heartbeat: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn completeCb(ctx: ?*anyopaque, status: u16) callconv(.c) void {
    _ = ctx;
    _ = status;
    const ptr = @as(*volatile u32, &g_dtc_isr_count);
    ptr.* = ptr.* + 1;
}

fn swevtIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    hal.dtc.ra8_dtc_dispatch();
}

fn setupOrHalt() void {
    const cfg = board.bringup.Cfg{};
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) panicHalt();
    if (hal.isr.init() != core.err.ok) panicHalt();
    if (hal.sys.elc.ra8_elc_init() != core.err.ok) panicHalt();
    if (board.console.init(baud) != core.err.ok) panicHalt();
    if (board.leds.init(board.leds.led1) != core.err.ok) panicHalt();
    if (board.leds.init(board.leds.led2) != core.err.ok) panicHalt();
}

fn fillBuffers(dst_init: u32) void {
    for (0..buf_words) |i| {
        const w: u32 = @intCast(i);
        src_state[i] = w ^ (w >> byte_sh);
        dst_state[i] = dst_init;
    }
}

fn bindTransfer() u16 {
    const cfg = hal.dtc.Cfg{
        .src = &src_state,
        .dst = &dst_state,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_block,
        .unit_count = block_units,
        .block_count = block_count_val,
    };
    return hal.dtc.ra8_dtc_bind_activation(dtc_slot, &cfg, &dtc_ti);
}

fn bringupOrHalt() void {
    if (hal.dtc.ra8_dtc_init(&dtc_vt) != core.err.ok) panicHalt();
    if (hal.dtc.ra8_dtc_attach_handler(completeCb, null) != core.err.ok) panicHalt();
    if (hal.isr.register(event_swevt0, @ptrCast(&swevtIsr), null, isr_prio, &dtc_slot) != core.err.ok) {
        panicHalt();
    }
    if (bindTransfer() != core.err.ok) panicHalt();
    if (hal.dtc.ra8_dtc_enable() != core.err.ok) panicHalt();
}

fn allMatchSrc() bool {
    for (0..buf_words) |i| {
        if (dst_state[i] != src_state[i]) return false;
    }
    return true;
}

fn allEqual(expect: u32) bool {
    for (0..buf_words) |i| {
        if (dst_state[i] != expect) return false;
    }
    return true;
}

fn runArmed(out_ok: *bool) u16 {
    fillBuffers(0);
    const arm = bindTransfer();
    if (arm != core.err.ok) return arm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(swevt_index);
    if (trig != core.err.ok) return trig;

    const act = @as(*volatile u32, &g_dtc_activations);
    act.* = act.* + 1;

    const dst_tail = @as(*const volatile u32, &dst_state[buf_words - 1]);
    for (0..poll_limit) |_| {
        if (dst_tail.* == src_state[buf_words - 1]) break;
    }

    out_ok.* = allMatchSrc();
    return core.err.ok;
}

fn runDisarmed(out_ok: *bool) u16 {
    fillBuffers(dst_sentinel);
    const bind = bindTransfer();
    if (bind != core.err.ok) return bind;
    const disarm = ra8_isr_set_dtc(dtc_slot, false);
    if (disarm != core.err.ok) return disarm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(swevt_index);
    if (trig != core.err.ok) return trig;

    const act = @as(*volatile u32, &g_dtc_activations);
    act.* = act.* + 1;

    const dst_tail = @as(*const volatile u32, &dst_state[buf_words - 1]);
    for (0..settle) |_| {
        if (dst_tail.* != dst_sentinel) break;
    }

    out_ok.* = allEqual(dst_sentinel);
    return core.err.ok;
}

pub fn main() void {
    setupOrHalt();
    bringupOrHalt();

    while (true) {
        var armed_ok = false;
        var disarmed_ok = false;
        const e_arm = runArmed(&armed_ok);
        const e_dis = runDisarmed(&disarmed_ok);

        const arm_good = e_arm == core.err.ok and armed_ok;
        const dis_good = e_dis == core.err.ok and disarmed_ok;
        @as(*volatile u32, &g_dtc_armed_ok).* = if (arm_good) 1 else 0;
        @as(*volatile u32, &g_dtc_disarmed_ok).* = if (dis_good) 1 else 0;

        if (arm_good and dis_good) {
            const msg = "dtc-arm: armed+disarmed OK\r\n";
            _ = board.console.write(msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            const msg = "dtc-arm: FAILED\r\n";
            _ = board.console.write(msg);
            _ = board.leds.toggle(board.leds.led2);
        }

        const hb = @as(*volatile u32, &g_dtc_heartbeat);
        hb.* = hb.* + 1;
        core.time.delayMs(period_ms);
    }
}
