//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT period-streaming DMA HIL demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_4: u8 = 1;

const k_gpt_dma_demo_initial_period: u32 = 0x0000_FFFF;
const k_gpt_dma_demo_period_count: u16 = 4;
const k_gpt_dma_demo_rearm_delay_ms: u32 = 10;
const k_gpt_dma_demo_channel: u8 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const GptCfg = hal.gpt.Cfg;

const DmaCompleteFn = ?*const fn (?*anyopaque) callconv(.c) void;

extern fn ra8_dma_release(channel: u8) u16;
extern fn ra8_gpt_write_dma(
    channel: u8,
    periods: [*]const u32,
    count: u16,
    on_complete: DmaCompleteFn,
    ctx: ?*anyopaque,
    out_dma_channel: *u8,
) u16;

const s_period_table = [k_gpt_dma_demo_period_count]u32{
    0x0000_1000,
    0x0000_2000,
    0x0000_4000,
    0x0000_FFFF,
};

export var g_gpt_dma_match: u32 = 0;
export var g_gpt_dma_mismatch: u32 = 0;
var s_dma_done: u8 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_dma_init() != k_ra8_ok) panicHalt();
}

fn onComplete(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    const done_ptr: *volatile u8 = &s_dma_done;
    done_ptr.* = 1;
    _ = board.leds.toggle(k_ra8_board_led1);
}

fn armChannel() u16 {
    const cfg = GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_4,
        .period = k_gpt_dma_demo_initial_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    return hal.abi.ra8_gpt_init(k_gpt_dma_demo_channel, &cfg);
}

fn runOne() bool {
    const done_ptr: *volatile u8 = &s_dma_done;
    done_ptr.* = 0;
    var dma_chan: u8 = 0;
    if (ra8_gpt_write_dma(
        k_gpt_dma_demo_channel,
        &s_period_table,
        k_gpt_dma_demo_period_count,
        onComplete,
        null,
        &dma_chan,
    ) != k_ra8_ok) {
        return false;
    }
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        if (done_ptr.* != 0) break;
        core.time.delayMs(1);
    }
    _ = ra8_dma_release(dma_chan);
    return true;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (armChannel() != k_ra8_ok) panicHalt();

    while (true) {
        if (runOne()) {
            const p: *volatile u32 = &g_gpt_dma_match;
            p.* += 1;
        } else {
            const p: *volatile u32 = &g_gpt_dma_mismatch;
            p.* += 1;
        }
        core.time.delayMs(k_gpt_dma_demo_rearm_delay_ms);
    }
}
