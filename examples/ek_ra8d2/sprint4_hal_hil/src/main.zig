//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Physical HIL verification firmware for Sprint 4 fixed HAL drivers (RA8FW-2666).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const VregStatus = hal.vreg.Status;

const LvdCfg = hal.lvd.Cfg;

const LvdStatus = hal.lvd.Status;

const I3cI2cCfg = hal.i3c.I2cCfg;

const AcmpCfg = hal.acmphs.Cfg;

const TsnCfg = hal.tsn.Config;

const PoegCfg = hal.poeg.Cfg;

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn logStep(name: []const u8, pass: bool) bool {
    _ = board.console.write("sprint4_hal_hil: ");
    _ = board.console.write(name);
    _ = board.console.write(if (pass) "=PASS\r\n" else "=FAIL\r\n");
    return pass;
}

pub fn main() void {
    // Initialize PWR/MSTP gate before board.bringup.run() enables console SCI clock.
    const pwr_init_ok = hal.system.pwr.init() == ok;

    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var all_ok = true;

    var cpu_hz: u32 = 0;
    var pclka_hz: u32 = 0;
    all_ok = logStep("cgc_pll", hal.cgc.getClockHz(0, &cpu_hz) == ok and
        hal.cgc.getClockHz(2, &pclka_hz) == ok and cpu_hz > 0 and pclka_hz > 0) and all_ok;

    var vst: VregStatus = .{};
    var pwr_clk_hz: u32 = 0;
    all_ok = logStep("pwr_vreg", pwr_init_ok and hal.system.pwr.getClockHz(0, &pwr_clk_hz) == ok and
        pwr_clk_hz > 0 and hal.vreg.getStatus(&vst) == ok) and all_ok;

    const lcfg: LvdCfg = .{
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
    var lst: LvdStatus = .{};
    const lvd_ok = hal.lvd.channelInit(1, &lcfg) == ok and hal.lvd.getStatus(1, &lst) == ok;
    _ = hal.lvd.channelDeinit(1);
    all_ok = logStep("pvd_lvd", lvd_ok) and all_ok;

    const icfg: I3cI2cCfg = .{ .bus_hz = 100_000, .pclka_hz = pclka_hz };
    var sdhi_st: u32 = 0;
    all_ok = logStep("i3c_sdhi", hal.i3c_i2c.init(0, &icfg) == ok and
        hal.i3c.i2cDeinit(0) == ok and hal.sdhi.getStatus(0, &sdhi_st) == ok) and all_ok;

    const acfg: AcmpCfg = .{ .ivpsel = 0, .ivrefsel = 0, .edge = 0, .filter_en = false, .invert_out = false };
    var aout: u8 = 0;
    var tmc: i32 = 0;
    const analog_ok = hal.acmphs.init() == ok and hal.acmphs.channelInit(0, &acfg) == ok and
        hal.acmphs.readOutput(0, &aout) == ok and hal.tsn.init(&TsnCfg{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 30 }) == ok;
    _ = hal.tsn.convertToMilliC(2048, &tmc);
    _ = hal.acmphs.channelDeinit(0);
    _ = hal.tsn.deinit();
    all_ok = logStep("acmphs_tsn", analog_ok) and all_ok;

    const pcfg: PoegCfg = .{ .enable_pin = false, .enable_ioc = false, .enable_osc_stop = false, .invert_input = false };
    var pst: u32 = 0;
    const ctrl_ok = hal.poeg.init(0, &pcfg) == ok and
        hal.poeg.getStatus(0, &pst) == ok and
        hal.dmac.dmaInit() == ok and
        hal.dmac.dmac0.stop(0) == ok and
        hal.ipc.init(&hal.ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = 0 }) == ok;
    _ = hal.wdt.refreshFor(0);
    all_ok = logStep("poeg_wdt_dmac_ipc", ctrl_ok) and all_ok;

    if (all_ok) {
        _ = board.console.write("sprint4_hal_hil: ALL PASS\r\n");
    } else {
        _ = board.console.write("sprint4_hal_hil: FAIL\r\n");
    }
    halt();
}
