//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C (ra8_i3c) controller bring-up self-test for the EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_port_4: u8 = 4;
const k_ra8_pin_0: u8 = 0;
const k_ra8_pin_1: u8 = 1;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_i3c_demo_pin_scl: u16 = 1024;
const k_i3c_demo_pin_sda: u16 = 1025;

const k_i3c_demo_baud: u32 = 115_200;
const k_i3c_demo_period_ms: u32 = 1000;
const k_i3c_demo_bus_hz: u32 = 100_000;
const k_i3c_demo_iic_channel: u8 = 0;
const k_i3c_demo_probe_addr: u8 = 0x43;

const msg_ack = "i3c: ctrl init ok | scan 0x43 ack=1\r\n";
const msg_nack = "i3c: ctrl init ok | scan 0x43 ack=0\r\n";
const msg_err = "i3c: ctrl init ok | bus idle on J27 (bare EVM)\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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
    if (hal.abi.ra8_pfs_route_peripheral(k_i3c_demo_pin_scl, k_ra8_psel_iic, "i3c_loopback.scl0") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_i3c_demo_pin_sda, k_ra8_psel_iic, "i3c_loopback.sda0") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_0, true) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_1, true) != k_ra8_ok) panicHalt();
}

fn setupOrHalt() void {
    const pclka_hz = clocksOrHalt();
    pfsOrHalt();
    if (board.console.init(k_i3c_demo_baud) != k_ra8_ok) panicHalt();
    const iic_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = k_i3c_demo_bus_hz,
        .pclka_hz = pclka_hz,
    };
    if (hal.abi.ra8_i3c_init(k_i3c_demo_iic_channel, &iic_cfg) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var acked = false;
        const err = hal.i3c.scan(k_i3c_demo_iic_channel, k_i3c_demo_probe_addr, &acked);
        var msg: []const u8 = msg_err;
        if (err == k_ra8_ok) {
            msg = if (acked) msg_ack else msg_nack;
        }
        if (board.console.write(msg) != k_ra8_ok) break;
        if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) break;
        core.time.delayMs(k_i3c_demo_period_ms);
    }
    panicHalt();
}
