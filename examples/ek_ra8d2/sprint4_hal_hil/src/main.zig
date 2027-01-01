//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Physical HIL verification firmware for Sprint 4 fixed HAL drivers (RA8FW-2666).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const VregStatus = extern struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    mode: u8 = 0,
    vccsel_dec: u8 = 0,
    lv_profile: u8 = 0,
    ocp: u8 = 0,
    dcdc_ready: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    io_buf_on: bool = false,
};

const LvdCfg = extern struct {
    threshold: u8,
    edge: u8,
    irq_type: u8,
    response: u8,
    negate: u8,
    hysteresis: u8,
    filter_div: u8,
    filter_en: bool,
    irq_enable: bool,
    clear_status: bool,
};

const LvdStatus = extern struct {
    crossed: bool = false,
    above: bool = false,
};

const I3cI2cCfg = extern struct {
    bus_hz: u32,
    pclka_hz: u32,
};

const AcmpCfg = extern struct {
    ivpsel: u8,
    ivrefsel: u8,
    edge: u8,
    filter_en: bool,
    invert_out: bool,
};

const TsnCfg = extern struct {
    high_ref_degc: i16,
    low_ref_degc: i16,
    stab_us: u16,
};

const PoegCfg = extern struct {
    enable_pin: bool,
    enable_ioc: bool,
    enable_osc_stop: bool,
    invert_input: bool,
};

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
    const pwr_init_ok = hal.abi.ra8_pwr_init() == ok;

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
    all_ok = logStep("cgc_pll", hal.abi.ra8_cgc_get_clock_hz(0, &cpu_hz) == ok and
        hal.abi.ra8_cgc_get_clock_hz(2, &pclka_hz) == ok and cpu_hz > 0 and pclka_hz > 0) and all_ok;

    var vst: VregStatus = .{};
    var pwr_clk_hz: u32 = 0;
    all_ok = logStep("pwr_vreg", pwr_init_ok and hal.direct.ra8_pwr_get_clock_hz(0, &pwr_clk_hz) == ok and
        pwr_clk_hz > 0 and hal.abi.ra8_vreg_get_status(&vst) == ok) and all_ok;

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
    const lvd_ok = hal.abi.ra8_lvd_channel_init(1, &lcfg) == ok and hal.abi.ra8_lvd_get_status(1, &lst) == ok;
    _ = hal.abi.ra8_lvd_channel_deinit(1);
    all_ok = logStep("pvd_lvd", lvd_ok) and all_ok;

    const icfg: I3cI2cCfg = .{ .bus_hz = 100_000, .pclka_hz = pclka_hz };
    var sdhi_st: u32 = 0;
    all_ok = logStep("i3c_sdhi", hal.abi.ra8_i3c_i2c_init(0, &icfg) == ok and
        hal.abi.ra8_i3c_i2c_deinit(0) == ok and hal.direct.ra8_sdhi_get_status(0, &sdhi_st) == ok) and all_ok;

    const acfg: AcmpCfg = .{ .ivpsel = 0, .ivrefsel = 0, .edge = 0, .filter_en = false, .invert_out = false };
    var aout: u8 = 0;
    var tmc: i32 = 0;
    const analog_ok = hal.abi.ra8_acmphs_init() == ok and hal.abi.ra8_acmphs_channel_init(0, &acfg) == ok and
        hal.abi.ra8_acmphs_read_output(0, &aout) == ok and hal.abi.ra8_tsn_init(&TsnCfg{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 30 }) == ok;
    _ = hal.abi.ra8_tsn_convert_to_milli_c(2048, &tmc);
    _ = hal.abi.ra8_acmphs_channel_deinit(0);
    _ = hal.abi.ra8_tsn_deinit();
    all_ok = logStep("acmphs_tsn", analog_ok) and all_ok;

    const pcfg: PoegCfg = .{ .enable_pin = false, .enable_ioc = false, .enable_osc_stop = false, .invert_input = false };
    var pst: u32 = 0;
    const ctrl_ok = hal.direct.ra8_poeg_init(0, &pcfg) == ok and
        hal.direct.ra8_poeg_get_status(0, &pst) == ok and
        hal.abi.ra8_dma_init() == ok and
        hal.abi.ra8_dmac_stop(0) == ok and
        hal.ipc.init(&hal.ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = 0 }) == ok;
    _ = hal.abi.ra8_wdt_refresh_for(0);
    all_ok = logStep("poeg_wdt_dmac_ipc", ctrl_ok) and all_ok;

    if (all_ok) {
        _ = board.console.write("sprint4_hal_hil: ALL PASS\r\n");
    } else {
        _ = board.console.write("sprint4_hal_hil: FAIL\r\n");
    }
    halt();
}
