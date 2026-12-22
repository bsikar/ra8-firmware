//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! M85 L1 D-cache + I-cache + MPU self-test HIL application.
//! [Ring 1 / app] {World: NS}

const k_ra8_ok: u16 = 0;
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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: ?[*:0]const u8, msg: ?[*:0]const u8) callconv(.c) void;
inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, bytes: u32) callconv(.c) u16;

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
    if (ra8_cache_dcache_clean_invalidate_by_addr(&s_cache_mpu_buf, k_cache_mpu_buf_bytes) != k_ra8_ok) {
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
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_cache_mpu_baud };
    var out = Ra8BoardBringupOut{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn runSelftest() Result {
    if (!testCacheableRw()) return .fail_sram;
    if (!testMramConst()) return .fail_mram;
    if (!testDeviceMmio()) return .fail_mmio;
    return .pass;
}

fn emit(line: []const u8) void {
    if (line.len == 0) return;
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

pub fn main() void {
    ra8_log_init();
    ra8_log_emit_info("CACHE_MPU", "==== cache_mpu_hil: M85 L1 cache + MPU self-test ====");

    if (!setup()) {
        ra8_log_emit_info("CACHE_MPU", "setup FAILED (CGC / console) -- halting");
        emit(k_cache_mpu_fail_setup);
        wfiForever();
    }

    switch (runSelftest()) {
        .pass => {
            ra8_log_emit_info("CACHE_MPU", "cache+mpu PASS (cacheable RW + MRAM const + Device MMIO)");
            emit(k_cache_mpu_pass_banner);
        },
        .fail_sram => {
            ra8_log_emit_info("CACHE_MPU", "cacheable-SRAM step FAILED");
            emit(k_cache_mpu_fail_sram);
        },
        .fail_mram => {
            ra8_log_emit_info("CACHE_MPU", "MRAM-const step FAILED");
            emit(k_cache_mpu_fail_mram);
        },
        .fail_mmio => {
            ra8_log_emit_info("CACHE_MPU", "device-MMIO step FAILED");
            emit(k_cache_mpu_fail_mmio);
        },
    }

    wfiForever();
}
