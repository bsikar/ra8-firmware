//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Data Operation Circuit (DOC) hardware vs software check.
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;
const k_doc_demo_period_ms: u32 = 1000;

const s_doc_demo_operands = [8]u16{
    0x1111, 0x2222, 0x3333, 0x0F0F,
    0xF0F0, 0x00FF, 0xFF00, 0xDEAD,
};

pub export var g_doc_match: u32 = 0;
pub export var g_doc_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn swSum() u16 {
    var acc: u16 = 0;
    for (s_doc_demo_operands) |op| {
        acc +%= op;
    }
    return acc;
}

fn hwSum(out_sum: *u16) u16 {
    var acc: u16 = s_doc_demo_operands[0];
    for (s_doc_demo_operands[1..]) |op| {
        var partial: u16 = 0;
        const err = hal.sys.doc.ra8_doc_add16(acc, op, &partial);
        if (err != k_ra8_ok) return err;
        acc = partial;
    }
    out_sum.* = acc;
    return k_ra8_ok;
}

fn setupOrHalt() void {
    const cfg = board.bringup.Cfg{
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (hal.sys.doc.ra8_doc_init() != k_ra8_ok) panicHalt();
}

fn oneIter(out_match: *u8) u16 {
    var hw: u16 = 0;
    const err = hwSum(&hw);
    if (err != k_ra8_ok) return err;
    out_match.* = if (hw == swSum()) 1 else 0;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var match: u8 = 0;
        const err = oneIter(&match);
        if (err == k_ra8_ok and match != 0) {
            const p: *volatile u32 = @ptrCast(&g_doc_match);
            p.* +%= 1;
            _ = board.leds.toggle(board.leds.led1);
        } else {
            const p: *volatile u32 = @ptrCast(&g_doc_mismatch);
            p.* +%= 1;
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(k_doc_demo_period_ms);
    }
}
