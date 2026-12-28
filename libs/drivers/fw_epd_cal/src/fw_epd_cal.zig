//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for `fw_epd_cal`. The record codec lives in
//! `internal/root.zig`; this file owns the injected seams, the resolution
//! ladder (controller -> per-device record -> operator value -> bench flag),
//! error mapping, and optional diagnostic log hooks.
//!
//! No HAL module is reachable from here: the controller and the non-volatile
//! store are touched only through the function pointers in `Config`, keeping
//! every branch host-testable.

const builtin = @import("builtin");
const std = @import("std");
const build_config = @import("build_config");
const implementation = @import("internal/root.zig");
const fw_core = @import("fw_core");

/// Decoded per-device calibration record.
pub const Record = implementation.Record;
/// Panel's documented VCOM window.
pub const Limits = implementation.Limits;
/// Serialised record size in bytes.
pub const blob_size = implementation.blob_size;
/// Current on-flash schema version.
pub const schema_version = implementation.schema_version;
/// Check whether a panel VCOM window is non-zero and well-ordered.
pub const limitsUsable = implementation.limitsUsable;

/// Subset of firmware error codes this library returns.
pub const CalError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    invalid_state = 0x104,
    invalid_size = 0x105,
    not_found = 0x106,
    not_supported = 0x107,
    hw_error = 0x204,
    crc_mismatch = 0x405,
    validation_failed = 0x501,
    range_check_failed = 0x503,
    null_ptr = 0x504,
};

/// Raw error code returned by injected storage/panel seams so any code in
/// the repo's error space propagates unchanged.
pub const RawErr = u16;

/// Which authority supplied a resolved VCOM.
pub const Source = enum(u8) {
    none = 0,
    panel = 1,
    record = 2,
    provisioned = 3,
    bench = 4,
};

/// Read the serialised record out of non-volatile storage.
pub const NvReadFn = *const fn (ctx: ?*anyopaque, dst: [*]u8, len: usize) RawErr;
/// Write the serialised record back to non-volatile storage.
pub const NvWriteFn = *const fn (ctx: ?*anyopaque, src: [*]const u8, len: usize) RawErr;
/// Read the controller's current VCOM magnitude.
pub const PanelGetFn = *const fn (ctx: ?*anyopaque, out_mv: *u16) RawErr;
/// Drive a VCOM magnitude into the controller.
pub const PanelSetFn = *const fn (ctx: ?*anyopaque, mv: u16) RawErr;
/// Diagnostic log callback signature.
pub const LogFn = *const fn (tag: [:0]const u8, message: [:0]const u8) void;

/// Optional diagnostic log hooks (default to `fw_core.log` outside tests).
pub const LogHooks = struct {
    emit_error: ?LogFn = null,
    emit_warn: ?LogFn = null,
};

/// Controller access seam.
pub const PanelOps = struct {
    get: ?PanelGetFn = null,
    set: ?PanelSetFn = null,
    ctx: ?*anyopaque = null,
};

/// Per-device record store seam.
pub const Store = struct {
    read: ?NvReadFn = null,
    write: ?NvWriteFn = null,
    ctx: ?*anyopaque = null,
};

/// Everything `resolve` needs.
pub const Config = struct {
    limits: Limits = .{},
    panel: PanelOps = .{},
    store: Store = .{},
    provisioned_mv: u16 = 0,
    has_provisioned: bool = false,
};

/// Outcome of `resolve`.
pub const Result = struct {
    vcom_mv: u16 = 0,
    source: Source = .none,
};

const tag = "EPD_CAL";

var log_hooks: LogHooks = if (builtin.is_test) .{} else .{
    .emit_error = defaultLogError,
    .emit_warn = defaultLogWarn,
};

fn defaultLogError(log_tag: [:0]const u8, message: [:0]const u8) void {
    fw_core.log.emitError(log_tag.ptr, message.ptr);
}

fn defaultLogWarn(log_tag: [:0]const u8, message: [:0]const u8) void {
    fw_core.log.emitWarn(log_tag.ptr, message.ptr);
}

fn emitError(message: [:0]const u8) void {
    if (log_hooks.emit_error) |hook| hook(tag, message);
}

fn emitWarn(message: [:0]const u8) void {
    if (log_hooks.emit_warn) |hook| hook(tag, message);
}

/// Override diagnostic log hooks (pass `.{}` to silence).
pub fn setLogHooks(hooks: LogHooks) void {
    log_hooks = hooks;
}

/// Bench escape hatch (`-Dbench-vcom-mv=<millivolts>`).
/// Off unless explicitly configured, lowest authority, range-checked, and
/// rejected in production builds.
const bench_vcom_mv: ?u16 = build_config.bench_vcom_mv;

