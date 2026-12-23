// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dma_coherency_hil/src/main.c`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
const k_ra8_err_hw_error: ra8_err_t = 0x0204;

const k_dma_coh_baud: u32 = 115200;
const k_dma_coh_buf_words: usize = 256;
const k_dma_coh_poll_limit: u32 = 100000;
const k_dma_coh_sentinel: u32 = 0xA5A5A5A5;
const k_dma_coh_channel: u8 = 0;
const k_dma_coh_byte_sh: u5 = 8;
const k_dma_coh_align: usize = 32;

const k_ra8_dmac0_base_addr: usize = 0x4000A000;
const k_ra8_dmac_channel_stride: usize = 0x40;
const k_ra8_dmac_width_word: u8 = 2;
const k_ra8_dmreq_swreq_mask: u8 = 0x1;
const k_ra8_dmsts_act_mask: u8 = 1 << 7;

const r_dmac_channel_regs_t = extern struct {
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

const k_dma_coh_pass_banner = "dma_coherency_hil: dma coherent PASS\r\n";
const k_dma_coh_fail_banner = "dma_coherency_hil: dma coherent FAIL\r\n";

var s_src: [k_dma_coh_buf_words]u32 align(k_dma_coh_align) = @splat(0);
var s_dst: [k_dma_coh_buf_words]u32 align(k_dma_coh_align) = @splat(0);

fn ra8_dmac(channel: u8) *volatile r_dmac_channel_regs_t {
    return @ptrFromInt(k_ra8_dmac0_base_addr + @as(usize, channel) * k_ra8_dmac_channel_stride);
}

fn internal_park() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn internal_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = k_dma_coh_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        internal_park();
    }
}

fn internal_fill_buffers() void {
    for (0..k_dma_coh_buf_words) |i| {
        const idx: u32 = @intCast(i);
        s_src[i] = idx ^ (idx >> k_dma_coh_byte_sh);
        s_dst[i] = k_dma_coh_sentinel;
    }
}

fn internal_verify() u8 {
    for (0..k_dma_coh_buf_words) |i| {
        if (s_dst[i] != s_src[i]) return 0;
    }
    return 1;
}

fn internal_run_copy() ra8_err_t {
    if (hal.sys.cache.ra8_cache_dcache_clean_by_addr(&s_src, @intCast(@sizeOf(@TypeOf(s_src)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }

    const cfg = hal.dmac.Config{
        .src = @intCast(@intFromPtr(&s_src[0])),
        .dst = @intCast(@intFromPtr(&s_dst[0])),
        .count = @intCast(k_dma_coh_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = hal.abi.ra8_dmac_start_block(k_dma_coh_channel, &cfg);
    if (err != k_ra8_ok) return err;

    const reg = ra8_dmac(k_dma_coh_channel);
    reg.DMREQ = k_ra8_dmreq_swreq_mask;

    var done = false;
    var i: u32 = 0;
    while (i < k_dma_coh_poll_limit) : (i += 1) {
        if ((reg.DMSTS & k_ra8_dmsts_act_mask) == 0) {
            done = true;
            break;
        }
    }
    err = hal.abi.ra8_dmac_stop(k_dma_coh_channel);
    if (!done) return k_ra8_err_hw_timeout;
    if (err != k_ra8_ok) return err;

    if (hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(&s_dst, @intCast(@sizeOf(@TypeOf(s_dst)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    return k_ra8_ok;
}

fn internal_report(ok: u8) void {
    if (ok != 0) {
        _ = board.console.write(k_dma_coh_pass_banner);
        _ = board.console.flush();
        core.log.emitInfo("dma_coherency_hil", "dma coherent PASS");
        _ = board.leds.toggle(board.leds.led1);
    } else {
        _ = board.console.write(k_dma_coh_fail_banner);
        _ = board.console.flush();
        core.log.emitInfo("dma_coherency_hil", "dma coherent FAIL");
        _ = board.leds.toggle(board.leds.led2);
    }
}

pub fn main() noreturn {
    internal_setup_or_halt();
    hal.isr.enableGlobals();

    internal_fill_buffers();
    const err = internal_run_copy();
    const ok: u8 = if (err == k_ra8_ok and internal_verify() != 0) 1 else 0;
    internal_report(ok);

    internal_park();
}
