//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LPM WUPEN0 / WUPEN1 wake-source arm + disarm matrix diagnostic.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_ra8_lpm_wupen0_iwdt: u32 = 65536;
const k_ra8_lpm_wupen0_pvd1: u32 = 262144;
const k_ra8_lpm_wupen0_pvd2: u32 = 524288;
const k_ra8_lpm_wupen0_vbatt: u32 = 1048576;
const k_ra8_lpm_wupen0_rtcalm: u32 = 16777216;
const k_ra8_lpm_wupen0_rtcprd: u32 = 33554432;

const k_ra8_lpm_wupen1_comphs0: u32 = 8;
const k_ra8_lpm_wupen1_sosc: u32 = 128;
const k_ra8_lpm_wupen1_ulpt0u: u32 = 256;
const k_ra8_lpm_wupen1_ulpt0a: u32 = 512;
const k_ra8_lpm_wupen1_ulpt0b: u32 = 1024;
const k_ra8_lpm_wupen1_i3c0: u32 = 2048;

const k_lpm_wupen_all_mask: u32 = 0xFFFFFFFF;
const k_lpm_wake_baud: u32 = 115200;

extern fn ra8_lpm_get_exit_cause(out_cause: *u64) callconv(.c) ra8_err_t;

const s_lpm_wake_boot_msg = "lpm_wake_matrix: boot\r\n";
const s_lpm_wake_done_msg = "lpm_wake_matrix: done\r\n";

pub export var g_lpm_wake_matrix_armed: u64 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{
        .console_baud = k_lpm_wake_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: hal.lpm.Config = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.init(&lpm_cfg) != k_ra8_ok) panicHalt();
}

fn snapshotCause() ra8_err_t {
    var cause: u64 = 0;
    const err = ra8_lpm_get_exit_cause(&cause);
    if (err == k_ra8_ok) {
        const p: *volatile u64 = @ptrCast(&g_lpm_wake_matrix_armed);
        p.* = cause;
    }
    return err;
}

fn walkWupen0() ra8_err_t {
    const bits = [_]u32{
        k_ra8_lpm_wupen0_iwdt,
        k_ra8_lpm_wupen0_pvd1,
        k_ra8_lpm_wupen0_pvd2,
        k_ra8_lpm_wupen0_vbatt,
        k_ra8_lpm_wupen0_rtcalm,
        k_ra8_lpm_wupen0_rtcprd,
    };
    for (bits) |b| {
        var err = hal.lpm.armWupen0Bits(b);
        if (err != k_ra8_ok) return err;
        err = snapshotCause();
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn walkWupen1() ra8_err_t {
    const bits = [_]u32{
        k_ra8_lpm_wupen1_comphs0,
        k_ra8_lpm_wupen1_sosc,
        k_ra8_lpm_wupen1_ulpt0u,
        k_ra8_lpm_wupen1_ulpt0a,
        k_ra8_lpm_wupen1_ulpt0b,
        k_ra8_lpm_wupen1_i3c0,
    };
    for (bits) |b| {
        var err = hal.lpm.armWupen1Bits(b);
        if (err != k_ra8_ok) return err;
        err = snapshotCause();
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

fn disarmAll() ra8_err_t {
    var err = hal.lpm.clearWupen0Bits(k_lpm_wupen_all_mask);
    if (err != k_ra8_ok) return err;
    err = hal.lpm.clearWupen1Bits(k_lpm_wupen_all_mask);
    if (err != k_ra8_ok) return err;
    return snapshotCause();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(s_lpm_wake_boot_msg);

    if (walkWupen0() != k_ra8_ok) panicHalt();
    if (walkWupen1() != k_ra8_ok) panicHalt();
    if (disarmAll() != k_ra8_ok) panicHalt();

    _ = board.console.write(s_lpm_wake_done_msg);
    _ = board.leds.on(board.leds.led1);
    panicHalt();
}
