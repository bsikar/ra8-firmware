//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `cache` forwarding to `direct/cache.zig`.

const impl = @import("direct/cache.zig");

pub fn ra8_cache_dcache_line_bytes() u32 {
    return impl.ra8_cache_dcache_line_bytes();
}

pub fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_clean_by_addr(addr, size);
}

pub fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_invalidate_by_addr(addr, size);
}

pub fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_clean_invalidate_by_addr(addr, size);
}

pub fn ra8_cache_dcache_invalidate_all() void {
    impl.ra8_cache_dcache_invalidate_all();
}

pub fn ra8_cache_icache_invalidate_all() void {
    impl.ra8_cache_icache_invalidate_all();
}

pub fn ra8_cache_icache_enable() void {
    impl.ra8_cache_icache_enable();
}

pub fn ra8_cache_icache_disable() void {
    impl.ra8_cache_icache_disable();
}

pub fn ra8_cache_dcache_enable() void {
    impl.ra8_cache_dcache_enable();
}

pub fn ra8_cache_dcache_disable() void {
    impl.ra8_cache_dcache_disable();
}

pub fn ra8_cache_enable() void {
    impl.ra8_cache_enable();
}
