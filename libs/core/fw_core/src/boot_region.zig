//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig boot region zeroing unit (zero `export fn`, zero `extern fn`).

const region = @import("boot_region");

const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

pub fn zeroRegion(start: ?*anyopaque, end: ?*const anyopaque) u16 {
    const first = start orelse return err.null_ptr;
    const last = end orelse return err.null_ptr;
    const bytes = region.spanLength(@intFromPtr(first), @intFromPtr(last)) orelse return err.invalid_arg;
    const base: [*]u8 = @ptrCast(first);
    region.zero(base[0..bytes]);
    return err.ok;
}

pub fn zeroSdramBss() u16 {
    region.zero(region.sdramSection());
    return err.ok;
}
