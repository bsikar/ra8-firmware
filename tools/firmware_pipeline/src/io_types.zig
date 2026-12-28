//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded image acquisition types shared between `firmware_pipeline_io` and CLI entry points.

pub const IoStatus = u8;
pub const k_firmware_pipeline_io_ok: IoStatus = 0;
pub const k_firmware_pipeline_io_failed: IoStatus = 2;

pub const Image = struct {
    bytes: ?[*]u8 = null,
    size: usize = 0,
};

pub const IoOps = struct {
    context: ?*anyopaque = null,
    open: ?*const fn (?*anyopaque, []const u8) ?*anyopaque = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, i64, i32) i32 = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque) i64 = null,
    allocate: ?*const fn (?*anyopaque, usize) ?*anyopaque = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, usize, ?*anyopaque) usize = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) i32 = null,
    release: ?*const fn (?*anyopaque, ?*anyopaque) void = null,
};
