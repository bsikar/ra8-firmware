//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 L1 cache brought up through the ra8_cache HAL.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;
const k_baud: u32 = 115_200;
const k_buf_bytes: usize = 4096;
const k_pat_mul: u32 = 31;
const k_pat_add: u32 = 7;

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
    if (hal.abi.ra8_cache_dcache_clean_invalidate_by_addr(&s_cache_hal_buf, k_buf_bytes) != core.err.ok) {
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
    const cfg: board.bringup.Cfg = .{ .console_baud = k_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == core.err.ok;
}

fn emit(line: []const u8) void {
    if (line.len == 0) return;
    _ = board.console.write(line);
    _ = board.console.flush();
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("CACHE_HAL", "==== cache_hal_enable_demo: L1 cache via ra8_cache HAL ====");

    if (!setup()) {
        core.log.emitInfo("CACHE_HAL", "setup FAILED (CGC / console) -- halting");
        emit("cache_hal_enable_demo: setup FAIL\r\n");
        wfiForever();
    }

    if (!testCacheableRw()) {
        core.log.emitInfo("CACHE_HAL", "cacheable-RW step FAILED");
        emit("cache_hal_enable_demo: cacheable-RW FAIL\r\n");
        wfiForever();
    }

    core.log.emitInfo("CACHE_HAL", "L1-cache-via-HAL PASS (cacheable RW round-trip)");
    emit("cache_hal_enable_demo: L1-cache-via-HAL PASS\r\n");
    wfiForever();
}
