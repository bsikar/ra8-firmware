//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIIC + I3C(I2C-mode) coexistence self-test for the EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_port_4: u8 = 4;
const k_ra8_pin_0: u8 = 0;
const k_ra8_pin_1: u8 = 1;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_combo_pin_i3c_scl: u16 = 1024;
const k_combo_pin_i3c_sda: u16 = 1025;

const k_combo_baud: u32 = 115_200;
const k_combo_period_ms: u32 = 1000;
const k_combo_bus_hz: u32 = 100_000;
const k_combo_i2c_channel: u8 = 1;
const k_combo_i3c_channel: u8 = 0;
const k_combo_probe_addr: u8 = 0x43;

const msg_ok = "combo: i2c ack=1 i3c initok\r\n";
const msg_i2c = "combo: i2c ack=0 i3c initok\r\n";
const msg_err = "combo: i2c ERROR i3c initok\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: *bool) u16;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn clocksOrHalt() u32 {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    return bringup_out.pclka_hz;
}

fn pfsOrHalt() void {
    if (hal.abi.ra8_pfs_route_peripheral(k_combo_pin_i3c_scl, k_ra8_psel_iic, "combo.scl0") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_combo_pin_i3c_sda, k_ra8_psel_iic, "combo.sda0") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_0, true) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_1, true) != k_ra8_ok) panicHalt();
}

fn setupOrHalt() void {
    const pclka_hz = clocksOrHalt();
    pfsOrHalt();
    if (board.console.init(k_combo_baud) != k_ra8_ok) panicHalt();
    if (board.io_expander.applyProjectSw4Defaults() != k_ra8_ok) panicHalt();
    const i3c_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = k_combo_bus_hz,
        .pclka_hz = pclka_hz,
    };
    if (hal.abi.ra8_i3c_init(k_combo_i3c_channel, &i3c_cfg) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var i2c_acked = false;
        const i2c_err = ra8_i2c_scan(k_combo_i2c_channel, k_combo_probe_addr, &i2c_acked);
        var i3c_acked = false;
        _ = hal.i3c.scan(k_combo_i3c_channel, k_combo_probe_addr, &i3c_acked);

        var msg: []const u8 = msg_err;
        if (i2c_err == k_ra8_ok) {
            msg = if (i2c_acked) msg_ok else msg_i2c;
        }
        if (board.console.write(msg) != k_ra8_ok) break;
        if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) break;
        core.time.delayMs(k_combo_period_ms);
    }
    panicHalt();
}
