// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dma_memcopy_demo/src/main.c`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

const k_dma_demo_baud: u32 = 115200;
const k_dma_demo_period_ms: u32 = 1000;
const k_dma_demo_buf_words: usize = 256;
const k_dma_demo_poll_limit: u32 = 100000;
const k_dma_demo_channel: u8 = 0;
const k_dma_demo_byte_sh: u5 = 8;

const k_ra8_dmac_width_word: u8 = 2;

const k_dma_demo_ok_msg = "dma: copied 1024B match=Y\r\n";
const k_dma_demo_bad_msg = "dma: copied 1024B match=N\r\n";

var s_src: [k_dma_demo_buf_words]u32 = @splat(0);
var s_dst: [k_dma_demo_buf_words]u32 = @splat(0);

fn internal_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn internal_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = k_dma_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        internal_panic_halt();
    }
}

fn internal_fill_buffers() void {
    for (0..k_dma_demo_buf_words) |i| {
        const idx: u32 = @intCast(i);
        s_src[i] = idx ^ (idx >> k_dma_demo_byte_sh);
        s_dst[i] = 0;
    }
}

fn internal_verify() u8 {
    for (0..k_dma_demo_buf_words) |i| {
        if (s_dst[i] != s_src[i]) return 0;
    }
    return 1;
}

fn internal_run_copy() ra8_err_t {
    const cfg = hal.dmac.Config{
        .src = @intCast(@intFromPtr(&s_src[0])),
        .dst = @intCast(@intFromPtr(&s_dst[0])),
        .count = @intCast(k_dma_demo_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = hal.abi.ra8_dmac_start_block(k_dma_demo_channel, &cfg);
    if (err != k_ra8_ok) return err;

    err = hal.abi.ra8_dmac_software_trigger(k_dma_demo_channel);
    if (err != k_ra8_ok) {
        _ = hal.abi.ra8_dmac_stop(k_dma_demo_channel);
        return err;
    }

    err = hal.abi.ra8_dmac_wait_idle(k_dma_demo_channel, k_dma_demo_poll_limit);
    const stop_err = hal.abi.ra8_dmac_stop(k_dma_demo_channel);
    if (err != k_ra8_ok) return err;
    return stop_err;
}

pub fn main() noreturn {
    internal_setup_or_halt();
    hal.isr.enableGlobals();

    while (true) {
        internal_fill_buffers();
        const err = internal_run_copy();
        const ok: u8 = if (err == k_ra8_ok and internal_verify() != 0) 1 else 0;
        if (ok != 0) {
            _ = board.console.write(k_dma_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(k_dma_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(k_dma_demo_period_ms);
    }
}
