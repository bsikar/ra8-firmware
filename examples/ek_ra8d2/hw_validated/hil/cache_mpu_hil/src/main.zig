//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! M85 L1 D-cache + I-cache + MPU self-test HIL application.
//! [Ring 1 / app] {World: NS}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const k_cache_mpu_baud: u32 = 115200;
const k_cache_mpu_buf_bytes: u32 = 4096;
const k_cache_mpu_sckdivcr_exp: u32 = 0x32233432;
const k_cache_mpu_mram_sum_exp: u32 = 0xAAAAAAAA;
const k_cache_mpu_pat_mul: u32 = 31;
const k_cache_mpu_pat_add: u32 = 7;
const k_ra8_sys_sckdivcr_addr: usize = 0x4001E020;

const Result = enum(u8) {
    pass = 0,
    fail_sram = 1,
    fail_mram = 2,
    fail_mmio = 3,
};

var s_cache_mpu_buf: [k_cache_mpu_buf_bytes]u8 align(32) = @splat(0);

const k_cache_mpu_mram_table = [4]u32{
    0x11111111,
    0x22222222,
    0x33333333,
    0x44444444,
};

const k_cache_mpu_pass_banner = "cache_mpu_hil: cache+mpu PASS\r\n";
const k_cache_mpu_fail_setup = "cache_mpu_hil: setup FAIL\r\n";
const k_cache_mpu_fail_sram = "cache_mpu_hil: cacheable-SRAM FAIL\r\n";
const k_cache_mpu_fail_mram = "cache_mpu_hil: MRAM-const FAIL\r\n";
const k_cache_mpu_fail_mmio = "cache_mpu_hil: device-MMIO FAIL\r\n";

fn wfiForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

export fn cache_mpu_mram_const_sum() callconv(.c) u32 {
    @setRuntimeSafety(false);
    const p: [*]const volatile u32 = &k_cache_mpu_mram_table;
    var sum: u32 = 0;
    for (0..k_cache_mpu_mram_table.len) |i| {
        sum +%= p[i];
    }
    return sum;
}

fn testCacheableRw() bool {
    for (0..k_cache_mpu_buf_bytes) |i| {
        s_cache_mpu_buf[i] = @truncate((@as(u32, @intCast(i)) *% k_cache_mpu_pat_mul) +% k_cache_mpu_pat_add);
    }
    if (hal.abi.ra8_cache_dcache_clean_invalidate_by_addr(&s_cache_mpu_buf, k_cache_mpu_buf_bytes) != core.err.ok) {
        return false;
    }
    for (0..k_cache_mpu_buf_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, @intCast(i)) *% k_cache_mpu_pat_mul) +% k_cache_mpu_pat_add);
        if (s_cache_mpu_buf[i] != expected) return false;
    }
    return true;
}

fn testMramConst() bool {
    const sum1 = @call(.never_inline, cache_mpu_mram_const_sum, .{});
    const sum2 = @call(.never_inline, cache_mpu_mram_const_sum, .{});
    return sum1 == k_cache_mpu_mram_sum_exp and sum1 == sum2;
}

fn testDeviceMmio() bool {
    const sckdivcr = @as(*const volatile u32, @ptrFromInt(k_ra8_sys_sckdivcr_addr)).*;
    return sckdivcr != 0 and sckdivcr == k_cache_mpu_sckdivcr_exp;
}

fn setup() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_cache_mpu_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == core.err.ok;
}

fn runSelftest() Result {
    if (!testCacheableRw()) return .fail_sram;
    if (!testMramConst()) return .fail_mram;
    if (!testDeviceMmio()) return .fail_mmio;
    return .pass;
}

fn emit(line: []const u8) void {
    if (line.len == 0) return;
    _ = board.console.write(line);
    _ = board.console.flush();
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("CACHE_MPU", "==== cache_mpu_hil: M85 L1 cache + MPU self-test ====");

    if (!setup()) {
        core.log.emitInfo("CACHE_MPU", "setup FAILED (CGC / console) -- halting");
        emit(k_cache_mpu_fail_setup);
        wfiForever();
    }

    switch (runSelftest()) {
        .pass => {
            core.log.emitInfo("CACHE_MPU", "cache+mpu PASS (cacheable RW + MRAM const + Device MMIO)");
            emit(k_cache_mpu_pass_banner);
        },
        .fail_sram => {
            core.log.emitInfo("CACHE_MPU", "cacheable-SRAM step FAILED");
            emit(k_cache_mpu_fail_sram);
        },
        .fail_mram => {
            core.log.emitInfo("CACHE_MPU", "MRAM-const step FAILED");
            emit(k_cache_mpu_fail_mram);
        },
        .fail_mmio => {
            core.log.emitInfo("CACHE_MPU", "device-MMIO step FAILED");
            emit(k_cache_mpu_fail_mmio);
        },
    }

    wfiForever();
}
