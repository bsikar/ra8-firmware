// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dma_memcopy_demo/src/main.c`.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

const k_dma_demo_baud: u32 = 115200;
const k_dma_demo_period_ms: u32 = 1000;
const k_dma_demo_buf_words: usize = 256;
const k_dma_demo_poll_limit: u32 = 100000;
const k_dma_demo_channel: u8 = 0;
const k_dma_demo_byte_sh: u5 = 8;

const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_dmac_width_word: u8 = 2;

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
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_dmac_start_block(channel: u8, cfg: *const ra8_dmac_config_t) callconv(.c) ra8_err_t;
extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) ra8_err_t;
extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) ra8_err_t;
extern fn ra8_dmac_stop(channel: u8) callconv(.c) ra8_err_t;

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
    const cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_dma_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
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
    const cfg = ra8_dmac_config_t{
        .src = @intCast(@intFromPtr(&s_src[0])),
        .dst = @intCast(@intFromPtr(&s_dst[0])),
        .count = @intCast(k_dma_demo_buf_words),
        .block_count = 1,
        .width = k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var err = ra8_dmac_start_block(k_dma_demo_channel, &cfg);
    if (err != k_ra8_ok) return err;

    err = ra8_dmac_software_trigger(k_dma_demo_channel);
    if (err != k_ra8_ok) {
        _ = ra8_dmac_stop(k_dma_demo_channel);
        return err;
    }

    err = ra8_dmac_wait_idle(k_dma_demo_channel, k_dma_demo_poll_limit);
    const stop_err = ra8_dmac_stop(k_dma_demo_channel);
    if (err != k_ra8_ok) return err;
    return stop_err;
}

pub fn main() noreturn {
    internal_setup_or_halt();
    ra8_isr_globals_enable();

    while (true) {
        internal_fill_buffers();
        const err = internal_run_copy();
        const ok: u8 = if (err == k_ra8_ok and internal_verify() != 0) 1 else 0;
        if (ok != 0) {
            _ = ra8_board_uart_console_write(k_dma_demo_ok_msg.ptr, k_dma_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(k_dma_demo_bad_msg.ptr, k_dma_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        ra8_delay_ms(k_dma_demo_period_ms);
    }
}
