//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `cache` forwarding to `direct/cache.zig`.

const impl = @import("direct/cache.zig");

export fn ra8_cache_dcache_line_bytes() u32 {
    return impl.ra8_cache_dcache_line_bytes();
}

export fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_clean_by_addr(addr, size);
}

export fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_invalidate_by_addr(addr, size);
}

export fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
    return impl.ra8_cache_dcache_clean_invalidate_by_addr(addr, size);
}

export fn ra8_cache_dcache_invalidate_all() void {
    impl.ra8_cache_dcache_invalidate_all();
}

export fn ra8_cache_icache_invalidate_all() void {
    impl.ra8_cache_icache_invalidate_all();
}

export fn ra8_cache_icache_enable() void {
    impl.ra8_cache_icache_enable();
}

export fn ra8_cache_icache_disable() void {
    impl.ra8_cache_icache_disable();
}

export fn ra8_cache_dcache_enable() void {
    impl.ra8_cache_dcache_enable();
}

export fn ra8_cache_dcache_disable() void {
    impl.ra8_cache_dcache_disable();
}

export fn ra8_cache_enable() void {
    impl.ra8_cache_enable();
}
