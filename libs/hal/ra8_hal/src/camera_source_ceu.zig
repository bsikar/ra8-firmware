//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CEU capture-source backend: the register, cache and delay work that acts on
//! the answers `src/internal/source_ceu.zig` computes. Binds the Ring-3 CEU HAL
//! as a `fw_camera_source_t` and DMA-writes into caller-owned storage.
//!
//! Two host suites reach the poll loop and the capture entry directly, so both
//! are exported under the internal CEU camera prefix and declared in
//! `fw_camera_source_ceu_private`; nothing else here is visible outside
//! the archive.

const common = @import("hal_common.zig");
const std = @import("std");
const abi = @import("camera_abi_types");
const ceu = @import("camera_ceu.zig");

pub const core = abi.core;
pub const err = abi.err;
pub const policy = @import("internal/camera_source_ceu.zig");

/// Re-exported so one test binary sees the same types the archive compiled.
pub const Buffer = core.Buffer;
pub const Frame = core.Frame;
pub const Info = core.Info;
pub const Source = abi.Source;
pub const Status = ceu.Status;
pub const CeuConfig = ceu.Config;
pub const CeuBuffers = ceu.Buffers;

/// `fw_camera_source_ceu_cfg_t`: the HAL descriptor plus the metadata and
/// poll bounds the backend enforces.
pub const Cfg = extern struct {
    ceu: ceu.Config = .{},
    output: core.Info = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

/// `fw_camera_source_ceu_state_t`: caller-owned backend state. Private after
/// init, except `last_events`, which the diagnostic accessor publishes.
pub const State = extern struct {
    info: core.Info = .{},
    capture_format: u8 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

comptime {
    std.debug.assert(@offsetOf(Cfg, "ceu") == 0);
    std.debug.assert(@offsetOf(Cfg, "output") == 60);
    std.debug.assert(@offsetOf(Cfg, "poll_interval_ms") == 76);
    std.debug.assert(@offsetOf(Cfg, "poll_attempts") == 80);
    std.debug.assert(@sizeOf(Cfg) == 84);

    std.debug.assert(@offsetOf(State, "info") == 0);
    std.debug.assert(@offsetOf(State, "capture_format") == 16);
    std.debug.assert(@offsetOf(State, "poll_interval_ms") == 20);
    std.debug.assert(@offsetOf(State, "poll_attempts") == 24);
    std.debug.assert(@offsetOf(State, "last_events") == 28);
    std.debug.assert(@offsetOf(State, "initialized") == 32);
    std.debug.assert(@sizeOf(State) == 36);
}

pub const Hooks = struct {
    ceu: ceu.Hooks = .{},
    dcache_clean_invalidate: ?*const fn (?*const anyopaque, u32) u16 = null,
    dcache_invalidate: ?*const fn (?*const anyopaque, u32) u16 = null,
    delay_ms: ?*const fn (u32) void = null,
};

var hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    hooks = next;
    ceu.setHooks(next.ceu);
}

inline fn ra8_cache_dcache_clean_invalidate_by_addr(_p0: ?*const anyopaque, _p1: u32) u16 {
    if (hooks.dcache_clean_invalidate) |cb| return cb(_p0, _p1);
    const target = @import("direct/cache.zig").ra8_cache_dcache_clean_invalidate_by_addr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_cache_dcache_invalidate_by_addr(_p0: ?*const anyopaque, _p1: u32) u16 {
    if (hooks.dcache_invalidate) |cb| return cb(_p0, _p1);
    const target = @import("direct/cache.zig").ra8_cache_dcache_invalidate_by_addr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_delay_ms(ms: u32) void {
    if (hooks.delay_ms) |cb| {
        cb(ms);
        return;
    }
    common.delayMs(ms);
}

/// `ra8_err_t` values only the CEU path produces.
const hw = struct {
    pub const timeout: u16 = 0x203;
    pub const error_: u16 = 0x204;
};

/// Abandon an in-flight capture and clear every latch, reporting the reset's
/// own failure in place of the fault it was clearing.
fn resetAndClear() u16 {
    const reset_err = ceu.ra8_ceu_reset();
    _ = ceu.ra8_ceu_clear_status(policy.events.mask_all);
    return reset_err;
}

/// Poll bounded CEU status until completion, a fatal fault, or expiry.
fn waitForFrame(state: *State, out_bytes: *u32) u16 {
    var attempt: u32 = 0;
    while (attempt < state.poll_attempts) : (attempt += 1) {
        var status: ceu.Status = .{};
        const snapshot_err = ceu.ra8_ceu_status_snapshot(&status);
        if (snapshot_err != err.ok) return snapshot_err;
        state.last_events |= status.events;
        if (policy.isFatal(status.events)) {
            _ = ceu.ra8_ceu_clear_status(status.events);
            const reset_err = resetAndClear();
            if (reset_err != err.ok) return reset_err;
            return hw.error_;
        }
        if (policy.isComplete(status.events)) {
            out_bytes.* = policy.frameBytes(
                state.info.frame_bytes_max,
                state.capture_format,
                status.data_size,
            );
            _ = ceu.ra8_ceu_clear_status(state.last_events);
            return err.ok;
        }
        ra8_delay_ms(state.poll_interval_ms);
    }
    const reset_err = resetAndClear();
    if (reset_err != err.ok) return reset_err;
    return hw.timeout;
}

/// Capture one frame into caller-owned storage: cache maintenance, arm, wait,
/// then publish a view of the bytes the peripheral actually wrote.
fn captureFrame(state: *State, buffer: *const core.Buffer, out_frame: *core.Frame) u16 {
    if (!state.initialized) return err.not_initialized;
    const data = buffer.data orelse return err.null_ptr;
    switch (policy.captureEntryFault(buffer.capacity, state.info.frame_bytes_max, @intFromPtr(data))) {
        .ok => {},
        .capacity_short => return err.invalid_size,
        .misaligned => return err.invalid_arg,
    }
    state.last_events = 0;
    const clean_err = ra8_cache_dcache_clean_invalidate_by_addr(data, state.info.frame_bytes_max);
    if (clean_err != err.ok) return clean_err;
    const buffers: ceu.Buffers = .{ .y_top = data };
    const arm_err = ceu.ra8_ceu_capture_start_ex(&buffers);
    if (arm_err != err.ok) return arm_err;
    var captured_bytes: u32 = 0;
    const wait_err = waitForFrame(state, &captured_bytes);
    if (wait_err != err.ok) return wait_err;
    switch (policy.capturedBytesFault(captured_bytes, buffer.capacity)) {
        .ok => {},
        .zero, .exceeds_capacity => return err.invalid_size,
    }
    const invalidate_err = ra8_cache_dcache_invalidate_by_addr(data, captured_bytes);
    if (invalidate_err != err.ok) return invalidate_err;
    out_frame.* = .{
        .data = data,
        .bytes = captured_bytes,
        .stride_bytes = state.info.stride_bytes,
        .width = state.info.width,
        .height = state.info.height,
        .format = state.info.format,
    };
    return err.ok;
}

/// Source vtable row: report the configured capture metadata.
fn getInfo(ctx: ?*anyopaque, out_info: ?*core.Info) u16 {
    const raw = ctx orelse return err.not_initialized;
    const info = out_info orelse return err.null_ptr;
    const state: *const State = @ptrCast(@alignCast(raw));
    if (!state.initialized) return err.not_initialized;
    info.* = state.info;
    return err.ok;
}

/// Source vtable row: capture one frame.
fn capture(ctx: ?*anyopaque, buffer: ?*const core.Buffer, out_frame: ?*core.Frame) u16 {
    const raw = ctx orelse return err.not_initialized;
    const span = buffer orelse return err.null_ptr;
    const out = out_frame orelse return err.null_ptr;
    const state: *State = @ptrCast(@alignCast(raw));
    return captureFrame(state, span, out);
}

/// Source vtable row: release the CEU claim taken at init and mark the backend
/// closed, so a later init starts from Closed exactly as a cold boot does.
/// State is cleared only once the HAL confirms the release, so a refused
/// deinit leaves a still-valid source rather than a handle pointing at a
/// peripheral nobody owns.
fn stop(ctx: ?*anyopaque) u16 {
    const raw = ctx orelse return err.not_initialized;
    const state: *State = @ptrCast(@alignCast(raw));
    if (!state.initialized) return err.not_initialized;
    const deinit_err = ceu.ra8_ceu_deinit();
    if (deinit_err != err.ok) return deinit_err;
    state.* = .{};
    return err.ok;
}

/// CEU source vtable.
pub const iface: abi.SourceIface = .{ .get_info = getInfo, .capture = capture, .stop = stop };

/// Configuration faults to `ra8_err_t`: every one of them is an invalid
/// argument, as the C reported them.
fn cfgErr(fault: policy.CfgFault) u16 {
    return switch (fault) {
        .ok => err.ok,
        else => err.invalid_arg,
    };
}

pub fn fw_camera_source_ceu_init(
    source: ?*abi.Source,
    state: ?*State,
    cfg: ?*const Cfg,
) u16 {
    const handle = source orelse return err.null_ptr;
    const backend = state orelse return err.null_ptr;
    const config = cfg orelse return err.null_ptr;
    handle.* = .{};
    backend.* = .{};
    const fault = cfgErr(policy.validateCfg(.{
        .frame_bytes_max = config.output.frame_bytes_max,
        .stride_bytes = config.output.stride_bytes,
        .width = config.output.width,
        .height = config.output.height,
        .output_format = config.output.format,
        .poll_interval_ms = config.poll_interval_ms,
        .poll_attempts = config.poll_attempts,
        .ceu_capture_format = config.ceu.capture_format,
        .image_area_size = config.ceu.image_area_size,
    }, core.format.jpeg));
    if (fault != err.ok) return fault;
    const init_err = ceu.ra8_ceu_init(&config.ceu);
    if (init_err != err.ok) return init_err;
    backend.* = .{
        .info = config.output,
        .capture_format = config.ceu.capture_format,
        .poll_interval_ms = config.poll_interval_ms,
        .poll_attempts = config.poll_attempts,
        .initialized = true,
    };
    handle.iface = &iface;
    handle.ctx = backend;
    return err.ok;
}

pub fn fw_camera_source_ceu_get_last_events(
    state: ?*const State,
    out_events: ?*u32,
) u16 {
    const backend = state orelse return err.null_ptr;
    const events = out_events orelse return err.null_ptr;
    if (!backend.initialized) {
        events.* = 0;
        return err.not_initialized;
    }
    events.* = backend.last_events;
    return err.ok;
}

/// White-box seam: the bounded completion poll, for the host suites that drive
/// it against the fake CEU register window. Declared in
/// `fw_camera_source_ceu_private`.
pub fn waitForFrameCeu(state: ?*State, out_bytes: ?*u32) u16 {
    const backend = state orelse return err.not_initialized;
    const bytes = out_bytes orelse return err.null_ptr;
    return waitForFrame(backend, bytes);
}

/// White-box seam: the capture entry, bypassing the facade's own guards.
/// Declared in `fw_camera_source_ceu_private`.
pub fn ra8_hal_cam_ceu_capture(
    state: ?*State,
    buffer: ?*const core.Buffer,
    out_frame: ?*core.Frame,
) u16 {
    return capture(state, buffer, out_frame);
}

test "frameBytes: fixed frame reports the configured bound, CDSSR ignored" {
    // MC/DC vector 1: outer condition false, so the latched 200 is not used.
    try std.testing.expectEqual(@as(u32, 128), policy.frameBytes(128, policy.capture_format.image_capture, 200));
}

const ceu_src = @This();

const hw_timeout: u16 = 0x203;
const hw_error: u16 = 0x204;
const hw_unmapped: u16 = 0x209;

/// Modelled CEU peripheral. One flat block of state, reset before each case.
const model = struct {
    var events_by_poll: [8]u32 = @splat(0);
    var data_size: u32 = 0;
    var polls: u32 = 0;
    var status_err: u16 = 0;
    var reset_err: u16 = 0;
    var init_err: u16 = 0;
    var deinit_err: u16 = 0;
    var arm_err: u16 = 0;
    var clean_err: u16 = 0;
    var invalidate_err: u16 = 0;
    var cleared: u32 = 0;
    var resets: u32 = 0;
    var arms: u32 = 0;
    var delays: u32 = 0;
    var armed_address: usize = 0;

    fn reset() void {
        ceu_src.setHooks(.{
            .ceu = .{
                .init = &mockCeuInit,
                .deinit = &mockCeuDeinit,
                .reset = &mockCeuReset,
                .clear_status = &mockCeuClearStatus,
                .status_snapshot = &mockCeuStatusSnapshot,
                .capture_start_ex = &mockCeuCaptureStartEx,
            },
            .dcache_clean_invalidate = &mockCleanInvalidate,
            .dcache_invalidate = &mockInvalidate,
            .delay_ms = &mockDelayMs,
        });
        events_by_poll = @splat(0);
        data_size = 0;
        polls = 0;
        status_err = 0;
        reset_err = 0;
        init_err = 0;
        deinit_err = 0;
        arm_err = 0;
        clean_err = 0;
        invalidate_err = 0;
        cleared = 0;
        resets = 0;
        arms = 0;
        delays = 0;
        armed_address = 0;
    }

    /// Every poll observes the same event bits unless a case staged a sequence.
    fn stage(events: u32) void {
        events_by_poll = @splat(events);
    }
};

fn mockCeuStatusSnapshot(out_status: *ceu_src.Status) u16 {
    if (model.status_err != 0) return model.status_err;
    const index = @min(model.polls, model.events_by_poll.len - 1);
    out_status.* = .{ .events = model.events_by_poll[index], .data_size = model.data_size };
    model.polls += 1;
    return err.ok;
}

fn mockCeuClearStatus(event_bits: u32) u16 {
    model.cleared |= event_bits;
    return err.ok;
}

fn mockCeuReset() u16 {
    model.resets += 1;
    return model.reset_err;
}

fn mockCeuInit(cfg: *const ceu_src.CeuConfig) u16 {
    _ = cfg;
    return model.init_err;
}

fn mockCeuDeinit() u16 {
    return model.deinit_err;
}

fn mockCeuCaptureStartEx(buffers: *const ceu_src.CeuBuffers) u16 {
    model.arms += 1;
    model.armed_address = @intFromPtr(buffers.y_top orelse return err.null_ptr);
    return model.arm_err;
}

fn mockCleanInvalidate(addr: ?*const anyopaque, size: u32) u16 {
    _ = addr;
    _ = size;
    return model.clean_err;
}

fn mockInvalidate(addr: ?*const anyopaque, size: u32) u16 {
    _ = addr;
    _ = size;
    return model.invalidate_err;
}

fn mockDelayMs(ms: u32) void {
    _ = ms;
    model.delays += 1;
}

/// Bare backend state with no CEU claim behind it, the shape the poll-loop
/// cases drive.
fn bareState(frame_bytes: u32, capture_format: u8, attempts: u32) ceu_src.State {
    return .{
        .info = .{ .frame_bytes_max = frame_bytes, .stride_bytes = 32, .width = 16, .height = 16, .format = 1 },
        .capture_format = capture_format,
        .poll_interval_ms = 1,
        .poll_attempts = attempts,
        .initialized = true,
    };
}

/// An accepted UYVY configuration; each case mutates the one field it is about.
fn acceptedCfg() ceu_src.Cfg {
    return .{
        .ceu = .{ .capture_format = policy.capture_format.image_capture },
        .output = .{ .frame_bytes_max = 512, .stride_bytes = 32, .width = 16, .height = 16, .format = 1 },
        .poll_interval_ms = 1,
        .poll_attempts = 4,
    };
}

var capture_storage: [1024]u8 align(8) = undefined;

test "frameBytes: data-enable reports CDSSR when the peripheral latched one" {
    // MC/DC vector 2: outer true, inner true. Flips the outcome against
    // vector 1 by varying the capture format only.
    try std.testing.expectEqual(@as(u32, 200), policy.frameBytes(128, policy.capture_format.data_enable, 200));
}

test "frameBytes: data-enable with CDSSR zero falls back to the bound" {
    // MC/DC vector 3: outer true, inner false. Flips the outcome against
    // vector 2 by varying CDSSR only.
    try std.testing.expectEqual(@as(u32, 128), policy.frameBytes(128, policy.capture_format.data_enable, 0));
}

test "event classification: faults are fatal, sync traffic and completion are not" {
    try std.testing.expect(policy.isFatal(policy.events.igrw));
    try std.testing.expect(policy.isFatal(policy.events.cram_overflow));
    try std.testing.expect(policy.isFatal(policy.events.vd_error));
    try std.testing.expect(policy.isFatal(policy.events.firewall));
    try std.testing.expect(!policy.isFatal(policy.events.hd | policy.events.vd));
    try std.testing.expect(!policy.isFatal(policy.events.cpe));
    try std.testing.expect(policy.isComplete(policy.events.cpe | policy.events.hd));
    try std.testing.expect(!policy.isComplete(policy.events.hd));
}

test "wait: a completed frame reports its bytes and clears what it observed" {
    model.reset();
    model.stage(policy.events.cpe);
    model.data_size = 64;
    var state = bareState(128, policy.capture_format.image_capture, 4);
    var bytes: u32 = 0;
    try std.testing.expectEqual(err.ok, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 128), bytes);
    try std.testing.expectEqual(policy.events.cpe, state.last_events);
    try std.testing.expectEqual(policy.events.cpe, model.cleared);
    try std.testing.expectEqual(@as(u32, 0), model.resets);
}

test "wait: a fatal fault abandons the frame even alongside completion" {
    // The HUM-documented rare case: CPE asserted despite an invalid vertical
    // blanking interval. Both bits stay readable in diagnostic state.
    model.reset();
    const observed = policy.events.vd_error | policy.events.cpe;
    model.stage(observed);
    var state = bareState(128, policy.capture_format.data_enable, 1);
    var bytes: u32 = 0;
    try std.testing.expectEqual(hw_error, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 0), bytes);
    try std.testing.expectEqual(observed, state.last_events);
    try std.testing.expectEqual(@as(u32, 1), model.resets);
}

test "wait: sync traffic alone never terminates the bounded poll" {
    model.reset();
    const sync = policy.events.hd | policy.events.vd;
    model.stage(sync);
    var state = bareState(128, policy.capture_format.image_capture, 3);
    var bytes: u32 = 0;
    try std.testing.expectEqual(hw_timeout, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(sync, state.last_events);
    try std.testing.expectEqual(@as(u32, 3), model.delays);
    try std.testing.expectEqual(@as(u32, 1), model.resets);
}

test "wait: completion on a later poll still reports the frame" {
    model.reset();
    model.events_by_poll = .{ policy.events.hd, policy.events.hd, policy.events.cpe } ++ @as([5]u32, @splat(0));
    var state = bareState(256, policy.capture_format.image_capture, 8);
    var bytes: u32 = 0;
    try std.testing.expectEqual(err.ok, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 256), bytes);
    try std.testing.expectEqual(policy.events.hd | policy.events.cpe, state.last_events);
}

test "wait: a failed status read is forwarded before any event is recorded" {
    model.reset();
    model.status_err = hw_unmapped;
    var state = bareState(128, policy.capture_format.image_capture, 4);
    var bytes: u32 = 0;
    try std.testing.expectEqual(hw_unmapped, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 0), state.last_events);
    try std.testing.expectEqual(@as(u32, 0), model.resets);
}

