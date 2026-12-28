//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig MMIO cache helpers shared by `cache.zig` and internal HAL callers.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const cache = @import("internal/cache.zig");

const tag = "ra8_cache";
const is_arm = builtin.cpu.arch.isArm();

pub const Hw = struct {
    pub fn read32(_: Hw, addr: usize) u32 {
        return @as(*volatile u32, @ptrFromInt(addr)).*;
    }
    pub fn write32(_: Hw, addr: usize, value: u32) void {
        @as(*volatile u32, @ptrFromInt(addr)).* = value;
    }
    pub fn dsb(_: Hw) void {
        if (comptime is_arm) asm volatile ("dsb 0xF" ::: .{ .memory = true });
    }
    pub fn isb(_: Hw) void {
        if (comptime is_arm) asm volatile ("isb 0xF" ::: .{ .memory = true });
    }
    pub fn err(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

pub fn dcacheLineBytes() u32 {
    return cache.lineBytes(Hw{});
}

pub fn dcacheCleanByAddr(addr: ?*const anyopaque, size: u32) u16 {
    return cache.maintainRange(Hw{}, @intFromPtr(addr), size, cache.dccmvac);
}

pub fn dcacheInvalidateByAddr(addr: ?*const anyopaque, size: u32) u16 {
    return cache.maintainRange(Hw{}, @intFromPtr(addr), size, cache.dcimvac);
}

pub fn dcacheCleanInvalidateByAddr(addr: ?*const anyopaque, size: u32) u16 {
    return cache.maintainRange(Hw{}, @intFromPtr(addr), size, cache.dccimvac);
}
