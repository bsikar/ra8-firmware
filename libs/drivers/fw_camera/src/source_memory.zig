//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-frame memory source backend: bounded metadata replay and a
//! byte-for-byte copy into caller-owned capture storage.

const std = @import("std");
pub const abi = @import("abi_types.zig");

const core = abi.core;
const err = abi.err;

/// `fw_camera_source_memory_state_t`: the borrowed fixed frame.
pub const State = extern struct {
    frame: core.Frame = .{},
};

comptime {
    std.debug.assert(@sizeOf(State) == @sizeOf(core.Frame));
    std.debug.assert(@offsetOf(State, "frame") == 0);
}

/// Source vtable row: report the fixed frame's native geometry.
fn getInfo(ctx: ?*anyopaque, out_info: ?*core.Info) callconv(.c) u16 {
    const raw = ctx orelse return err.null_ptr;
    const info = out_info orelse return err.null_ptr;
    const state: *const State = @ptrCast(@alignCast(raw));
    info.* = .{
        .frame_bytes_max = state.frame.bytes,
        .stride_bytes = state.frame.stride_bytes,
        .width = state.frame.width,
        .height = state.frame.height,
        .format = state.frame.format,
    };
    return err.ok;
}

/// Source vtable row: copy the fixed frame into the caller's capture buffer.
fn capture(ctx: ?*anyopaque, buffer: ?*const core.Buffer, out_frame: ?*core.Frame) callconv(.c) u16 {
    const raw = ctx orelse return err.null_ptr;
    const span = buffer orelse return err.null_ptr;
    const out = out_frame orelse return err.null_ptr;
    const state: *const State = @ptrCast(@alignCast(raw));
    if (!core.memoryCapacityFits(span.capacity, state.frame.bytes)) {
        return err.invalid_size;
    }
    const destination = span.data.?;
    const source_bytes = state.frame.data.?;
    @memcpy(destination[0..state.frame.bytes], source_bytes[0..state.frame.bytes]);
    out.* = state.frame;
    out.data = destination;
    return err.ok;
}

/// Source vtable row: forget the borrowed frame. This backend owns no
/// peripheral, so releasing it only drops the caller's frame view; the row
/// exists so every source answers `fw_camera_source_stop` the same way.
fn stop(ctx: ?*anyopaque) callconv(.c) u16 {
    const raw = ctx orelse return err.not_initialized;
    const state: *State = @ptrCast(@alignCast(raw));
    state.* = .{};
    return err.ok;
}

/// Fixed-frame source vtable.
pub const iface: abi.SourceIface = .{ .get_info = getInfo, .capture = capture, .stop = stop };

pub export fn fw_camera_source_memory_init(
    source: ?*abi.Source,
    state: ?*State,
    frame: ?*const core.Frame,
) callconv(.c) u16 {
    const handle = source orelse return err.null_ptr;
    const backend = state orelse return err.null_ptr;
    const fixed = frame orelse return err.null_ptr;
    const valid = abi.frameErr(core.validateFrame(fixed.*));
    if (valid != err.ok) {
        return valid;
    }
    backend.frame = fixed.*;
    handle.iface = &iface;
    handle.ctx = backend;
    return err.ok;
}

test "source_memory captures fixed frame and clears state on stop" {
    const testing = @import("std").testing;
    var src_bytes = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD };
    const fixed: core.Frame = .{
        .data = &src_bytes,
        .bytes = src_bytes.len,
        .stride_bytes = 0,
        .width = 4,
        .height = 4,
        .format = abi.format.jpeg,
    };
    var source: abi.Source = .{};
    var state: State = .{};
    try testing.expectEqual(err.null_ptr, fw_camera_source_memory_init(null, &state, &fixed));
    try testing.expectEqual(err.ok, fw_camera_source_memory_init(&source, &state, &fixed));

    var info: core.Info = .{};
    try testing.expectEqual(err.ok, source.iface.?.get_info.?(source.ctx, &info));
    try testing.expectEqual(@as(u16, 4), info.width);

    var dst: [4]u8 = @splat(0);
    const cap_buf: core.Buffer = .{ .data = &dst, .capacity = dst.len };
    var out_frame: core.Frame = .{};
    try testing.expectEqual(err.ok, source.iface.?.capture.?(source.ctx, &cap_buf, &out_frame));
    try testing.expectEqualSlices(u8, &src_bytes, &dst);

    var tiny: [2]u8 = @splat(0);
    const short_buf: core.Buffer = .{ .data = &tiny, .capacity = tiny.len };
    try testing.expectEqual(err.invalid_size, source.iface.?.capture.?(source.ctx, &short_buf, &out_frame));

    try testing.expectEqual(err.ok, source.iface.?.stop.?(source.ctx));
    try testing.expectEqual(@as(?[*]u8, null), state.frame.data);
}