test "wait: a failed software reset is reported in place of the fault it cleared" {
    model.reset();
    model.stage(policy.events.firewall);
    model.reset_err = hw_unmapped;
    var state = bareState(128, policy.capture_format.image_capture, 2);
    var bytes: u32 = 0;
    try std.testing.expectEqual(hw_unmapped, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(policy.events.firewall, state.last_events);
}

test "wait: a failed software reset substitutes on the expiry leg too" {
    model.reset();
    model.reset_err = hw_unmapped;
    var state = bareState(128, policy.capture_format.image_capture, 1);
    var bytes: u32 = 0;
    try std.testing.expectEqual(hw_unmapped, ceu_src.waitForFrameCeu(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 0), state.last_events);
}

test "capture: a completed capture publishes a frame aliasing the caller's buffer" {
    model.reset();
    model.stage(policy.events.cpe);
    var state = bareState(128, policy.capture_format.image_capture, 4);
    const buffer: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 512 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(err.ok, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));
    try std.testing.expectEqual(@intFromPtr(&capture_storage), @intFromPtr(frame.data.?));
    try std.testing.expectEqual(@as(u32, 128), frame.bytes);
    try std.testing.expectEqual(@as(u32, 32), frame.stride_bytes);
    try std.testing.expectEqual(@as(u16, 16), frame.width);
    try std.testing.expectEqual(@as(u16, 16), frame.height);
    try std.testing.expectEqual(@as(u8, 1), frame.format);
    try std.testing.expectEqual(@intFromPtr(&capture_storage), model.armed_address);
}

