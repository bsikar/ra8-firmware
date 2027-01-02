//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 RIIC1 bring-up, bus scan, and deinit verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const iic_channel: u8 = board.pins.i2c.iic1_channel;
const iic_bus_hz: u32 = 100_000;

export var g_i2c_pass: u32 = 0;
export var g_i2c_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_i2c_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("i2c_loopback_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    const i2c_cfg: hal.i2c.Cfg = .{
        .bus_hz = iic_bus_hz,
        .pclkb_hz = rates.pclka_hz,
    };
    if (hal.abi.ra8_i2c_init(iic_channel, &i2c_cfg) != ok) {
        failHalt("i2c_loopback_fpb_ra8e1: FAIL init\r\n");
    }

    const probe_addrs = [_]u8{ 0x48, 0x50, 0x68 };
    for (probe_addrs) |addr| {
        var acked = false;
        if (hal.abi.ra8_i2c_scan(iic_channel, addr, &acked) != ok) {
            failHalt("i2c_loopback_fpb_ra8e1: FAIL scan\r\n");
        }
    }

    if (hal.abi.ra8_i2c_deinit(iic_channel) != ok) {
        failHalt("i2c_loopback_fpb_ra8e1: FAIL deinit\r\n");
    }

    const pp: *volatile u32 = &g_i2c_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("i2c_loopback_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
