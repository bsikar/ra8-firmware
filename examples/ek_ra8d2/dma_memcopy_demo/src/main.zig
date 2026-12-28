// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! DMAC memory-to-memory transfer demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;

const dma_demo_baud: u32 = 115200;
const dma_demo_period_ms: u32 = 1000;
const dma_demo_buf_words: usize = 256;
const dma_demo_poll_limit: u32 = 100000;
const dma_demo_channel: u8 = 0;
const dma_demo_byte_sh: u5 = 8;

const k_ra8_dmac_width_word: u8 = 2;

const dma_demo_ok_msg = "dma: copied 1024B match=Y\r\n";
const dma_demo_bad_msg = "dma: copied 1024B match=N\r\n";

var src_state: [dma_demo_buf_words]u32 = @splat(0);
var dst_state: [dma_demo_buf_words]u32 = @splat(0);

fn panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = dma_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        panic_halt();
    }
}

fn fill_buffers() void {
    for (0..dma_demo_buf_words) |i| {
        const idx: u32 = @intCast(i);
        src_state[i] = idx ^ (idx >> dma_demo_byte_sh);
        dst_state[i] = 0;
    }
}

fn verify() bool {
    for (0..dma_demo_buf_words) |i| {
        if (dst_state[i] != src_state[i]) return false;
    }
    return true;
}

fn run_copy() Ra8Err {
    const cfg = hal.dmac.Config{
        .src = @intCast(@intFromPtr(&src_state[0])),
        .dst = @intCast(@intFromPtr(&dst_state[0])),
        .count = @intCast(dma_demo_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = hal.abi.ra8_dmac_start_block(dma_demo_channel, &cfg);
    if (err != k_ra8_ok) return err;

    err = hal.abi.ra8_dmac_software_trigger(dma_demo_channel);
    if (err != k_ra8_ok) {
        _ = hal.abi.ra8_dmac_stop(dma_demo_channel);
        return err;
    }

    err = hal.abi.ra8_dmac_wait_idle(dma_demo_channel, dma_demo_poll_limit);
    const stop_err = hal.abi.ra8_dmac_stop(dma_demo_channel);
    if (err != k_ra8_ok) return err;
    return stop_err;
}

pub fn main() noreturn {
    setup_or_halt();
    hal.isr.enableGlobals();

    while (true) {
        fill_buffers();
        const err = run_copy();
        const ok = err == k_ra8_ok and verify();
        if (ok) {
            _ = board.console.write(dma_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(dma_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(dma_demo_period_ms);
    }
}
