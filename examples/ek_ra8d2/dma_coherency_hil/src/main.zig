// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! DMAC cache-coherency HIL gate for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const hw_error: Ra8Err = 0x0204;

const dma_coh_baud: u32 = 115200;
const dma_coh_buf_words: usize = 256;
const dma_coh_poll_limit: u32 = 100000;
const dma_coh_sentinel: u32 = 0xA5A5A5A5;
const dma_coh_channel: u8 = 0;
const dma_coh_byte_sh: u5 = 8;
const dma_coh_align: usize = 32;

const ra8_dmac_width_word: u8 = 2;

const dma_coh_pass_banner = "dma_coherency_hil: dma coherent PASS\r\n";
const dma_coh_fail_banner = "dma_coherency_hil: dma coherent FAIL\r\n";

var src_state: [dma_coh_buf_words]u32 align(dma_coh_align) = @splat(0);
var dst_state: [dma_coh_buf_words]u32 align(dma_coh_align) = @splat(0);

fn park() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = dma_coh_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        park();
    }
}

fn fill_buffers() void {
    for (0..dma_coh_buf_words) |i| {
        const idx: u32 = @intCast(i);
        src_state[i] = idx ^ (idx >> dma_coh_byte_sh);
        dst_state[i] = dma_coh_sentinel;
    }
}

fn verify() bool {
    for (0..dma_coh_buf_words) |i| {
        if (dst_state[i] != src_state[i]) return false;
    }
    return true;
}

fn run_copy() Ra8Err {
    if (hal.sys.cache.ra8_cache_dcache_clean_by_addr(&src_state, @intCast(@sizeOf(@TypeOf(src_state)))) != core.err.ok) {
        return hw_error;
    }

    const cfg = hal.dmac.Config{
        .src = @intCast(@intFromPtr(&src_state[0])),
        .dst = @intCast(@intFromPtr(&dst_state[0])),
        .count = @intCast(dma_coh_buf_words),
        .block_count = 1,
        .width = ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = hal.abi.ra8_dmac_start_block(dma_coh_channel, &cfg);
    if (err != core.err.ok) return err;

    err = hal.abi.ra8_dmac_software_trigger(dma_coh_channel);
    if (err != core.err.ok) {
        _ = hal.abi.ra8_dmac_stop(dma_coh_channel);
        return err;
    }

    const wait_err = hal.abi.ra8_dmac_wait_idle(dma_coh_channel, dma_coh_poll_limit);
    err = hal.abi.ra8_dmac_stop(dma_coh_channel);
    if (wait_err != core.err.ok) return wait_err;
    if (err != core.err.ok) return err;

    if (hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(&dst_state, @intCast(@sizeOf(@TypeOf(dst_state)))) != core.err.ok) {
        return hw_error;
    }
    return core.err.ok;
}

fn report(ok: bool) void {
    if (ok) {
        _ = board.console.write(dma_coh_pass_banner);
        _ = board.console.flush();
        core.log.emitInfo("dma_coherency_hil", "dma coherent PASS");
        _ = board.leds.toggle(board.leds.led1);
    } else {
        _ = board.console.write(dma_coh_fail_banner);
        _ = board.console.flush();
        core.log.emitInfo("dma_coherency_hil", "dma coherent FAIL");
        _ = board.leds.toggle(board.leds.led2);
    }
}

pub fn main() noreturn {
    setup_or_halt();
    hal.isr.enableGlobals();

    fill_buffers();
    const err = run_copy();
    const ok = err == core.err.ok and verify();
    report(ok);

    park();
}