comptime {
    if (bench_vcom_mv != null and build_config.production_build) {
        @compileError("RA8_BENCH_VCOM_MV must not ship -- provision the panel's real VCOM");
    }

    if (@sizeOf(CalError) != 2) @compileError("error width");
    if (@backingInt(CalError.ok) != 0) @compileError("ok value");
    if (@backingInt(CalError.invalid_arg) != 0x103) @compileError("invalid_arg value");
    if (@backingInt(CalError.invalid_state) != 0x104) @compileError("invalid_state value");
    if (@backingInt(CalError.invalid_size) != 0x105) @compileError("invalid_size value");
    if (@backingInt(CalError.not_found) != 0x106) @compileError("not_found value");
    if (@backingInt(CalError.not_supported) != 0x107) @compileError("not_supported value");
    if (@backingInt(CalError.hw_error) != 0x204) @compileError("hw_error value");
    if (@backingInt(CalError.crc_mismatch) != 0x405) @compileError("crc_mismatch value");
    if (@backingInt(CalError.validation_failed) != 0x501) @compileError("validation_failed value");
    if (@backingInt(CalError.range_check_failed) != 0x503) @compileError("range_check_failed value");
    if (@backingInt(CalError.null_ptr) != 0x504) @compileError("null_ptr value");
    if (@sizeOf(Source) != 1) @compileError("Source width");
}

fn err(code: CalError) RawErr {
    return @backingInt(code);
}

fn readRecord(store: *const Store, out_record: *Record) RawErr {
    const read = store.read orelse return err(.not_supported);

    var blob: [implementation.blob_size]u8 = @splat(0);
    const read_err = read(store.ctx, &blob, implementation.blob_size);
    if (read_err != err(.ok)) {
        emitWarn("calibration record read failed");
        return read_err;
    }

    const decoded = implementation.deserialize(&blob) catch |decode_err| switch (decode_err) {
        error.ShortBuffer => return err(.invalid_size),
        error.NotFound => return err(.not_found),
        error.UnsupportedSchema => {
            emitError("deserialize: record schema newer than this build");
            return err(.not_supported);
        },
        error.ValidationFailed => return err(.validation_failed),
        error.CrcMismatch => {
            emitError("calibration record CRC mismatch -- record corrupt");
            return err(.crc_mismatch);
        },
    };

    out_record.* = decoded;
    return err(.ok);
}

fn tryPanel(cfg: *const Config) ?Result {
    const get = cfg.panel.get orelse return null;

    var panel_mv: u16 = 0;
    if (get(cfg.panel.ctx, &panel_mv) != err(.ok)) return null;
    if (!implementation.vcomInRange(panel_mv, cfg.limits)) {
        emitWarn("controller VCOM out of range -- ignored");
        return null;
    }

    return .{ .vcom_mv = panel_mv, .source = .panel };
}

fn tryRecord(cfg: *const Config) ?Result {
    var record: Record = .{};
    if (readRecord(&cfg.store, &record) != err(.ok)) return null;
    if (!implementation.vcomInRange(record.vcom_mv, cfg.limits)) {
        emitWarn("stored VCOM out of range -- ignored");
        return null;
    }

    return .{ .vcom_mv = record.vcom_mv, .source = .record };
}

/// Check whether `mv` falls within `limits`.
pub fn vcomInRange(mv: u16, limits: ?*const Limits) bool {
    const window = limits orelse return false;
    return implementation.vcomInRange(mv, window.*);
}

/// Pack a record, CRC trailer included.
pub fn serialize(
    rec: ?*const Record,
    dst: ?[*]u8,
    dst_size: usize,
) RawErr {
    const record = rec orelse {
        emitError("serialize: rec null");
        return err(.null_ptr);
    };
    const destination = dst orelse {
        emitError("serialize: dst null");
        return err(.null_ptr);
    };

    implementation.serialize(record.*, destination[0..dst_size]) catch |encode_err| switch (encode_err) {
        error.ShortBuffer => return err(.invalid_size),
        error.ZeroVcom => {
            emitError("serialize: refusing a zero VCOM");
            return err(.invalid_arg);
        },
    };
    return err(.ok);
}

/// Decode and validate a serialised record.
pub fn deserialize(
    src: ?[*]const u8,
    src_size: usize,
    out_rec: ?*Record,
) RawErr {
    const source = src orelse {
        emitError("deserialize: src null");
        return err(.null_ptr);
    };
    const out = out_rec orelse {
        emitError("deserialize: out null");
        return err(.null_ptr);
    };

    const decoded = implementation.deserialize(source[0..src_size]) catch |decode_err| switch (decode_err) {
        error.ShortBuffer => return err(.invalid_size),
        error.NotFound => return err(.not_found),
        error.UnsupportedSchema => {
            emitError("deserialize: record schema newer than this build");
            return err(.not_supported);
        },
        error.ValidationFailed => return err(.validation_failed),
        error.CrcMismatch => return err(.crc_mismatch),
    };

    out.* = decoded;
    return err(.ok);
}