test "capture: a capture that produced nothing cannot be published" {
    // MC/DC vector 1 of the published-byte-count guard: zero bytes.
    model.reset();
    model.stage(policy.events.cpe);
    var state = bareState(0, policy.capture_format.image_capture, 4);
    const buffer: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 512 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(err.invalid_size, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));
    try std.testing.expect(frame.data == null);
}

test "capture: a data-enable capture larger than the storage is refused" {
    // MC/DC vector 2 of the same guard: over capacity, staged through CDSSR.
    model.reset();
    model.stage(policy.events.cpe);
    model.data_size = 4096;
    var state = bareState(128, policy.capture_format.data_enable, 4);
    const buffer: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 512 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(err.invalid_size, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));
    try std.testing.expect(frame.data == null);
}

test "capture: entry guards reject short storage and a misaligned address" {
    try std.testing.expectEqual(policy.EntryFault.capacity_short, policy.captureEntryFault(64, 128, 0x68000040));
    try std.testing.expectEqual(policy.EntryFault.misaligned, policy.captureEntryFault(256, 128, 0x68000041));
    try std.testing.expectEqual(policy.EntryFault.ok, policy.captureEntryFault(256, 128, 0x68000040));

    model.reset();
    var state = bareState(128, policy.capture_format.image_capture, 4);
    const short: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 64 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(err.invalid_size, ceu_src.ra8_hal_cam_ceu_capture(&state, &short, &frame));
    const misaligned: ceu_src.Buffer = .{ .data = @ptrCast(capture_storage[1..]), .capacity = 512 };
    try std.testing.expectEqual(err.invalid_arg, ceu_src.ra8_hal_cam_ceu_capture(&state, &misaligned, &frame));
    try std.testing.expectEqual(@as(u32, 0), model.arms);
}

