//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 open seam: pairs one sensor output mode with the CEU capture
//! configuration that must receive it and binds the CEU capture source
//! behind it. Enforces in code the bring-up order apps used to hand-roll
//! (probe -> configure -> CEU bind), so an out-of-order bring-up or a
//! mismatched hand-written descriptor can no longer reach a silent frame
//! timeout.

const hal_options = @import("ra8_hal_options");
const common = @import("hal_common.zig");
const abi = @import("camera_abi_types");

pub const err = abi.err;

/// Re-exported so one test binary sees the same types the archive compiled.
pub const Source = abi.Source;

/// `fw_ov5640_mode_t`: the sensor output mode's ABI width.
pub const Mode = u8;

/// Optional pure-Zig DI hooks for host tests verifying bring-up order and fault
/// short-circuiting without linker symbol interposition.
pub const Hooks = struct {
    probe: *const fn (dev: ?*anyopaque, out_id: ?*u16) u16,
    configure: *const fn (dev: ?*anyopaque, mode: Mode) u16,
    ceu_init: *const fn (source: ?*Source, state: ?*anyopaque, cfg: ?*const anyopaque) u16,
};

var s_hooks: ?Hooks = null;

pub fn setHooks(hooks: ?Hooks) void {
    s_hooks = hooks;
}

const has_fw_ov5640 = @hasDecl(hal_options, "has_fw_ov5640") and hal_options.has_fw_ov5640;

fn callProbe(dev: ?*anyopaque, out_id: ?*u16) u16 {
    if (s_hooks) |h| return h.probe(dev, out_id);
    if (comptime has_fw_ov5640) {
        return @import("fw_ov5640").abi.fw_ov5640_probe(dev, out_id);
    }
    return err.not_supported;
}

fn callConfigure(dev: ?*anyopaque, mode: Mode) u16 {
    if (s_hooks) |h| return h.configure(dev, mode);
    if (comptime has_fw_ov5640) {
        return @import("fw_ov5640").abi.fw_ov5640_configure(dev, mode);
    }
    return err.not_supported;
}

fn callCeuInit(source: ?*Source, state: ?*anyopaque, cfg: ?*const anyopaque) u16 {
    if (s_hooks) |h| return h.ceu_init(source, state, cfg);
    if (comptime has_fw_ov5640) {
        const target = @import("camera_source_ceu.zig").fw_camera_source_ceu_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return common.coerceRet(u16, target(common.coerceArg(P[0].?, source), common.coerceArg(P[1].?, state), common.coerceArg(P[2].?, cfg)));
    }
    return err.not_supported;
}

/// Probe the sensor, program one validated output mode, then bind the CEU
/// capture source behind it. The three stages run in that order and stop at
/// the first failure: a probe or configure fault leaves the CEU unclaimed.
/// The probe verifies the OV5640 chip ID itself, so callers no longer re-check
/// it or remap its failure.
///
/// The board-side parallel-pin routing (for example
/// `ra8_board_camera_route_parallel_pins()`) belongs after this call and
/// before the first capture: it follows the sensor configuration, and the
/// bound CEU stays idle until the first capture.
pub fn fw_camera_ov5640_open(
    source: ?*Source,
    state: ?*anyopaque,
    sensor: ?*anyopaque,
    mode: Mode,
    cfg: ?*const anyopaque,
) u16 {
    const handle = source orelse return err.null_ptr;
    const backend = state orelse return err.null_ptr;
    const dev = sensor orelse return err.null_ptr;
    const config = cfg orelse return err.null_ptr;

    var chip_id: u16 = 0;
    const probe_err = callProbe(dev, &chip_id);
    if (probe_err != err.ok) return probe_err;

    const configure_err = callConfigure(dev, mode);
    if (configure_err != err.ok) return configure_err;

    return callCeuInit(handle, backend, config);
}

test "open runs probe, configure, then CEU bind in order and passes arguments through" {
    reset();
    var handle: Source = .{};
    var state: [64]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [128]u8 = @splat(0);
    const rc = open_mod.fw_camera_ov5640_open(&handle, &state, &sensor, 1, &cfg);
    try std.testing.expectEqual(err.ok, rc);
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure, .init }, calls[0..call_count]);
    try std.testing.expectEqual(@as(u8, 1), configured_mode);
    try std.testing.expectEqual(@intFromPtr(&sensor), probe_dev);
    try std.testing.expectEqual(@intFromPtr(&state), init_state);
    try std.testing.expectEqual(@intFromPtr(&cfg), init_cfg);
}

