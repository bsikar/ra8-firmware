//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 LPM Sleep/WFI entry and timer wake-up verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const lpm_dcssmode_128us: u8 = 1;
const lpm_ss2lp_default: u8 = 0;
const sleep_mode_sleep: u8 = 0;
const required_wakes: u32 = 3;

const LpmCfg = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};

export var g_lpm_wakes: u32 = 0;
export var g_lpm_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_lpm_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL bringup\r\n");

    const lpm_cfg: LpmCfg = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = lpm_dcssmode_128us,
        .sscr_low_power = lpm_ss2lp_default,
    };
    if (hal.abi.ra8_lpm_prcr_unlock() != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL unlock\r\n");
    const init_err = hal.abi.ra8_lpm_init(&lpm_cfg);
    if (hal.abi.ra8_lpm_prcr_relock() != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL relock\r\n");
    if (init_err != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL init\r\n");

    hal.isr.enableGlobals();

    var wakes: u32 = 0;
    while (wakes < required_wakes) : (wakes += 1) {
        if (hal.abi.ra8_lpm_prcr_unlock() != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL unlock2\r\n");
        const sleep_err = hal.abi.ra8_lpm_enter_sleep(sleep_mode_sleep);
        if (hal.abi.ra8_lpm_prcr_relock() != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL relock2\r\n");
        if (sleep_err != ok) failHalt("lpm_sleep_wake_fpb_ra8e1: FAIL sleep\r\n");

        core.time.delayMs(10);
        const wp: *volatile u32 = &g_lpm_wakes;
        wp.* = wakes + 1;
        _ = board.leds.toggle(board.leds.led1);
    }

    _ = board.console.write("lpm_sleep_wake_fpb_ra8e1: PASS\r\n");
    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
