//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DTC block-transfer demo driven through ra8_isr_set_dtc() (IELSRn.DTCE).

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;

const k_baud: u32 = 115_200;
const k_period_ms: u32 = 1000;
const k_buf_words: usize = 256;
const k_poll_limit: u32 = 200_000;
const k_settle: u32 = 20_000;
const k_dst_sentinel: u32 = 0xA5A5_A5A5;
const k_byte_sh: u5 = 8;
const k_isr_prio: u8 = 12;
const k_event_swevt0: u16 = 0x0CC;
const k_swevt_index: u8 = 0;
const k_block_units: u16 = 256;
const k_block_count: u16 = 1;
const k_vector_entries: usize = 96;

comptime {
    if (@sizeOf(hal.dtc.TiSlot) != 16 or @alignOf(hal.dtc.TiSlot) != 16) {
        @compileError("DtcTi must match 16-byte / 16-aligned r_dtc_xfer_info_t");
    }
}

extern fn ra8_isr_set_dtc(slot: u16, enable: bool) callconv(.c) u16;

var s_src: [k_buf_words]u32 = @splat(0);
var s_dst: [k_buf_words]u32 = @splat(0);
var s_dtc_vt: [k_vector_entries]u32 align(1024) = @splat(0);
var s_dtc_ti: hal.dtc.TiSlot = .{ .ti = .{} };
var s_dtc_slot: u16 = 0;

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
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (hal.isr.init() != k_ra8_ok) panicHalt();
    if (hal.sys.elc.ra8_elc_init() != k_ra8_ok) panicHalt();
    if (board.console.init(k_baud) != k_ra8_ok) panicHalt();
    if (board.leds.init(board.leds.led1) != k_ra8_ok) panicHalt();
    if (board.leds.init(board.leds.led2) != k_ra8_ok) panicHalt();
}

fn fillBuffers(dst_init: u32) void {
    for (0..k_buf_words) |i| {
        const w: u32 = @intCast(i);
        s_src[i] = w ^ (w >> k_byte_sh);
        s_dst[i] = dst_init;
    }
}

fn bindTransfer() u16 {
    const cfg = hal.dtc.Cfg{
        .src = &s_src,
        .dst = &s_dst,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_block,
        .unit_count = k_block_units,
        .block_count = k_block_count,
    };
    return hal.dtc.ra8_dtc_bind_activation(s_dtc_slot, &cfg, &s_dtc_ti);
}

fn bringupOrHalt() void {
    if (hal.dtc.ra8_dtc_init(&s_dtc_vt) != k_ra8_ok) panicHalt();
    if (hal.dtc.ra8_dtc_attach_handler(completeCb, null) != k_ra8_ok) panicHalt();
    if (hal.isr.register(k_event_swevt0, @ptrCast(&swevtIsr), null, k_isr_prio, &s_dtc_slot) != k_ra8_ok) {
        panicHalt();
    }
    if (bindTransfer() != k_ra8_ok) panicHalt();
    if (hal.dtc.ra8_dtc_enable() != k_ra8_ok) panicHalt();
}

fn allMatchSrc() u8 {
    for (0..k_buf_words) |i| {
        if (s_dst[i] != s_src[i]) return 0;
    }
    return 1;
}

fn allEqual(expect: u32) u8 {
    for (0..k_buf_words) |i| {
        if (s_dst[i] != expect) return 0;
    }
    return 1;
}

fn runArmed(out_ok: *u8) u16 {
    fillBuffers(0);
    const arm = bindTransfer();
    if (arm != k_ra8_ok) return arm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(k_swevt_index);
    if (trig != k_ra8_ok) return trig;

    const act = @as(*volatile u32, &g_dtc_activations);
    act.* = act.* + 1;

    const dst_tail = @as(*const volatile u32, &s_dst[k_buf_words - 1]);
    for (0..k_poll_limit) |_| {
        if (dst_tail.* == s_src[k_buf_words - 1]) break;
    }

    out_ok.* = allMatchSrc();
    return k_ra8_ok;
}

fn runDisarmed(out_ok: *u8) u16 {
    fillBuffers(k_dst_sentinel);
    const bind = bindTransfer();
    if (bind != k_ra8_ok) return bind;
    const disarm = ra8_isr_set_dtc(s_dtc_slot, false);
    if (disarm != k_ra8_ok) return disarm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(k_swevt_index);
    if (trig != k_ra8_ok) return trig;

    const act = @as(*volatile u32, &g_dtc_activations);
    act.* = act.* + 1;

    const dst_tail = @as(*const volatile u32, &s_dst[k_buf_words - 1]);
    for (0..k_settle) |_| {
        if (dst_tail.* != k_dst_sentinel) break;
    }

    out_ok.* = allEqual(k_dst_sentinel);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    bringupOrHalt();

    while (true) {
        var armed_ok: u8 = 0;
        var disarmed_ok: u8 = 0;
        const e_arm = runArmed(&armed_ok);
        const e_dis = runDisarmed(&disarmed_ok);

        const arm_good: u32 = if (e_arm == k_ra8_ok and armed_ok != 0) 1 else 0;
        const dis_good: u32 = if (e_dis == k_ra8_ok and disarmed_ok != 0) 1 else 0;
        @as(*volatile u32, &g_dtc_armed_ok).* = arm_good;
        @as(*volatile u32, &g_dtc_disarmed_ok).* = dis_good;

        if (arm_good != 0 and dis_good != 0) {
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
        core.time.delayMs(k_period_ms);
    }
}
