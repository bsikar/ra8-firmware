//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF (Decryption On The Fly) bring-up + AES self-test demo (EK-RA8D2).
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;

const k_dotf_demo_baud: u32 = 115200;
const k_dotf_demo_period_ms: u32 = 1000;
const k_dotf_demo_ch0: u8 = 0;
const k_dotf_demo_ch1: u8 = 1;
const k_dotf_demo_err_unset: u32 = 0xFFFFFFFF;

const s_dotf_demo_ok_msg = "dotf: ch0/1 init=ok selftest=run ok=Y\r\n";
const s_dotf_demo_bad_msg = "dotf: selftest=FAIL ok=N\r\n";

pub export var g_dotf_ok: u32 = 0;
pub export var g_dotf_init_err: u32 = k_dotf_demo_err_unset;
pub export var g_dotf_reg00: u32 = 0;
pub export var g_dotf_st0_snap: u32 = 0;
pub export var g_dotf_st1_snap: u32 = 0;
pub export var g_dotf_heartbeat: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = k_dotf_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn verdict(st0_err: u16, st1_err: u16, status_err: u16) u8 {
    return if (st0_err == k_ra8_ok and st1_err == k_ra8_ok and status_err == k_ra8_ok) 1 else 0;
}

fn sample(out_ok: *u8) u16 {
    var st0: u32 = 0;
    const st0_err = hal.dotf.ra8_dotf_run_self_test(k_dotf_demo_ch0, &st0);
    @as(*volatile u32, @ptrCast(&g_dotf_st0_snap)).* = st0;

    var st1: u32 = 0;
    const st1_err = hal.dotf.ra8_dotf_run_self_test(k_dotf_demo_ch1, &st1);
    @as(*volatile u32, @ptrCast(&g_dotf_st1_snap)).* = st1;

    var reg00: u32 = 0;
    const stat_err = hal.dotf.ra8_dotf_get_status(k_dotf_demo_ch0, &reg00);
    @as(*volatile u32, @ptrCast(&g_dotf_reg00)).* = reg00;

    out_ok.* = verdict(st0_err, st1_err, stat_err);
    if (st0_err != k_ra8_ok) return st0_err;
    if (st1_err != k_ra8_ok) return st1_err;
    return stat_err;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const init_err = hal.dotf.ra8_dotf_init();
    @as(*volatile u32, @ptrCast(&g_dotf_init_err)).* = init_err;
    if (init_err != k_ra8_ok) panicHalt();

    while (true) {
        var ok: u8 = 0;
        const err = sample(&ok);
        const good = err == k_ra8_ok and ok != 0;
        @as(*volatile u32, @ptrCast(&g_dotf_ok)).* = if (good) 1 else 0;
        if (good) {
            _ = board.console.write(s_dotf_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(s_dotf_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        const hb: *volatile u32 = @ptrCast(&g_dotf_heartbeat);
        hb.* +%= 1;
        core.time.delayMs(k_dotf_demo_period_ms);
    }
}
