//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIIC (ra8_i2c) controller self-test against the on-board U15 expander.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_led2: u8 = 1;

const i2c_demo_baud: u32 = 115_200;
const i2c_demo_period_ms: u32 = 1000;
const i2c_demo_iic_channel: u8 = 1;
const i2c_demo_probe_addr: u8 = 0x43;

const msg_ack = "i2c: scan 0x43 ack=1\r\n";
const msg_nack = "i2c: scan 0x43 ack=0\r\n";
const msg_err = "i2c: scan ERROR\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: *bool) u16 {
    return hal.abi.ra8_i2c_scan(channel, peripheral_7b, out_acked);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    if (board.console.init(i2c_demo_baud) != ok) panicHalt();
    if (board.io_expander.applyProjectSw4Defaults() != ok) panicHalt();
    if (board.leds.init(ra8_board_led1) != ok) panicHalt();
    if (board.leds.init(ra8_board_led2) != ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var acked = false;
        const err = ra8_i2c_scan(i2c_demo_iic_channel, i2c_demo_probe_addr, &acked);
        var msg: []const u8 = msg_err;
        if (err == ok) {
            msg = if (acked) msg_ack else msg_nack;
        } else {
            _ = board.leds.on(ra8_board_led2);
        }
        if (board.console.write(msg) != ok) break;
        if (board.leds.toggle(ra8_board_led1) != ok) break;
        core.time.delayMs(i2c_demo_period_ms);
    }
    panicHalt();
}
