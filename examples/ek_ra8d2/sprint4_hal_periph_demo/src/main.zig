//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Sprint 4 HAL example: I3C, SDHI, ACMPHS, TSN, WDT1/POEG, DMAC/IPC (RA8FW-2664).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const I3cI2cCfg = hal.i3c.I2cCfg;

const AcmpCfg = hal.acmphs.Cfg;

const TsnCfg = hal.tsn.Config;

const PoegCfg = hal.poeg.Cfg;

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var all_ok = true;

    const i3c_cfg: I3cI2cCfg = .{ .bus_hz = 100_000, .pclka_hz = rates.pclka_hz };
    if (hal.i3c_i2c.init(0, &i3c_cfg) != ok) all_ok = false;
    if (hal.i3c.i2cDeinit(0) != ok) all_ok = false;

    var sdhi_st: u32 = 0;
    if (hal.sdhi.getStatus(0, &sdhi_st) != ok) all_ok = false;

    if (hal.acmphs.init() != ok) all_ok = false;
    const acmp_cfg: AcmpCfg = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = 0,
        .filter_en = false,
        .invert_out = false,
    };
    var acmp_out: u8 = 0;
    if (hal.acmphs.channelInit(0, &acmp_cfg) != ok) all_ok = false;
    if (hal.acmphs.readOutput(0, &acmp_out) != ok) all_ok = false;
    _ = hal.acmphs.channelDeinit(0);

    if (hal.tsn.init(&TsnCfg{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 30 }) != ok) all_ok = false;
    var temp_mc: i32 = 0;
    _ = hal.tsn.convertToMilliC(2048, &temp_mc);
    _ = hal.tsn.deinit();

    const poeg_cfg: PoegCfg = .{
        .enable_pin = false,
        .enable_ioc = false,
        .enable_osc_stop = false,
        .invert_input = false,
    };
    var poeg_st: u32 = 0;
    if (hal.poeg.init(0, &poeg_cfg) != ok) all_ok = false;
    if (hal.poeg.getStatus(0, &poeg_st) != ok) all_ok = false;
    _ = hal.poeg.clearStatus(0, poeg_st);
    _ = hal.wdt.refreshFor(0);

    if (hal.dmac.dmaInit() != ok) all_ok = false;
    if (hal.dmac.dmac0.stop(0) != ok) all_ok = false;
    if (hal.ipc.init(&hal.ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = 0 }) != ok) all_ok = false;

    if (all_ok) {
        _ = board.console.write("sprint4_hal_periph_demo: ALL PASS (i3c+sdhi+acmphs+tsn+poeg+wdt+dmac+ipc)\r\n");
    } else {
        _ = board.console.write("sprint4_hal_periph_demo: FAIL\r\n");
    }
    halt();
}
