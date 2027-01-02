//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 CRC-32 IEEE802.3 KAT + DOC add/sub/window match & mismatch test.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const crc_poly_32_ieee802_3: u8 = 4;

const payload = [_]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};

export var g_crc_doc_pass: u32 = 0;
export var g_crc_doc_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_crc_doc_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

fn swCrc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var b: u32 = 0;
        while (b < 8) : (b += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ 0xEDB8_8320;
            } else {
                crc >>= 1;
            }
        }
    }
    return crc ^ 0xFFFF_FFFF;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("crc_doc_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    if (hal.abi.ra8_crc_init(crc_poly_32_ieee802_3) != ok) failHalt("crc_doc_fpb_ra8e1: FAIL crc_init\r\n");
    var hw_crc: u32 = 0;
    if (hal.abi.ra8_crc_compute(&payload, payload.len, &hw_crc) != ok) {
        failHalt("crc_doc_fpb_ra8e1: FAIL crc_compute\r\n");
    }
    if (hw_crc != swCrc32(&payload)) failHalt("crc_doc_fpb_ra8e1: FAIL crc_mismatch\r\n");

    if (hal.sys.doc.ra8_doc_init() != ok) failHalt("crc_doc_fpb_ra8e1: FAIL doc_init\r\n");
    var sum: u16 = 0;
    if (hal.sys.doc.ra8_doc_add16(0x1234, 0x2345, &sum) != ok or sum != 0x3579) {
        failHalt("crc_doc_fpb_ra8e1: FAIL doc_add\r\n");
    }
    var diff: u16 = 0;
    if (hal.sys.doc.ra8_doc_sub16(0x5000, 0x1234, &diff) != ok or diff != 0x3DCC) {
        failHalt("crc_doc_fpb_ra8e1: FAIL doc_sub\r\n");
    }
    if (hal.sys.doc.ra8_doc_set_window(0x1000, 0x2000, hal.sys.doc.window_inside) != ok) {
        failHalt("crc_doc_fpb_ra8e1: FAIL doc_win_cfg\r\n");
    }
    var in_flag = false;
    if (hal.sys.doc.ra8_doc_window_compare(0x1500, &in_flag) != ok or !in_flag) {
        failHalt("crc_doc_fpb_ra8e1: FAIL doc_match\r\n");
    }
    var out_flag = true;
    if (hal.sys.doc.ra8_doc_window_compare(0x3000, &out_flag) != ok or out_flag) {
        failHalt("crc_doc_fpb_ra8e1: FAIL doc_mismatch\r\n");
    }

    const pp: *volatile u32 = &g_crc_doc_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("crc_doc_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
