//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The Ring-3 CEU HAL seam: C mirrors of the register descriptor, the status
//! snapshot and the DMA address bundle from `ra8_ceu` types,
//! plus the six entry points the capture backend calls. Types only and no
//! exported symbols, so the backend that uses them stays one archive member.
//!
//! Every offset below was read off the C headers with `offsetof`, not inferred,
//! and is asserted at comptime on every target the archive is built for.

const common = @import("hal_common.zig");
const std = @import("std");

const ceu_regs_int = @import("internal/ceu_init_regs.zig");
const ceu_int = @import("internal/ceu.zig");

pub const EdgeInfo = ceu_regs_int.Edge;
pub const ByteSwap = ceu_regs_int.ByteSwap;
pub const Scale = ceu_regs_int.Scale;
pub const Config = ceu_regs_int.Config;
pub const Status = ceu_int.Status;
pub const Buffers = ceu_int.Buffers;

const ptr_bytes = @sizeOf(usize);

comptime {
    std.debug.assert(@sizeOf(EdgeInfo) == 4);
    std.debug.assert(@sizeOf(ByteSwap) == 3);
    std.debug.assert(@sizeOf(Scale) == 12);

    std.debug.assert(@offsetOf(Config, "width_px") == 0);
    std.debug.assert(@offsetOf(Config, "dst_stride") == 12);
    std.debug.assert(@offsetOf(Config, "frame_drop") == 14);
    std.debug.assert(@offsetOf(Config, "bytes_per_pixel") == 15);
    std.debug.assert(@offsetOf(Config, "interrupts") == 16);
    std.debug.assert(@offsetOf(Config, "capture_format") == 20);
    std.debug.assert(@offsetOf(Config, "capture_mode") == 21);
    std.debug.assert(@offsetOf(Config, "first_field") == 29);
    std.debug.assert(@offsetOf(Config, "edge") == 30);
    std.debug.assert(@offsetOf(Config, "byte_swap") == 34);
    std.debug.assert(@offsetOf(Config, "scale") == 38);
    std.debug.assert(@offsetOf(Config, "interlace") == 50);
    std.debug.assert(@offsetOf(Config, "low_pass_filter") == 53);
    std.debug.assert(@offsetOf(Config, "image_area_size") == 56);
    std.debug.assert(@sizeOf(Config) == 60);

    std.debug.assert(@offsetOf(Status, "events") == 0);
    std.debug.assert(@offsetOf(Status, "data_size") == 4);
    std.debug.assert(@offsetOf(Status, "capturing") == 8);
    std.debug.assert(@offsetOf(Status, "reset_in_flight") == 9);
    std.debug.assert(@offsetOf(Status, "active_plane") == 10);
    std.debug.assert(@offsetOf(Status, "top_field") == 11);
    std.debug.assert(@sizeOf(Status) == 12);

    std.debug.assert(@offsetOf(Buffers, "y_top") == 0);
    std.debug.assert(@offsetOf(Buffers, "bundle_size_bytes") == ptr_bytes * 8);
    std.debug.assert(@sizeOf(Buffers) == std.mem.alignForward(usize, (ptr_bytes * 8) + 4, ptr_bytes));
}

pub const Hooks = struct {
    init: ?*const fn (*const Config) u16 = null,
    deinit: ?*const fn () u16 = null,
    reset: ?*const fn () u16 = null,
    clear_status: ?*const fn (u32) u16 = null,
    status_snapshot: ?*const fn (*Status) u16 = null,
    capture_start_ex: ?*const fn (*const Buffers) u16 = null,
};

var hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    hooks = next;
}

/// Claim the CEU and program one capture descriptor: Closed to Idle.
pub inline fn ra8_ceu_init(_p0: *const Config) u16 {
    if (hooks.init) |cb| return cb(_p0);
    return @import("ceu.zig").ra8_ceu_init(_p0);
}

/// Release the CEU claim: Idle to Closed.
pub inline fn ra8_ceu_deinit() u16 {
    if (hooks.deinit) |cb| return cb();
    return @import("ceu.zig").ra8_ceu_deinit();
}

/// Software-reset an in-flight capture: Capturing to Idle.
pub inline fn ra8_ceu_reset() u16 {
    if (hooks.reset) |cb| return cb();
    return @import("ceu.zig").ra8_ceu_reset();
}

/// Clear the named CETCR event latches.
pub inline fn ra8_ceu_clear_status(_p0: u32) u16 {
    if (hooks.clear_status) |cb| return cb(_p0);
    return @import("ceu.zig").ra8_ceu_clear_status(_p0);
}

/// Copy the sticky CETCR latches into caller-owned storage.
pub inline fn ra8_ceu_status_snapshot(_p0: *Status) u16 {
    if (hooks.status_snapshot) |cb| return cb(_p0);
    return @import("ceu.zig").ra8_ceu_status_snapshot(_p0);
}

/// Program a capture buffer bundle and start one capture: Idle to Capturing.
pub inline fn ra8_ceu_capture_start_ex(_p0: *const Buffers) u16 {
    if (hooks.capture_start_ex) |cb| return cb(_p0);
    return @import("ceu.zig").ra8_ceu_capture_start_ex(_p0);
}
