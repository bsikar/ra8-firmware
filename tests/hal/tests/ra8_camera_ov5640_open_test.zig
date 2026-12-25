//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `ra8_camera_ov5640_open` (`fw_camera_ov5640_open`):
//! verifies probe -> configure -> CEU bind ordering, fault short-circuiting,
//! and null-argument rejection.

const std = @import("std");
const open_mod = @import("ra8_camera_ov5640_open");

const Step = enum { probe, configure, init };
var g_calls: [8]Step = undefined;
var g_call_count: usize = 0;
var g_probe_rc: u16 = 0;
var g_cfg_rc: u16 = 0;
var g_init_rc: u16 = 0;
var g_mode_seen: u8 = 0xFF;

fn reset() void {
    g_call_count = 0;
    g_probe_rc = 0;
    g_cfg_rc = 0;
    g_init_rc = 0;
    g_mode_seen = 0xFF;
}

export fn fw_ov5640_probe(_: ?*anyopaque, out_id: ?*u16) callconv(.c) u16 {
    g_calls[g_call_count] = .probe;
    g_call_count += 1;
    if (out_id) |p| p.* = 0x5640;
    return g_probe_rc;
}

export fn fw_ov5640_configure(_: ?*anyopaque, mode: open_mod.Mode) callconv(.c) u16 {
    g_calls[g_call_count] = .configure;
    g_call_count += 1;
    g_mode_seen = mode;
    return g_cfg_rc;
}

export fn fw_camera_source_ceu_init(_: ?*open_mod.Source, _: ?*anyopaque, _: ?*const anyopaque) callconv(.c) u16 {
    g_calls[g_call_count] = .init;
    g_call_count += 1;
    return g_init_rc;
}

test "fw_camera_ov5640_open runs probe, configure, and CEU init in order" {
    reset();
    var source: open_mod.Source = .{};
    var state: [32]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [64]u8 = @splat(0);

    const rc = open_mod.fw_camera_ov5640_open(&source, &state, &sensor, 2, &cfg);
    try std.testing.expectEqual(open_mod.err.ok, rc);
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure, .init }, g_calls[0..g_call_count]);
    try std.testing.expectEqual(@as(u8, 2), g_mode_seen);
}

test "fw_camera_ov5640_open short-circuits on probe, configure, or init faults" {
    var source: open_mod.Source = .{};
    var state: [32]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [64]u8 = @splat(0);

    reset();
    g_probe_rc = 0x0201;
    try std.testing.expectEqual(@as(u16, 0x0201), open_mod.fw_camera_ov5640_open(&source, &state, &sensor, 1, &cfg));
    try std.testing.expectEqualSlices(Step, &.{.probe}, g_calls[0..g_call_count]);

    reset();
    g_cfg_rc = 0x0202;
    try std.testing.expectEqual(@as(u16, 0x0202), open_mod.fw_camera_ov5640_open(&source, &state, &sensor, 1, &cfg));
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure }, g_calls[0..g_call_count]);

    reset();
    g_init_rc = 0x0203;
    try std.testing.expectEqual(@as(u16, 0x0203), open_mod.fw_camera_ov5640_open(&source, &state, &sensor, 1, &cfg));
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure, .init }, g_calls[0..g_call_count]);
}

test "fw_camera_ov5640_open rejects any null pointer before touching hardware" {
    reset();
    var source: open_mod.Source = .{};
    var state: [32]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [64]u8 = @splat(0);

    try std.testing.expectEqual(open_mod.err.null_ptr, open_mod.fw_camera_ov5640_open(null, &state, &sensor, 0, &cfg));
    try std.testing.expectEqual(open_mod.err.null_ptr, open_mod.fw_camera_ov5640_open(&source, null, &sensor, 0, &cfg));
    try std.testing.expectEqual(open_mod.err.null_ptr, open_mod.fw_camera_ov5640_open(&source, &state, null, 0, &cfg));
    try std.testing.expectEqual(open_mod.err.null_ptr, open_mod.fw_camera_ov5640_open(&source, &state, &sensor, 0, null));
    try std.testing.expectEqual(@as(usize, 0), g_call_count);
}
