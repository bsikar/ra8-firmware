//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIIC (ra8_i2c) controller self-test against the on-board U15 expander.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_i2c_demo_baud: u32 = 115_200;
const k_i2c_demo_period_ms: u32 = 1000;
const k_i2c_demo_iic_channel: u8 = 1;
const k_i2c_demo_probe_addr: u8 = 0x43;

const msg_ack = "i2c: scan 0x43 ack=1\r\n";
const msg_nack = "i2c: scan 0x43 ack=0\r\n";
const msg_err = "i2c: scan ERROR\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: *bool) u16;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (board.console.init(k_i2c_demo_baud) != k_ra8_ok) panicHalt();
    if (board.io_expander.applyProjectSw4Defaults() != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var acked = false;
        const err = ra8_i2c_scan(k_i2c_demo_iic_channel, k_i2c_demo_probe_addr, &acked);
        var msg: []const u8 = msg_err;
        if (err == k_ra8_ok) {
            msg = if (acked) msg_ack else msg_nack;
        } else {
            _ = board.leds.on(k_ra8_board_led2);
        }
        if (board.console.write(msg) != k_ra8_ok) break;
        if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) break;
        core.time.delayMs(k_i2c_demo_period_ms);
    }
    panicHalt();
}
