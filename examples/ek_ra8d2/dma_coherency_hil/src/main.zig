// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! DMAC cache-coherency HIL gate for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;
const k_ra8_err_hw_timeout: Ra8Err = 0x0203;
const k_ra8_err_hw_error: Ra8Err = 0x0204;

const dma_coh_baud: u32 = 115200;
const dma_coh_buf_words: usize = 256;
const dma_coh_poll_limit: u32 = 100000;
const dma_coh_sentinel: u32 = 0xA5A5A5A5;
const dma_coh_channel: u8 = 0;
const dma_coh_byte_sh: u5 = 8;
const dma_coh_align: usize = 32;

const k_ra8_dmac0_base_addr: usize = 0x4000A000;
const k_ra8_dmac_channel_stride: usize = 0x40;
const k_ra8_dmac_width_word: u8 = 2;
const k_ra8_dmreq_swreq_mask: u8 = 0x1;
const k_ra8_dmsts_act_mask: u8 = 1 << 7;

const RDmacChannelRegs = extern struct {
    DMSAR: u32,
    DMDAR: u32,
    DMCRA: u32,
    DMCRB: u32,
    DMTMD: u16,
    _r0: u8,
    DMINT: u8,
    DMAMD: u16,
    _r1: u16,
    DMOFR: u32,
    DMCNT: u8,
    DMREQ: u8,
    DMSTS: u8,
    _r2: u8,
    DMSRR: u32,
    DMDRR: u32,
    DMSBS: u32,
    DMDBS: u32,
    DMBWR: u8,
    _r3: u8,
    _r4: u16,
    _r5: [12]u8,
};

const dma_coh_pass_banner = "dma_coherency_hil: dma coherent PASS\r\n";
const dma_coh_fail_banner = "dma_coherency_hil: dma coherent FAIL\r\n";

var src_state: [dma_coh_buf_words]u32 align(dma_coh_align) = @splat(0);
var dst_state: [dma_coh_buf_words]u32 align(dma_coh_align) = @splat(0);

fn ra8_dmac(channel: u8) *volatile RDmacChannelRegs {
    return @ptrFromInt(k_ra8_dmac0_base_addr + @as(usize, channel) * k_ra8_dmac_channel_stride);
}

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
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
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
    if (hal.sys.cache.ra8_cache_dcache_clean_by_addr(&src_state, @intCast(@sizeOf(@TypeOf(src_state)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }

    const cfg = hal.dmac.Config{
        .src = @intCast(@intFromPtr(&src_state[0])),
        .dst = @intCast(@intFromPtr(&dst_state[0])),
        .count = @intCast(dma_coh_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = hal.abi.ra8_dmac_start_block(dma_coh_channel, &cfg);
    if (err != k_ra8_ok) return err;

    const reg = ra8_dmac(dma_coh_channel);
    reg.DMREQ = k_ra8_dmreq_swreq_mask;

    var done = false;
    var i: u32 = 0;
    while (i < dma_coh_poll_limit) : (i += 1) {
        if ((reg.DMSTS & k_ra8_dmsts_act_mask) == 0) {
            done = true;
            break;
        }
    }
    err = hal.abi.ra8_dmac_stop(dma_coh_channel);
    if (!done) return k_ra8_err_hw_timeout;
    if (err != k_ra8_ok) return err;

    if (hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(&dst_state, @intCast(@sizeOf(@TypeOf(dst_state)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    return k_ra8_ok;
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
    const ok = err == k_ra8_ok and verify();
    report(ok);

    park();
}