test "capture: cache and arming failures are forwarded untouched" {
    model.reset();
    model.clean_err = hw_unmapped;
    var state = bareState(128, policy.capture_format.image_capture, 4);
    const buffer: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 512 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(hw_unmapped, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, 0), model.arms);

    model.reset();
    model.arm_err = hw_error;
    try std.testing.expectEqual(hw_error, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));

    model.reset();
    model.stage(policy.events.cpe);
    model.invalidate_err = hw_unmapped;
    try std.testing.expectEqual(hw_unmapped, ceu_src.ra8_hal_cam_ceu_capture(&state, &buffer, &frame));
}

test "capture: an uninitialized or absent backend is not initialized" {
    model.reset();
    var closed: ceu_src.State = .{};
    const buffer: ceu_src.Buffer = .{ .data = &capture_storage, .capacity = 512 };
    var frame: ceu_src.Frame = .{};
    try std.testing.expectEqual(err.not_initialized, ceu_src.ra8_hal_cam_ceu_capture(&closed, &buffer, &frame));
    try std.testing.expectEqual(err.not_initialized, ceu_src.ra8_hal_cam_ceu_capture(null, &buffer, &frame));
    try std.testing.expectEqual(err.null_ptr, ceu_src.ra8_hal_cam_ceu_capture(&closed, null, &frame));
}

