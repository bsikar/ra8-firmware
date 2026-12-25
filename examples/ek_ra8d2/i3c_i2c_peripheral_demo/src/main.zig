// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! IIC_B peripheral-mode demo on EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_iic_peripheral_period_ms: u32 = 1;
const k_iic_peripheral_channel: u8 = 0;
const k_iic_peripheral_addr_7b: u8 = 0x42;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_board_led1: u8 = board.leds.led1;
const k_ra8_board_bringup_led1: u32 = board.bringup.Leds.led1;
const k_ra8_i3c_peripheral_status_rx_full: u8 = 0x02;
const k_ra8_i3c_peripheral_status_tx_empty: u8 = 0x04;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const I3cPeripheralCfg = extern struct {
    peripheral_addr_7b: u8 = 0,
    general_call: u8 = 0,
};

extern fn ra8_i3c_peripheral_open(channel: u8, cfg: *const I3cPeripheralCfg) callconv(.c) u16;
extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: *u8) callconv(.c) u16;
extern fn ra8_i3c_peripheral_receive(channel: u8, buf: [*]u8, len: u32) callconv(.c) u16;
extern fn ra8_i3c_peripheral_send(channel: u8, data: [*]const u8, len: u32) callconv(.c) u16;

fn internalIicPeripheralPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn internalIicPeripheralSetupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        internalIicPeripheralPanicHalt();
    }
    const cfg = I3cPeripheralCfg{
        .peripheral_addr_7b = k_iic_peripheral_addr_7b,
        .general_call = 0,
    };
    if (ra8_i3c_peripheral_open(k_iic_peripheral_channel, &cfg) != k_ra8_ok) {
        internalIicPeripheralPanicHalt();
    }
}

fn internalIicPeripheralService(last_byte: *u8) u16 {
    var mask: u8 = 0;
    if (ra8_i3c_peripheral_status(k_iic_peripheral_channel, &mask) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    var did_anything = false;
    if ((mask & k_ra8_i3c_peripheral_status_rx_full) != 0) {
        var b: u8 = 0;
        if (ra8_i3c_peripheral_receive(k_iic_peripheral_channel, (&b)[0..1].ptr, 1) != k_ra8_ok) {
            return k_ra8_err_hw_error;
        }
        last_byte.* = b;
        did_anything = true;
    }
    if ((mask & k_ra8_i3c_peripheral_status_tx_empty) != 0) {
        if (ra8_i3c_peripheral_send(k_iic_peripheral_channel, last_byte[0..1].ptr, 1) != k_ra8_ok) {
            return k_ra8_err_hw_error;
        }
        did_anything = true;
    }
    if (did_anything) {
        _ = board.leds.toggle(k_ra8_board_led1);
    }
    return k_ra8_ok;
}

pub fn main() void {
    internalIicPeripheralSetupOrHalt();
    hal.isr.enableGlobals();

    var last_byte: u8 = 0;
    while (true) {
        if (internalIicPeripheralService(&last_byte) != k_ra8_ok) {
            break;
        }
        core.time.delayMs(k_iic_peripheral_period_ms);
    }
    internalIicPeripheralPanicHalt();
}
