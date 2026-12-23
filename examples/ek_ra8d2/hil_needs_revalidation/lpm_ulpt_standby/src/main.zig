//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ULPT0-underflow wake from Software Standby (LPSCR.LPMD = 0x5).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_lus_baud: u32 = 115200;
const k_lus_period_ticks: u32 = 0x4000;

const s_lus_boot_msg = "lpm_ulpt: boot\r\n";
const s_lus_wake_msg = "lpm_ulpt: wake\r\n";

pub export var g_lpm_ulpt_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn ulptIsr(_: ?*anyopaque) callconv(.c) void {
    const p: *volatile u32 = @ptrCast(&g_lpm_ulpt_wake_count);
    p.* += 1;
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_lus_baud };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: hal.lpm.Config = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (hal.lpm.prcrUnlock() != k_ra8_ok) panicHalt();
    const lpm_err = hal.lpm.init(&lpm_cfg);
    if (hal.lpm.prcrRelock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

fn armWake() ra8_err_t {
    const err = hal.isr.init();
    if (err != k_ra8_ok) return err;
    return hal.abi.ra8_lpm_ulpt_wake_prepare(&ulptIsr, null, k_ra8_isr_prio_default);
}

pub fn main() void {
    setupOrHalt();
    if (armWake() != k_ra8_ok) panicHalt();
    hal.isr.enableGlobals();

    _ = board.console.write(s_lus_boot_msg);
    _ = board.console.flush();

    while (true) {
        if (hal.abi.ra8_lpm_ulpt_standby_ticks(k_lus_period_ticks) != k_ra8_ok) break;
        if (board.console.write(s_lus_wake_msg) != k_ra8_ok) break;
        _ = board.console.flush();
    }
    panicHalt();
}
