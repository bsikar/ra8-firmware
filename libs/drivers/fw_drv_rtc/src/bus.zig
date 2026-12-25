//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap hardware bus and clock abstractions for `fw_drv_rtc`.
//! Supports both freestanding Cortex-M85 MMIO binding and host mock backends.

const std = @import("std");

pub const Error = error{
    BusFault,
    Timeout,
    InvalidArg,
    NotInitialized,
    RegisterProtected,
    OscillatorFault,
    RetentionLost,
    WakeDisabledInMode,
    OutOfRange,
    InvalidFormat,
};

/// Abstract 8/16/32-bit register bus backed by MMIO on target or mocks on host.
pub const RegBus = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read8: *const fn (ctx: *anyopaque, offset: usize) Error!u8,
        write8: *const fn (ctx: *anyopaque, offset: usize, value: u8) Error!void,
        read16: *const fn (ctx: *anyopaque, offset: usize) Error!u16,
        write16: *const fn (ctx: *anyopaque, offset: usize, value: u16) Error!void,
        read32: *const fn (ctx: *anyopaque, offset: usize) Error!u32,
        write32: *const fn (ctx: *anyopaque, offset: usize, value: u32) Error!void,
    };

    pub fn read8(self: RegBus, offset: usize) Error!u8 {
        return self.vtable.read8(self.ptr, offset);
    }

    pub fn write8(self: RegBus, offset: usize, value: u8) Error!void {
        return self.vtable.write8(self.ptr, offset, value);
    }

    pub fn read16(self: RegBus, offset: usize) Error!u16 {
        return self.vtable.read16(self.ptr, offset);
    }

    pub fn write16(self: RegBus, offset: usize, value: u16) Error!void {
        return self.vtable.write16(self.ptr, offset, value);
    }

    pub fn read32(self: RegBus, offset: usize) Error!u32 {
        return self.vtable.read32(self.ptr, offset);
    }

    pub fn write32(self: RegBus, offset: usize, value: u32) Error!void {
        return self.vtable.write32(self.ptr, offset, value);
    }
};

/// Monotonic millisecond clock and busy/sleep delay interface.
pub const Clock = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowMs: *const fn (ctx: *anyopaque) u64,
        delayMs: *const fn (ctx: *anyopaque, ms: u32) void,
    };

    pub fn nowMs(self: Clock) u64 {
        return self.vtable.nowMs(self.ptr);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ptr, ms);
    }
};

/// Direct volatile MMIO adapter for freestanding Cortex-M85 targets.
pub const MmioRegBus = struct {
    base_addr: usize,

    pub fn init(base_addr: usize) MmioRegBus {
        return .{ .base_addr = base_addr };
    }

    pub fn bus(self: *MmioRegBus) RegBus {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    const vtable: RegBus.VTable = .{
        .read8 = read8Impl,
        .write8 = write8Impl,
        .read16 = read16Impl,
        .write16 = write16Impl,
        .read32 = read32Impl,
        .write32 = write32Impl,
    };

    fn read8Impl(ctx: *anyopaque, offset: usize) Error!u8 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u8 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write8Impl(ctx: *anyopaque, offset: usize, value: u8) Error!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u8 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }

    fn read16Impl(ctx: *anyopaque, offset: usize) Error!u16 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u16 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write16Impl(ctx: *anyopaque, offset: usize, value: u16) Error!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u16 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }

    fn read32Impl(ctx: *anyopaque, offset: usize) Error!u32 {
        const self: *const MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *const volatile u32 = @ptrFromInt(self.base_addr + offset);
        return reg.*;
    }

    fn write32Impl(ctx: *anyopaque, offset: usize, value: u32) Error!void {
        const self: *MmioRegBus = @ptrCast(@alignCast(ctx));
        const reg: *volatile u32 = @ptrFromInt(self.base_addr + offset);
        reg.* = value;
    }
};

test "MmioRegBus reads and writes backed stack memory cleanly" {
    var backing: [16]u32 align(4) = @splat(0);
    var mmio = MmioRegBus.init(@intFromPtr(&backing));
    const b = mmio.bus();

    try b.write8(0, 0x5A);
    try b.write16(4, 0xBEEF);
    try b.write32(8, 0xCAFE_BABE);

    try std.testing.expectEqual(@as(u8, 0x5A), try b.read8(0));
    try std.testing.expectEqual(@as(u16, 0xBEEF), try b.read16(4));
    try std.testing.expectEqual(@as(u32, 0xCAFE_BABE), try b.read32(8));
}
