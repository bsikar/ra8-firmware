//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Data Operation Circuit (DOC) hardware vs software check.
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_doc_demo_period_ms: u32 = 1000;

const s_doc_demo_operands = [8]u16{
    0x1111, 0x2222, 0x3333, 0x0F0F,
    0xF0F0, 0x00FF, 0xFF00, 0xDEAD,
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub export var g_doc_match: u32 = 0;
pub export var g_doc_mismatch: u32 = 0;

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(id));
}
extern fn ra8_doc_init() callconv(.c) u16;
extern fn ra8_doc_add16(a: u16, b: u16, out: ?*u16) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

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
        const err = ra8_doc_add16(acc, op, &partial);
        if (err != k_ra8_ok) return err;
        acc = partial;
    }
    out_sum.* = acc;
    return k_ra8_ok;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_doc_init() != k_ra8_ok) panicHalt();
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
    ra8_isr_globals_enable();

    while (true) {
        var match: u8 = 0;
        const err = oneIter(&match);
        if (err == k_ra8_ok and match != 0) {
            const p: *volatile u32 = @ptrCast(&g_doc_match);
            p.* +%= 1;
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            const p: *volatile u32 = @ptrCast(&g_doc_mismatch);
            p.* +%= 1;
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        ra8_delay_ms(k_doc_demo_period_ms);
    }
}