test "validateCfg: every bound rejection in the order the backend applies them" {
    const jpeg = ceu_src.core.format.jpeg;
    var view: policy.CfgView = .{
        .frame_bytes_max = 512,
        .stride_bytes = 32,
        .width = 16,
        .height = 16,
        .output_format = 1,
        .poll_interval_ms = 1,
        .poll_attempts = 4,
        .ceu_capture_format = policy.capture_format.image_capture,
        .image_area_size = 0,
    };
    try std.testing.expectEqual(policy.CfgFault.ok, policy.validateCfg(view, jpeg));

    view.frame_bytes_max = 0;
    try std.testing.expectEqual(policy.CfgFault.zero_frame_bytes, policy.validateCfg(view, jpeg));
    view.frame_bytes_max = 512;
    view.width = 0;
    try std.testing.expectEqual(policy.CfgFault.zero_width, policy.validateCfg(view, jpeg));
    view.width = 16;
    view.height = 0;
    try std.testing.expectEqual(policy.CfgFault.zero_height, policy.validateCfg(view, jpeg));
    view.height = 16;
    view.poll_interval_ms = 0;
    try std.testing.expectEqual(policy.CfgFault.zero_poll_interval, policy.validateCfg(view, jpeg));
    view.poll_interval_ms = 1;
    view.poll_attempts = 0;
    try std.testing.expectEqual(policy.CfgFault.zero_poll_attempts, policy.validateCfg(view, jpeg));
}

