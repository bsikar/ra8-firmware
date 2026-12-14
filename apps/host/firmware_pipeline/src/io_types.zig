//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded image acquisition types shared between `firmware_pipeline_io` and CLI entry points.

pub const firmware_pipeline_io_status_t = u8;
pub const k_firmware_pipeline_io_ok: firmware_pipeline_io_status_t = 0;
pub const k_firmware_pipeline_io_failed: firmware_pipeline_io_status_t = 2;

pub const firmware_pipeline_image_t = extern struct {
    bytes: ?[*]u8 = null,
    size: usize = 0,
};

pub const firmware_pipeline_io_ops_t = extern struct {
    context: ?*anyopaque = null,
    open: ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) ?*anyopaque = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, c_long, c_int) callconv(.c) c_int = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) c_long = null,
    allocate: ?*const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, usize, ?*anyopaque) callconv(.c) usize = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) c_int = null,
    release: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = null,
};
