//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native I3C SDR + ENTDAA + CCC controller bring-up self-test for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_psel_iic: u8 = 7;
const ra8_port_4: u8 = 4;
const ra8_pin_0: u8 = 0;
const ra8_pin_1: u8 = 1;
const i3c_mode_native: u8 = 0;
const i3c_pin_scl: u16 = 1024;
const i3c_pin_sda: u16 = 1025;

const i3c_baud: u32 = 115_200;
const i3c_period_ms: u32 = 1000;
const i3c_sdr_hz: u32 = 1_000_000;
const i3c_channel: u8 = 0;
const i3c_static_addr: u8 = 0x43;
const i3c_dyn_addr: u8 = 0x08;

const ccc_disec: u8 = 0x01;
const ccc_setmwl: u8 = 0x09;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn clocksOrHalt() u32 {
    const bringup_cfg = board.bringup.Cfg{};
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    return bringup_out.pclka_hz;
}

fn pfsOrHalt() void {
    if (hal.abi.ra8_pfs_route_peripheral(i3c_pin_scl, ra8_psel_iic, "i3c_loopback.scl0") != ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(i3c_pin_sda, ra8_psel_iic, "i3c_loopback.sda0") != ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(ra8_port_4, ra8_pin_0, true) != ok) panicHalt();
    if (hal.abi.ra8_mpc_set_open_drain(ra8_port_4, ra8_pin_1, true) != ok) panicHalt();
}

fn setupOrHalt() void {
    const pclka_hz = clocksOrHalt();
    pfsOrHalt();
    if (board.console.init(i3c_baud) != ok) panicHalt();
    const cfg = I3cCfg{
        .mode = i3c_mode_native,
        .bus_hz = i3c_sdr_hz,
        .pclka_hz = pclka_hz,
    };
    if (hal.abi.ra8_i3c_init(i3c_channel, &cfg) != ok) panicHalt();
    if (board.leds.init(board.leds.led1) != ok) panicHalt();
    if (board.leds.init(board.leds.led2) != ok) panicHalt();
}

fn runNativeProtocolCycle() u16 {
    var rc = hal.direct.i3c_ccc.ra8_i3c_reset_dynamic_addresses();
    if (rc != ok) return rc;

    const disec_payload = [_]u8{0x0B};
    rc = hal.i3c.sendCcc(ccc_disec, 0, &disec_payload);
    if (rc != ok) return rc;

    var daa_targets: [2]hal.i3c.Target = @splat(.{
        .pid = @splat(0),
        .bcr = 0,
        .dcr = 0,
        .dynamic_address = 0,
    });
    rc = hal.i3c.assignDynamicAddresses(&daa_targets);
    if (rc != ok) return rc;

    rc = hal.direct.i3c_ccc.ra8_i3c_set_dynamic_address(i3c_static_addr, i3c_dyn_addr);
    if (rc != ok) return rc;

    const mwl_payload = [_]u8{ 0x00, 0x40 };
    rc = hal.i3c.sendCcc(ccc_setmwl, 0, &mwl_payload);
    if (rc != ok) return rc;

    rc = hal.i3c.ibiEnable(i3c_dyn_addr);
    if (rc != ok) return rc;

    const sdr_frame = [_]u8{ 0xA5, 0x5A, 0x3C, 0xC3 };
    return hal.i3c.write(i3c_channel, i3c_dyn_addr, &sdr_frame, false);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        const rc = runNativeProtocolCycle();
        if (rc == ok) {
            if (board.console.write("i3c: ctrl init ok | native sdr+entdaa+ccc PASS\r\n") != ok) break;
            if (board.leds.toggle(board.leds.led1) != ok) break;
        } else {
            _ = board.console.write("i3c: native sdr+entdaa+ccc FAIL\r\n");
            _ = board.leds.on(board.leds.led2);
        }
        core.time.delayMs(i3c_period_ms);
    }
    panicHalt();
}