test "validateCfg: both halves of the format pairing and the JPEG-only rules" {
    const jpeg = ceu_src.core.format.jpeg;
    var view: policy.CfgView = .{
        .frame_bytes_max = 512,
        .stride_bytes = 0,
        .width = 16,
        .height = 16,
        .output_format = jpeg,
        .poll_interval_ms = 1,
        .poll_attempts = 4,
        .ceu_capture_format = policy.capture_format.data_enable,
        .image_area_size = 512,
    };
    // Both conditions agree: data-enable framing with a JPEG consumer.
    try std.testing.expectEqual(policy.CfgFault.ok, policy.validateCfg(view, jpeg));
    // MC/DC vector 2: JPEG output without data-enable framing.
    view.ceu_capture_format = policy.capture_format.image_capture;
    try std.testing.expectEqual(policy.CfgFault.format_pairing, policy.validateCfg(view, jpeg));
    // MC/DC vector 3: data-enable framing with a raw output format.
    view.ceu_capture_format = policy.capture_format.data_enable;
    view.output_format = 1;
    try std.testing.expectEqual(policy.CfgFault.format_pairing, policy.validateCfg(view, jpeg));
    // JPEG-only: a row stride is meaningless for a compressed frame.
    view.output_format = jpeg;
    view.stride_bytes = 32;
    try std.testing.expectEqual(policy.CfgFault.jpeg_stride_set, policy.validateCfg(view, jpeg));
    // JPEG-only: the firewall window must match the declared capacity.
    view.stride_bytes = 0;
    view.image_area_size = 256;
    try std.testing.expectEqual(policy.CfgFault.jpeg_area_mismatch, policy.validateCfg(view, jpeg));
}

