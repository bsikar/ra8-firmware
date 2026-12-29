//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dual_core (RA8FW-766); replaces ra8_dual_core. Logic
//! lives in internal/dual_core.zig. Host builds run on the off-target fake
//! registers and export ra8_dual_core_test_actcsr_key so the C suites can
//! inject a stuck ACT through the fake-MMIO wait seam. Freestanding builds
//! drive the CPU_CTRL block at 0x4000F000.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("hal_common.zig");
const cache = @import("internal/cache.zig");
const hw_cache = @import("hw_cache.zig");
const dc = @import("internal/dual_core.zig");

const tag = "ra8_dual_core";
const hosted = builtin.os.tag != .freestanding;
/// CPU1 is the Cortex-M33 (the C keyed this on RA8_BUILD_FOR_CPU1).
const is_cpu0 = !std.mem.eql(u8, builtin.cpu.model.name, "cortex_m33");

/// Dual-core control block base address and CPU1 register offsets
/// (HUM Ch 2.9.1, R01UH1065EJ).
const ctrl_base: usize = 0x4000F000;
const off_initvtor: usize = 0x044;
const off_waitcr: usize = 0x054;
const off_actcsr: usize = 0x064;
/// Armv8-M SCB D-Cache Clean by Set/Way (DCCSW) for CPU0 L1 D-Cache clean
/// before CPU1 release; CPU1's external S-Cache stays disabled out of reset
/// (HUM Ch 2.1.1, Ch 2.16.3.12).
const scb_dccsw: usize = 0xE000_EF6C;

var fake: dc.Fake = .{};

pub fn actcsrTestKey() *const volatile anyopaque {
    return &fake.actcsr;
}

const Hw = struct {
    pub fn cacheClean(_: Hw) void {
        if (comptime hosted or !common.on_arm_target) return;
        const ccr_val = @as(*volatile u32, @ptrFromInt(cache.ccr)).*;
        if ((ccr_val & cache.ccr_dc) != 0) {
            cache.setwayAll(hw_cache.Hw{}, scb_dccsw);
        }
    }
    pub fn dsb(_: Hw) void {
        if (comptime hosted) return;
        common.dsb();
    }
    pub fn actcsrRead(_: Hw) u16 {
        if (hosted) return fake.actcsr;
        return @as(*volatile u16, @ptrFromInt(ctrl_base + off_actcsr)).*;
    }
    pub fn actcsrWrite(_: Hw, value: u16) void {
        if (hosted) return fake.writeActcsr(value);
        @as(*volatile u16, @ptrFromInt(ctrl_base + off_actcsr)).* = value;
    }
    pub fn waitcrRead(_: Hw) u8 {
        if (hosted) return fake.waitcr;
        return @as(*volatile u8, @ptrFromInt(ctrl_base + off_waitcr)).*;
    }
    pub fn waitcrWrite(_: Hw, value: u8) void {
        if (hosted) return fake.writeWaitcr(value);
        @as(*volatile u8, @ptrFromInt(ctrl_base + off_waitcr)).* = value;
    }
    pub fn initvtorWrite(_: Hw, value: u32) void {
        if (hosted) {
            fake.initvtor = value;
            return;
        }
        @as(*volatile u32, @ptrFromInt(ctrl_base + off_initvtor)).* = value;
    }
    pub fn actPoll(_: Hw, iter: u32, cond: bool) bool {
        return common.waitEval(&fake.actcsr, iter, cond);
    }
    pub const logError = common.Log(tag).logError;
};

pub fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) u16 {
    return dc.release(Hw{}, is_cpu0, entry, sp);
}

pub fn ra8_cpu1_halt() u16 {
    return dc.halt(Hw{}, is_cpu0);
}

pub fn ra8_cpu1_is_running() bool {
    return dc.isRunning(Hw{});
}
