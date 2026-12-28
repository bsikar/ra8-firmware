//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LPM WUPEN0 / WUPEN1 wake-source arm + disarm matrix diagnostic.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const ra8_lpm_dcssmode_128us: u8 = 1;
const ra8_lpm_ss2lp_default: u8 = 0;

const ra8_lpm_wupen0_iwdt: u32 = 65536;
const ra8_lpm_wupen0_pvd1: u32 = 262144;
const ra8_lpm_wupen0_pvd2: u32 = 524288;
const ra8_lpm_wupen0_vbatt: u32 = 1048576;
const ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const ra8_lpm_wupen0_rtcprd: u32 = 33554432;

const ra8_lpm_wupen1_comphs0: u32 = 8;
const ra8_lpm_wupen1_sosc: u32 = 128;
const ra8_lpm_wupen1_ulpt0u: u32 = 256;
const ra8_lpm_wupen1_ulpt0a: u32 = 512;
const ra8_lpm_wupen1_ulpt0b: u32 = 1024;
const ra8_lpm_wupen1_i3c0: u32 = 2048;

const lpm_wupen_all_mask: u32 = 0xFFFFFFFF;
const lpm_wake_baud: u32 = 115200;

extern fn ra8_lpm_get_exit_cause(out_cause: *u64) callconv(.c) Ra8Err;

const lpm_wake_boot_msg = "lpm_wake_matrix: boot\r\n";
const lpm_wake_done_msg = "lpm_wake_matrix: done\r\n";

pub export var g_lpm_wake_matrix_armed: u64 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{
        .console_baud = lpm_wake_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) panicHalt();

    const lpm_cfg: hal.lpm.Config = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = ra8_lpm_dcssmode_128us,
        .sscr_low_power = ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.init(&lpm_cfg) != core.err.ok) panicHalt();
}

fn snapshotCause() Ra8Err {
    var cause: u64 = 0;
    const err = ra8_lpm_get_exit_cause(&cause);
    if (err == core.err.ok) {
        const p: *volatile u64 = @ptrCast(&g_lpm_wake_matrix_armed);
        p.* = cause;
    }
    return err;
}

fn walkWupen0() Ra8Err {
    const bits = [_]u32{
        ra8_lpm_wupen0_iwdt,
        ra8_lpm_wupen0_pvd1,
        ra8_lpm_wupen0_pvd2,
        ra8_lpm_wupen0_vbatt,
        ra8_lpm_wupen0_rtcalm,
        ra8_lpm_wupen0_rtcprd,
    };
    for (bits) |b| {
        var err = hal.lpm.armWupen0Bits(b);
        if (err != core.err.ok) return err;
        err = snapshotCause();
        if (err != core.err.ok) return err;
    }
    return core.err.ok;
}

fn walkWupen1() Ra8Err {
    const bits = [_]u32{
        ra8_lpm_wupen1_comphs0,
        ra8_lpm_wupen1_sosc,
        ra8_lpm_wupen1_ulpt0u,
        ra8_lpm_wupen1_ulpt0a,
        ra8_lpm_wupen1_ulpt0b,
        ra8_lpm_wupen1_i3c0,
    };
    for (bits) |b| {
        var err = hal.lpm.armWupen1Bits(b);
        if (err != core.err.ok) return err;
        err = snapshotCause();
        if (err != core.err.ok) return err;
    }
    return core.err.ok;
}

fn disarmAll() Ra8Err {
    var err = hal.lpm.clearWupen0Bits(lpm_wupen_all_mask);
    if (err != core.err.ok) return err;
    err = hal.lpm.clearWupen1Bits(lpm_wupen_all_mask);
    if (err != core.err.ok) return err;
    return snapshotCause();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(lpm_wake_boot_msg);

    if (walkWupen0() != core.err.ok) panicHalt();
    if (walkWupen1() != core.err.ok) panicHalt();
    if (disarmAll() != core.err.ok) panicHalt();

    _ = board.console.write(lpm_wake_done_msg);
    _ = board.leds.on(board.leds.led1);
    panicHalt();
}