test "init: null guards, then a rejected configuration leaves nothing bound" {
    model.reset();
    var handle: ceu_src.Source = .{};
    var state: ceu_src.State = .{};
    var cfg = acceptedCfg();
    try std.testing.expectEqual(err.null_ptr, ceu_src.fw_camera_source_ceu_init(null, &state, &cfg));
    try std.testing.expectEqual(err.null_ptr, ceu_src.fw_camera_source_ceu_init(&handle, null, &cfg));
    try std.testing.expectEqual(err.null_ptr, ceu_src.fw_camera_source_ceu_init(&handle, &state, null));

    cfg.poll_attempts = 0;
    try std.testing.expectEqual(err.invalid_arg, ceu_src.fw_camera_source_ceu_init(&handle, &state, &cfg));
    try std.testing.expect(handle.iface == null);
    try std.testing.expect(!state.initialized);
}

test "init: a refused CEU claim binds nothing, an accepted one binds the vtable" {
    model.reset();
    model.init_err = hw_error;
    var handle: ceu_src.Source = .{};
    var state: ceu_src.State = .{};
    const cfg = acceptedCfg();
    try std.testing.expectEqual(hw_error, ceu_src.fw_camera_source_ceu_init(&handle, &state, &cfg));
    try std.testing.expect(handle.iface == null);
    try std.testing.expect(!state.initialized);

    model.init_err = 0;
    try std.testing.expectEqual(err.ok, ceu_src.fw_camera_source_ceu_init(&handle, &state, &cfg));
    try std.testing.expect(handle.iface == &ceu_src.iface);
    try std.testing.expectEqual(@intFromPtr(&state), @intFromPtr(handle.ctx.?));
    try std.testing.expect(state.initialized);
    try std.testing.expectEqual(@as(u32, 512), state.info.frame_bytes_max);
    try std.testing.expectEqual(policy.capture_format.image_capture, state.capture_format);
}

