//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 L1 cache brought up through the ra8_cache HAL.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;
const k_buf_bytes: usize = 4096;
const k_pat_mul: u32 = 31;
const k_pat_add: u32 = 7;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

extern fn ra8_log_init() void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_board_uart_console_flush() u32;
extern fn ra8_cache_dcache_clean_invalidate_by_addr(addr: *const anyopaque, size: u32) u16;

var s_cache_hal_buf: [k_buf_bytes]u8 align(32) = @splat(0);

fn wfiForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn testCacheableRw() bool {
    for (0..k_buf_bytes) |i| {
        const idx: u32 = @intCast(i);
        s_cache_hal_buf[i] = @truncate((idx * k_pat_mul) + k_pat_add);
    }
    if (ra8_cache_dcache_clean_invalidate_by_addr(&s_cache_hal_buf, k_buf_bytes) != k_ra8_ok) {
        return false;
    }
    for (0..k_buf_bytes) |i| {
        const idx: u32 = @intCast(i);
        const expected: u8 = @truncate((idx * k_pat_mul) + k_pat_add);
        if (s_cache_hal_buf[i] != expected) {
            return false;
        }
    }
    return true;
}

fn setup() bool {
    const cfg = BringupCfg{ .console_baud = k_baud };
    var out = BringupOut{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn emit(line: []const u8) void {
    if (line.len == 0) return;
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

pub export fn main() void {
    ra8_log_init();
    ra8_log_emit_info("CACHE_HAL", "==== cache_hal_enable_demo: L1 cache via ra8_cache HAL ====");

    if (!setup()) {
        ra8_log_emit_info("CACHE_HAL", "setup FAILED (CGC / console) -- halting");
        emit("cache_hal_enable_demo: setup FAIL\r\n");
        wfiForever();
    }

    if (!testCacheableRw()) {
        ra8_log_emit_info("CACHE_HAL", "cacheable-RW step FAILED");
        emit("cache_hal_enable_demo: cacheable-RW FAIL\r\n");
        wfiForever();
    }

    ra8_log_emit_info("CACHE_HAL", "L1-cache-via-HAL PASS (cacheable RW round-trip)");
    emit("cache_hal_enable_demo: L1-cache-via-HAL PASS\r\n");
    wfiForever();
}
