//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig SysTick time interface type (zero `export fn`, zero `extern fn`).

pub const TimeInterface = extern struct {
    now_ms: *const fn (ctx: ?*anyopaque) callconv(.c) u32,
    delay_ms: *const fn (ctx: ?*anyopaque, ms: u32) callconv(.c) void,
    ctx: ?*anyopaque,
};
