//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 standalone clock/power verification example (RA8FW-2664).

const board = @import("ra8_board");

const sysc_prcr_s: usize = 0x4001_E3FA;
const sysc_sckscr: usize = 0x4001_E026;
const prcr_lock_expected: u16 = 0x0000;

export var g_clock_pwr_fpb_ra8e1_tick: u32 = 0;

pub fn main() void {
    board.init();

    const id = board.cpuid();
    const prcr_val = @as(*const volatile u16, @ptrFromInt(sysc_prcr_s)).* & 0x000F;
    const sckscr_val = @as(*const volatile u8, @ptrFromInt(sysc_sckscr)).*;

    board.uartWriteStr("clock_pwr_fpb_ra8e1: cpuid=0x");
    board.uartWriteHex32(id);
    board.uartWriteStr(" sckscr=");
    board.uartWriteU32(sckscr_val);
    board.uartWriteStr(" prcr=");
    board.uartWriteU32(prcr_val);
    if (id != 0 and prcr_val == prcr_lock_expected) {
        board.uartWriteStr(" PASS\r\n");
    } else {
        board.uartWriteStr(" FAIL\r\n");
    }

    const tick_ptr: *volatile u32 = &g_clock_pwr_fpb_ra8e1_tick;
    while (true) {
        board.led1Toggle();
        tick_ptr.* = tick_ptr.* +% 1;
        board.delayCycles(25000);
    }
}
