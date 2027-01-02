//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Sprint 4 HAL example: CGC/PLL, PVD/LVD, VREG, and PWR (RA8FW-2664).

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const VregStatus = hal.vreg.Status;

const LvdCfg = hal.lvd.Cfg;

const LvdStatus = hal.lvd.Status;

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    // Initialize PWR/MSTP gate before board.bringup.run() enables console SCI clock.
    const pwr_ok = hal.system.pwr.init() == ok;

    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var all_ok = pwr_ok;

    var cpuclk0_hz: u32 = 0;
    var pclka_hz: u32 = 0;
    if (hal.cgc.getClockHz(0, &cpuclk0_hz) != ok or cpuclk0_hz == 0) all_ok = false;
    if (hal.cgc.getClockHz(2, &pclka_hz) != ok or pclka_hz == 0) all_ok = false;

    var pwr_clk_hz: u32 = 0;
    if (hal.system.pwr.getClockHz(0, &pwr_clk_hz) != ok or pwr_clk_hz == 0) all_ok = false;

    var vreg_st: VregStatus = .{};
    if (hal.vreg.getStatus(&vreg_st) != ok) all_ok = false;

    const lvd_cfg: LvdCfg = .{
        .threshold = 9,
        .edge = 2,
        .irq_type = 1,
        .response = 0,
        .negate = 0,
        .hysteresis = 0,
        .filter_div = 2,
        .filter_en = false,
        .irq_enable = false,
        .clear_status = true,
    };
    var lvd_st: LvdStatus = .{};
    if (hal.lvd.channelInit(1, &lvd_cfg) != ok) all_ok = false;
    if (hal.lvd.getStatus(1, &lvd_st) != ok) all_ok = false;
    _ = hal.lvd.channelDeinit(1);

    if (all_ok) {
        _ = board.console.write("sprint4_hal_power_clock_demo: ALL PASS (cgc+pwr+vreg+lvd)\r\n");
    } else {
        _ = board.console.write("sprint4_hal_power_clock_demo: FAIL\r\n");
    }
    halt();
}
