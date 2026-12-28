//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_cache (RA8FW-612). Barriers are real on Arm targets
//! and no-ops on the host.

const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const cache = @import("../internal/cache.zig");

const tag = "ra8_cache";
const is_arm = builtin.cpu.arch.isArm();

const Hw = struct {
    pub const read32 = common.AbsMmio.read32;
    pub const write32 = common.AbsMmio.write32;
    pub fn dsb(_: Hw) void {
        if (comptime is_arm) asm volatile ("dsb 0xF" ::: .{ .memory = true });
    }
    pub fn isb(_: Hw) void {
        if (comptime is_arm) asm volatile ("isb 0xF" ::: .{ .memory = true });
    }
    pub const err = common.Log(tag).err;
};

fn range(addr: ?*const anyopaque, size: u32, reg: usize) u16 {
    return cache.maintainRange(Hw{}, @intFromPtr(addr), size, reg);
}

pub fn ra8_cache_dcache_line_bytes() u32 {
    return cache.lineBytes(Hw{});
}

pub fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return range(addr, size, cache.dccmvac);
}

pub fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return range(addr, size, cache.dcimvac);
}

pub fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return range(addr, size, cache.dccimvac);
}

pub fn ra8_cache_dcache_invalidate_all() void {
    cache.setwayAll(Hw{}, cache.dcisw);
}

pub fn ra8_cache_icache_invalidate_all() void {
    cache.icacheInvalidateAll(Hw{});
}

pub fn ra8_cache_icache_enable() void {
    cache.icacheEnable(Hw{});
}

pub fn ra8_cache_icache_disable() void {
    cache.icacheDisable(Hw{});
}

pub fn ra8_cache_dcache_enable() void {
    cache.dcacheEnable(Hw{});
}

pub fn ra8_cache_dcache_disable() void {
    cache.dcacheDisable(Hw{});
}

pub fn ra8_cache_enable() void {
    cache.icacheEnable(Hw{});
    cache.dcacheEnable(Hw{});
}
