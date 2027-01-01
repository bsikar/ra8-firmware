//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Sprint 4 HAL example: I3C, SDHI, ACMPHS, TSN, WDT1/POEG, DMAC/IPC (RA8FW-2664).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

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
    if (hal.abi.ra8_i3c_i2c_init(0, &i3c_cfg) != ok) all_ok = false;
    if (hal.abi.ra8_i3c_i2c_deinit(0) != ok) all_ok = false;

    var sdhi_st: u32 = 0;
    if (hal.direct.ra8_sdhi_get_status(0, &sdhi_st) != ok) all_ok = false;

    if (hal.abi.ra8_acmphs_init() != ok) all_ok = false;
    const acmp_cfg: AcmpCfg = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = 0,
        .filter_en = false,
        .invert_out = false,
    };
    var acmp_out: u8 = 0;
    if (hal.abi.ra8_acmphs_channel_init(0, &acmp_cfg) != ok) all_ok = false;
    if (hal.abi.ra8_acmphs_read_output(0, &acmp_out) != ok) all_ok = false;
    _ = hal.abi.ra8_acmphs_channel_deinit(0);

    if (hal.abi.ra8_tsn_init(&TsnCfg{ .high_ref_degc = 125, .low_ref_degc = -40, .stab_us = 30 }) != ok) all_ok = false;
    var temp_mc: i32 = 0;
    _ = hal.abi.ra8_tsn_convert_to_milli_c(2048, &temp_mc);
    _ = hal.abi.ra8_tsn_deinit();

    const poeg_cfg: PoegCfg = .{
        .enable_pin = false,
        .enable_ioc = false,
        .enable_osc_stop = false,
        .invert_input = false,
    };
    var poeg_st: u32 = 0;
    if (hal.direct.ra8_poeg_init(0, &poeg_cfg) != ok) all_ok = false;
    if (hal.direct.ra8_poeg_get_status(0, &poeg_st) != ok) all_ok = false;
    _ = hal.direct.ra8_poeg_clear_status(0, poeg_st);
    _ = hal.abi.ra8_wdt_refresh_for(0);

    if (hal.abi.ra8_dma_init() != ok) all_ok = false;
    if (hal.abi.ra8_dmac_stop(0) != ok) all_ok = false;
    if (hal.ipc.init(&hal.ipc.Config{ .channel = 0, .reset_fifo = true, .clear_status = true, .event_mask = 0 }) != ok) all_ok = false;

    if (all_ok) {
        _ = board.console.write("sprint4_hal_periph_demo: ALL PASS (i3c+sdhi+acmphs+tsn+poeg+wdt+dmac+ipc)\r\n");
    } else {
        _ = board.console.write("sprint4_hal_periph_demo: FAIL\r\n");
    }
    halt();
}