/// Walk calibration sources in descending order of authority and fail rather than guess.
pub fn resolve(cfg: ?*const Config, out_result: ?*Result) RawErr {
    const config = cfg orelse {
        emitError("resolve: cfg null");
        return err(.null_ptr);
    };
    const result = out_result orelse {
        emitError("resolve: out null");
        return err(.null_ptr);
    };

    result.* = .{ .vcom_mv = 0, .source = .none };
    if (!implementation.limitsUsable(config.limits)) {
        emitError("resolve: VCOM limits are zero or inverted");
        return err(.invalid_arg);
    }

    if (tryPanel(config)) |found| {
        result.* = found;
        return err(.ok);
    }
    if (tryRecord(config)) |found| {
        result.* = found;
        return err(.ok);
    }
    if (config.has_provisioned and implementation.vcomInRange(config.provisioned_mv, config.limits)) {
        result.* = .{ .vcom_mv = config.provisioned_mv, .source = .provisioned };
        return err(.ok);
    }

    if (bench_vcom_mv) |bench| {
        if (implementation.vcomInRange(bench, config.limits)) {
            emitWarn("USING BENCH VCOM FROM RA8_BENCH_VCOM_MV -- NOT FOR SHIPPING");
            result.* = .{ .vcom_mv = bench, .source = .bench };
            return err(.ok);
        }
        emitError("RA8_BENCH_VCOM_MV is outside the panel's window -- ignored");
    }

    emitError("no trusted VCOM -- refusing to drive the panel");
    return err(.not_found);
}

/// Drive the resolved VCOM and confirm via readback that it took.
pub fn apply(cfg: ?*const Config, result: ?*const Result) RawErr {
    const config = cfg orelse {
        emitError("apply: cfg null");
        return err(.null_ptr);
    };
    const resolved = result orelse {
        emitError("apply: result null");
        return err(.null_ptr);
    };

    if (resolved.source == .none) return err(.invalid_state);
    const set = config.panel.set orelse return err(.not_supported);
    if (!implementation.vcomInRange(resolved.vcom_mv, config.limits)) {
        emitError("apply: VCOM out of range at the point of use");
        return err(.range_check_failed);
    }

    const set_err = set(config.panel.ctx, resolved.vcom_mv);
    if (set_err != err(.ok)) return set_err;

    const get = config.panel.get orelse {
        emitError("apply: no read seam -- VCOM cannot be confirmed");
        return err(.not_supported);
    };

    var readback: u16 = 0;
    if (get(config.panel.ctx, &readback) != err(.ok)) return err(.hw_error);
    if (readback != resolved.vcom_mv) {
        emitError("apply: VCOM readback disagrees -- panel stays dark");
        return err(.validation_failed);
    }
    return err(.ok);
}

/// Make an operator-supplied VCOM durable in non-volatile storage.
pub fn provision(cfg: ?*const Config, vcom_mv: u16) RawErr {
    const config = cfg orelse {
        emitError("provision: cfg null");
        return err(.null_ptr);
    };

    const write = config.store.write orelse return err(.not_supported);
    if (!implementation.vcomInRange(vcom_mv, config.limits)) {
        emitError("provision: VCOM outside the panel's window");
        return err(.range_check_failed);
    }

    const record: Record = .{ .vcom_mv = vcom_mv, .schema_version = implementation.schema_version };
    var blob: [implementation.blob_size]u8 = @splat(0);
    implementation.serialize(record, &blob) catch |encode_err| switch (encode_err) {
        error.ShortBuffer => return err(.invalid_size),
        error.ZeroVcom => {
            emitError("serialize: refusing a zero VCOM");
            return err(.invalid_arg);
        },
    };

    return write(config.store.ctx, &blob, implementation.blob_size);
}

test "fw_epd_cal structs and pure range guards" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u8, 0), @backingInt(Source.none));
    const lim: Limits = .{ .min_mv = 200, .max_mv = 4000 };
    const cfg: Config = .{ .limits = lim };
    try testing.expectEqual(err(.invalid_state), apply(&cfg, &.{ .vcom_mv = 1500, .source = .none }));
    try testing.expectEqual(err(.not_supported), apply(&cfg, &.{ .vcom_mv = 1500, .source = .panel }));
    try testing.expectEqual(err(.not_supported), provision(&cfg, 1500));
}
