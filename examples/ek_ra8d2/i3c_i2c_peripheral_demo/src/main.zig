// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! IIC_B peripheral-mode demo on EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const iic_peripheral_period_ms: u32 = 1;
const iic_peripheral_channel: u8 = 0;
const iic_peripheral_addr_7b: u8 = 0x42;

const hw_error: u16 = 516;
const ra8_board_led1: u8 = board.leds.led1;
const ra8_board_bringup_led1: u32 = board.bringup.Leds.led1;
const ra8_i3c_peripheral_status_rx_full: u8 = 0x02;
const ra8_i3c_peripheral_status_tx_empty: u8 = 0x04;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const I3cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

const ra8_i3c_peripheral_open = hal.direct.ra8_i3c_peripheral_open;
const ra8_i3c_peripheral_status = hal.direct.ra8_i3c_peripheral_status;
const ra8_i3c_peripheral_receive = hal.direct.ra8_i3c_peripheral_receive;
const ra8_i3c_peripheral_send = hal.direct.ra8_i3c_peripheral_send;
pub export var g_i3c_peripheral_poll: u32 = 0;
pub export var g_i3c_peripheral_err: u32 = 0;

fn iicPeripheralPanicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_i3c_peripheral_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

fn iicPeripheralSetupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) {
        iicPeripheralPanicHalt();
    }
    const cfg = I3cPeripheralCfg{
        .peripheral_addr_7b = iic_peripheral_addr_7b,
        .general_call = 0,
    };
    if (ra8_i3c_peripheral_open(iic_peripheral_channel, &cfg) != core.err.ok) {
        iicPeripheralPanicHalt();
    }
}

fn iicPeripheralService(last_byte: *u8) u16 {
    var mask: u8 = 0;
    if (ra8_i3c_peripheral_status(iic_peripheral_channel, &mask) != core.err.ok) {
        return hw_error;
    }
    var did_anything = false;
    if ((mask & ra8_i3c_peripheral_status_rx_full) != 0) {
        var b: u8 = 0;
        if (ra8_i3c_peripheral_receive(iic_peripheral_channel, (&b)[0..1].ptr, 1) != core.err.ok) {
            return hw_error;
        }
        last_byte.* = b;
        did_anything = true;
    }
    if ((mask & ra8_i3c_peripheral_status_tx_empty) != 0) {
        if (ra8_i3c_peripheral_send(iic_peripheral_channel, last_byte[0..1].ptr, 1) != core.err.ok) {
            return hw_error;
        }
        did_anything = true;
    }
    if (did_anything) {
        _ = board.leds.toggle(ra8_board_led1);
    }
    return core.err.ok;
}

pub fn main() void {
    iicPeripheralSetupOrHalt();
    hal.isr.enableGlobals();

    const poll_ptr: *volatile u32 = &g_i3c_peripheral_poll;
    var last_byte: u8 = 0;
    while (true) {
        if (iicPeripheralService(&last_byte) != core.err.ok) {
            break;
        }
        poll_ptr.* +%= 1;
        core.time.delayMs(iic_peripheral_period_ms);
    }
    iicPeripheralPanicHalt();
}
