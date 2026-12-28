//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded image acquisition types shared between `firmware_pipeline_io` and CLI entry points.

pub const IoStatus = enum(u8) {
    ok = 0,
    failed = 2,
};

pub const SeekOrigin = enum(i32) {
    set = 0,
    cur = 1,
    end = 2,
};

pub const Image = struct {
    bytes: ?[*]u8 = null,
    size: usize = 0,
};

pub const IoOps = struct {
    context: ?*anyopaque = null,
    open: ?*const fn (?*anyopaque, []const u8) ?*anyopaque = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, i64, SeekOrigin) i32 = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque) i64 = null,
    allocate: ?*const fn (?*anyopaque, usize) ?*anyopaque = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, usize, ?*anyopaque) usize = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) i32 = null,
    release: ?*const fn (?*anyopaque, ?*anyopaque) void = null,
};