const std = @import("std");
const open_mod = @This();

const Step = enum { probe, configure, init };
var calls: [8]Step = undefined;
var call_count: usize = 0;
var test_probe_err: u16 = 0;
var test_configure_err: u16 = 0;
var test_init_err: u16 = 0;
var configured_mode: u8 = 0xAA;
var probe_dev: usize = 0;
var init_state: usize = 0;
var init_cfg: usize = 0;

fn reset() void {
    call_count = 0;
    test_probe_err = 0;
    test_configure_err = 0;
    test_init_err = 0;
    configured_mode = 0xAA;
    probe_dev = 0;
    init_state = 0;
    init_cfg = 0;
    open_mod.setHooks(.{
        .probe = fakeProbe,
        .configure = fakeConfigure,
        .ceu_init = fakeCeuInit,
    });
}

fn log(step: Step) void {
    calls[call_count] = step;
    call_count += 1;
}

fn fakeProbe(dev: ?*anyopaque, out_id: ?*u16) u16 {
    log(.probe);
    probe_dev = @intFromPtr(dev);
    if (out_id) |id| id.* = 0x5640;
    return test_probe_err;
}

fn fakeConfigure(dev: ?*anyopaque, mode: open_mod.Mode) u16 {
    _ = dev;
    log(.configure);
    configured_mode = mode;
    return test_configure_err;
}

fn fakeCeuInit(source: ?*Source, state: ?*anyopaque, cfg: ?*const anyopaque) u16 {
    _ = source;
    log(.init);
    init_state = @intFromPtr(state);
    init_cfg = @intFromPtr(cfg);
    return test_init_err;
}

test "open forwards a probe fault and leaves the CEU unclaimed" {
    reset();
    test_probe_err = 0x2A0;
    var handle: Source = .{};
    var state: [64]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [128]u8 = @splat(0);
    const rc = open_mod.fw_camera_ov5640_open(&handle, &state, &sensor, 0, &cfg);
    try std.testing.expectEqual(@as(u16, 0x2A0), rc);
    try std.testing.expectEqualSlices(Step, &.{.probe}, calls[0..call_count]);
}

test "open forwards a configure fault and leaves the CEU unclaimed" {
    reset();
    test_configure_err = 0x2A1;
    var handle: Source = .{};
    var state: [64]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [128]u8 = @splat(0);
    const rc = open_mod.fw_camera_ov5640_open(&handle, &state, &sensor, 0, &cfg);
    try std.testing.expectEqual(@as(u16, 0x2A1), rc);
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure }, calls[0..call_count]);
}

test "open forwards a CEU bind fault after a full sensor bring-up" {
    reset();
    test_init_err = 0x2A2;
    var handle: Source = .{};
    var state: [64]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [128]u8 = @splat(0);
    const rc = open_mod.fw_camera_ov5640_open(&handle, &state, &sensor, 0, &cfg);
    try std.testing.expectEqual(@as(u16, 0x2A2), rc);
    try std.testing.expectEqualSlices(Step, &.{ .probe, .configure, .init }, calls[0..call_count]);
}

test "open rejects null arguments before any hardware call" {
    reset();
    var handle: Source = .{};
    var state: [64]u8 = @splat(0);
    var sensor: [16]u8 = @splat(0);
    var cfg: [128]u8 = @splat(0);
    const cases = [_]u16{
        open_mod.fw_camera_ov5640_open(null, &state, &sensor, 0, &cfg),
        open_mod.fw_camera_ov5640_open(&handle, null, &sensor, 0, &cfg),
        open_mod.fw_camera_ov5640_open(&handle, &state, null, 0, &cfg),
        open_mod.fw_camera_ov5640_open(&handle, &state, &sensor, 0, null),
    };
    for (cases) |rc| {
        try std.testing.expectEqual(err.null_ptr, rc);
    }
    try std.testing.expectEqual(@as(usize, 0), call_count);
}
