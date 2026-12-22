// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dma_coherency_hil/src/main.c`.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
const k_ra8_err_hw_error: ra8_err_t = 0x0204;

const k_dma_coh_baud: u32 = 115200;
const k_dma_coh_buf_words: usize = 256;
const k_dma_coh_poll_limit: u32 = 100000;
const k_dma_coh_sentinel: u32 = 0xA5A5A5A5;
const k_dma_coh_channel: u8 = 0;
const k_dma_coh_byte_sh: u5 = 8;
const k_dma_coh_align: usize = 32;

const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_dmac0_base_addr: usize = 0x4000A000;
const k_ra8_dmac_channel_stride: usize = 0x40;
const k_ra8_dmac_width_word: u8 = 2;
const k_ra8_dmreq_swreq_mask: u8 = 0x1;
const k_ra8_dmsts_act_mask: u8 = 1 << 7;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ra8_dmac_config_t = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: u8 = k_ra8_dmac_width_word,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: u8 = 0,
    block_count: u16 = 0,
    repeat_area: u8 = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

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

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_cache_dcache_clean_by_addr(addr: *const anyopaque, size: u32) callconv(.c) ra8_err_t;
extern fn ra8_cache_dcache_invalidate_by_addr(addr: *const anyopaque, size: u32) callconv(.c) ra8_err_t;
extern fn ra8_dmac_start_block(channel: u8, cfg: *const ra8_dmac_config_t) callconv(.c) ra8_err_t;
extern fn ra8_dmac_stop(channel: u8) callconv(.c) ra8_err_t;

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
    const cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_dma_coh_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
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
    if (ra8_cache_dcache_clean_by_addr(&s_src, @intCast(@sizeOf(@TypeOf(s_src)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }

    const cfg = ra8_dmac_config_t{
        .src = @intCast(@intFromPtr(&s_src[0])),
        .dst = @intCast(@intFromPtr(&s_dst[0])),
        .count = @intCast(k_dma_coh_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = ra8_dmac_start_block(k_dma_coh_channel, &cfg);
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
    err = ra8_dmac_stop(k_dma_coh_channel);
    if (!done) return k_ra8_err_hw_timeout;
    if (err != k_ra8_ok) return err;

    if (ra8_cache_dcache_invalidate_by_addr(&s_dst, @intCast(@sizeOf(@TypeOf(s_dst)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    return k_ra8_ok;
}

fn internal_report(ok: u8) void {
    if (ok != 0) {
        _ = ra8_board_uart_console_write(k_dma_coh_pass_banner.ptr, k_dma_coh_pass_banner.len);
        _ = ra8_board_uart_console_flush();
        ra8_log_emit_info("dma_coherency_hil", "dma coherent PASS");
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    } else {
        _ = ra8_board_uart_console_write(k_dma_coh_fail_banner.ptr, k_dma_coh_fail_banner.len);
        _ = ra8_board_uart_console_flush();
        ra8_log_emit_info("dma_coherency_hil", "dma coherent FAIL");
        _ = ra8_board_led_toggle(k_ra8_board_led2);
    }
}

pub fn main() noreturn {
    internal_setup_or_halt();
    ra8_isr_globals_enable();

    internal_fill_buffers();
    const err = internal_run_copy();
    const ok: u8 = if (err == k_ra8_ok and internal_verify() != 0) 1 else 0;
    internal_report(ok);

    internal_park();
}
