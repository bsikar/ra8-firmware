//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig firmware_report API provider.
//! Maintains one fixed-capacity report slot with non-repeating opaque generation
//! tokens, zero heap allocation, and thread-safe spinlock serialization.

const std = @import("std");
pub const provider = @import("provider.zig");
pub const ReportSummary = provider.ReportSummary;

pub const max_image_size: usize = 16 * 1024 * 1024;

pub const ReportStatus = enum(i32) {
    ok = 0,
    invalid_argument = 1,
    invalid_size = 2,
    capacity_unavailable = 3,
    internal = 4,
};

pub const ReportHandle = opaque {};

comptime {
    if (@sizeOf(ReportStatus) != 4) @compileError("ABI status width mismatch");
}

const Registry = struct {
    lock: std.atomic.Value(u8) = .init(0),
    generation: usize = 0,
    live: ?ReportSummary = null,

    fn acquire(self: *Registry) void {
        while (self.lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn release(self: *Registry) void {
        self.lock.store(0, .release);
    }
};

var registry: Registry = .{};

pub export fn firmware_report_create(
    data: ?[*]const u8,
    size: usize,
    out_handle: ?*?*ReportHandle,
) callconv(.c) ReportStatus {
    const slot = out_handle orelse return .invalid_argument;
    if (data == null and size != 0) return .invalid_argument;
    if (size > max_image_size) return .invalid_size;
    if (slot.* != null) return .invalid_argument;

    registry.acquire();
    defer registry.release();

    if (registry.live != null) return .capacity_unavailable;

    const next_gen, const overflow = @addWithOverflow(registry.generation, 1);
    if (overflow != 0) return .internal;

    const image: []const u8 = if (size == 0) &.{} else (data orelse return .invalid_argument)[0..size];
    registry.generation = next_gen;
    registry.live = provider.summarize(image);
    slot.* = @ptrFromInt(next_gen);
    return .ok;
}

pub export fn firmware_report_query(
    handle: ?*const ReportHandle,
    out_summary: ?*ReportSummary,
) callconv(.c) ReportStatus {
    const token = handle orelse return .invalid_argument;
    const dst = out_summary orelse return .invalid_argument;

    registry.acquire();
    defer registry.release();

    const summary = registry.live orelse return .invalid_argument;
    if (@intFromPtr(token) != registry.generation) return .invalid_argument;

    dst.* = summary;
    return .ok;
}

pub export fn firmware_report_release(
    in_out_handle: ?*?*ReportHandle,
) callconv(.c) ReportStatus {
    const slot = in_out_handle orelse return .invalid_argument;
    const token = slot.* orelse return .invalid_argument;

    registry.acquire();
    defer registry.release();

    if (registry.live == null) return .invalid_argument;
    if (@intFromPtr(token) != registry.generation) return .invalid_argument;

    registry.live = null;
    slot.* = null;
    return .ok;
}