test "get_last_events: guards, the unbound zero, and the retained snapshot" {
    model.reset();
    var events: u32 = 0xFFFF;
    var state: ceu_src.State = .{};
    try std.testing.expectEqual(err.null_ptr, ceu_src.fw_camera_source_ceu_get_last_events(null, &events));
    try std.testing.expectEqual(err.null_ptr, ceu_src.fw_camera_source_ceu_get_last_events(&state, null));
    try std.testing.expectEqual(err.not_initialized, ceu_src.fw_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);

    state = bareState(128, policy.capture_format.image_capture, 4);
    state.last_events = policy.events.cpe | policy.events.hd;
    try std.testing.expectEqual(err.ok, ceu_src.fw_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(policy.events.cpe | policy.events.hd, events);
}

test "vtable: get_info copies metadata and refuses an unbound backend" {
    model.reset();
    var state = bareState(128, policy.capture_format.image_capture, 4);
    var info: ceu_src.Info = .{};
    const get_info = ceu_src.iface.get_info.?;
    try std.testing.expectEqual(err.ok, get_info(&state, &info));
    try std.testing.expectEqual(@as(u32, 128), info.frame_bytes_max);
    try std.testing.expectEqual(@as(u16, 16), info.width);
    try std.testing.expectEqual(err.not_initialized, get_info(null, &info));
    try std.testing.expectEqual(err.null_ptr, get_info(&state, null));

    var closed: ceu_src.State = .{};
    try std.testing.expectEqual(err.not_initialized, get_info(&closed, &info));
}

test "vtable: stop releases the claim, and a refused deinit leaves state valid" {
    model.reset();
    model.deinit_err = hw_error;
    var state = bareState(128, policy.capture_format.image_capture, 4);
    const stop_fn = ceu_src.iface.stop.?;
    try std.testing.expectEqual(hw_error, stop_fn(&state));
    try std.testing.expect(state.initialized);
    try std.testing.expectEqual(@as(u32, 128), state.info.frame_bytes_max);

    model.deinit_err = 0;
    try std.testing.expectEqual(err.ok, stop_fn(&state));
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(u32, 0), state.info.frame_bytes_max);
    try std.testing.expectEqual(err.not_initialized, stop_fn(&state));
    try std.testing.expectEqual(err.not_initialized, stop_fn(null));
}
