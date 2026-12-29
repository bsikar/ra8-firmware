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

const abi = @This();

const ok: abi.RawErr = 0;
const hw_error: abi.RawErr = 0x204;

const test_limits: abi.Limits = .{ .min_mv = 200, .max_mv = 4000 };

/// Fake controller: holds a VCOM, can be made to fail either direction.
const FakePanel = struct {
    mv: u16 = 0,
    get_err: abi.RawErr = ok,
    set_err: abi.RawErr = ok,
    /// Report a different value than was written, as a lying panel would.
    readback_override: ?u16 = null,
    set_calls: u32 = 0,

    fn get(ctx: ?*anyopaque, out_mv: *u16) abi.RawErr {
        const self: *FakePanel = @ptrCast(@alignCast(ctx.?));
        if (self.get_err != ok) return self.get_err;
        out_mv.* = self.readback_override orelse self.mv;
        return ok;
    }

    fn set(ctx: ?*anyopaque, mv: u16) abi.RawErr {
        const self: *FakePanel = @ptrCast(@alignCast(ctx.?));
        self.set_calls += 1;
        if (self.set_err != ok) return self.set_err;
        self.mv = mv;
        return ok;
    }
};

/// Fake non-volatile store backed by a RAM blob.
const FakeStore = struct {
    blob: [abi.blob_size]u8 = @splat(0xFF),
    read_err: abi.RawErr = ok,
    write_err: abi.RawErr = ok,
    writes: u32 = 0,

    fn read(ctx: ?*anyopaque, dst: [*]u8, len: usize) abi.RawErr {
        const self: *FakeStore = @ptrCast(@alignCast(ctx.?));
        if (self.read_err != ok) return self.read_err;
        @memcpy(dst[0..len], self.blob[0..len]);
        return ok;
    }

    fn write(ctx: ?*anyopaque, src: [*]const u8, len: usize) abi.RawErr {
        const self: *FakeStore = @ptrCast(@alignCast(ctx.?));
        self.writes += 1;
        if (self.write_err != ok) return self.write_err;
        @memcpy(self.blob[0..len], src[0..len]);
        return ok;
    }

    /// Seed the blob with a valid record for `mv`.
    fn provisionDirect(self: *FakeStore, mv: u16) void {
        const record: abi.Record = .{ .vcom_mv = mv, .schema_version = abi.schema_version };
        const rc = abi.serialize(&record, &self.blob, self.blob.len);
        std.debug.assert(rc == ok);
    }
};

fn configWith(panel: *FakePanel, store: *FakeStore) abi.Config {
    return .{
        .limits = test_limits,
        .panel = .{ .get = FakePanel.get, .set = FakePanel.set, .ctx = panel },
        .store = .{ .read = FakeStore.read, .write = FakeStore.write, .ctx = store },
    };
}

test "vcom_in_range refuses a null window" {
    try std.testing.expect(!abi.vcomInRange(1530, null));
    try std.testing.expect(abi.vcomInRange(1530, &test_limits));
    try std.testing.expect(!abi.vcomInRange(4001, &test_limits));
}

test "serialize and deserialize refuse null pointers and short buffers" {
    var blob: [abi.blob_size]u8 = @splat(0);
    var record: abi.Record = .{ .vcom_mv = 1530, .schema_version = 1 };

    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.serialize(null, &blob, blob.len));
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.serialize(&record, null, blob.len));
    try std.testing.expectEqual(@as(abi.RawErr, 0x105), abi.serialize(&record, &blob, blob.len - 1));

    try std.testing.expectEqual(ok, abi.serialize(&record, &blob, blob.len));
    var out: abi.Record = .{};
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.deserialize(null, blob.len, &out));
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.deserialize(&blob, blob.len, null));
    try std.testing.expectEqual(@as(abi.RawErr, 0x105), abi.deserialize(&blob, blob.len - 1, &out));
    try std.testing.expectEqual(ok, abi.deserialize(&blob, blob.len, &out));
    try std.testing.expectEqual(@as(u16, 1530), out.vcom_mv);
}

test "serialize refuses a zero VCOM" {
    var blob: [abi.blob_size]u8 = @splat(0);
    const record: abi.Record = .{ .vcom_mv = 0, .schema_version = 1 };
    try std.testing.expectEqual(@as(abi.RawErr, 0x103), abi.serialize(&record, &blob, blob.len));
}

test "resolve refuses null arguments and unusable limits" {
    var panel: FakePanel = .{ .mv = 1530 };
    var store: FakeStore = .{};
    var cfg = configWith(&panel, &store);
    var result: abi.Result = .{};

    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.resolve(null, &result));
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.resolve(&cfg, null));

    cfg.limits = .{ .min_mv = 0, .max_mv = 4000 };
    try std.testing.expectEqual(@as(abi.RawErr, 0x103), abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.none, result.source);

    cfg.limits = .{ .min_mv = 4000, .max_mv = 200 };
    try std.testing.expectEqual(@as(abi.RawErr, 0x103), abi.resolve(&cfg, &result));
}

test "resolve prefers the controller over a provisioned record" {
    var panel: FakePanel = .{ .mv = 1530 };
    var store: FakeStore = .{};
    store.provisionDirect(2000);
    const cfg = configWith(&panel, &store);

    var result: abi.Result = .{};
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.panel, result.source);
    try std.testing.expectEqual(@as(u16, 1530), result.vcom_mv);
}

test "resolve falls through to the record when the controller declines" {
    var panel: FakePanel = .{ .mv = 0 };
    var store: FakeStore = .{};
    store.provisionDirect(2000);
    var cfg = configWith(&panel, &store);

    // Controller reports an out-of-range 0: a board that has not finished
    // booting. The record wins.
    var result: abi.Result = .{};
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.record, result.source);
    try std.testing.expectEqual(@as(u16, 2000), result.vcom_mv);

    // Same when the controller read faults outright.
    panel.mv = 1530;
    panel.get_err = hw_error;
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.record, result.source);

    // Same when there is no read seam at all.
    cfg.panel.get = null;
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.record, result.source);
}

test "resolve falls through to the operator value, then refuses" {
    var panel: FakePanel = .{ .mv = 0 };
    var store: FakeStore = .{};
    var cfg = configWith(&panel, &store);

    // Blank storage, no operator value: nothing trusted.
    var result: abi.Result = .{};
    try std.testing.expectEqual(@as(abi.RawErr, 0x106), abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.none, result.source);
    try std.testing.expectEqual(@as(u16, 0), result.vcom_mv);

    // An out-of-range operator value is not a value.
    cfg.has_provisioned = true;
    cfg.provisioned_mv = 4001;
    try std.testing.expectEqual(@as(abi.RawErr, 0x106), abi.resolve(&cfg, &result));

    cfg.provisioned_mv = 1800;
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.provisioned, result.source);
    try std.testing.expectEqual(@as(u16, 1800), result.vcom_mv);
}

test "resolve ignores a corrupt or out-of-range record" {
    var panel: FakePanel = .{ .mv = 0 };
    var store: FakeStore = .{};
    var cfg = configWith(&panel, &store);
    cfg.has_provisioned = true;
    cfg.provisioned_mv = 1800;

    // CRC damage: the record is present but cannot be trusted.
    store.provisionDirect(2000);
    store.blob[8] ^= 0x01;
    var result: abi.Result = .{};
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.provisioned, result.source);

    // A read fault falls through the same way.
    store.provisionDirect(2000);
    store.read_err = hw_error;
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.provisioned, result.source);

    // So does a record whose VCOM sits outside this panel's window.
    store.read_err = ok;
    store.provisionDirect(4000);
    cfg.limits = .{ .min_mv = 200, .max_mv = 2500 };
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.provisioned, result.source);
}

test "apply drives the panel and confirms the readback" {
    var panel: FakePanel = .{ .mv = 0 };
    var store: FakeStore = .{};
    const cfg = configWith(&panel, &store);

    const result: abi.Result = .{ .vcom_mv = 1530, .source = .provisioned };
    try std.testing.expectEqual(ok, abi.apply(&cfg, &result));
    try std.testing.expectEqual(@as(u16, 1530), panel.mv);
    try std.testing.expectEqual(@as(u32, 1), panel.set_calls);
}

test "apply refuses an unresolved result, null arguments and an out-of-range value" {
    var panel: FakePanel = .{};
    var store: FakeStore = .{};
    const cfg = configWith(&panel, &store);

    const unresolved: abi.Result = .{ .vcom_mv = 0, .source = .none };
    try std.testing.expectEqual(@as(abi.RawErr, 0x104), abi.apply(&cfg, &unresolved));

    const good: abi.Result = .{ .vcom_mv = 1530, .source = .record };
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.apply(null, &good));
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.apply(&cfg, null));

    const too_high: abi.Result = .{ .vcom_mv = 4001, .source = .record };
    try std.testing.expectEqual(@as(abi.RawErr, 0x503), abi.apply(&cfg, &too_high));
    try std.testing.expectEqual(@as(u32, 0), panel.set_calls);
}

test "apply propagates a write failure and refuses an unconfirmable panel" {
    var panel: FakePanel = .{ .set_err = hw_error };
    var store: FakeStore = .{};
    var cfg = configWith(&panel, &store);
    const result: abi.Result = .{ .vcom_mv = 1530, .source = .record };

    try std.testing.expectEqual(hw_error, abi.apply(&cfg, &result));

    // No write seam at all.
    cfg.panel.set = null;
    try std.testing.expectEqual(@as(abi.RawErr, 0x107), abi.apply(&cfg, &result));

    // A panel that cannot be read back is a panel whose bias cannot be
    // confirmed, so the value is not left on it.
    panel.set_err = ok;
    cfg.panel.set = FakePanel.set;
    cfg.panel.get = null;
    try std.testing.expectEqual(@as(abi.RawErr, 0x107), abi.apply(&cfg, &result));

    cfg.panel.get = FakePanel.get;
    panel.get_err = hw_error;
    try std.testing.expectEqual(@as(abi.RawErr, 0x204), abi.apply(&cfg, &result));
}

test "apply refuses a panel that reports back a different bias" {
    var panel: FakePanel = .{ .readback_override = 1000 };
    var store: FakeStore = .{};
    const cfg = configWith(&panel, &store);
    const result: abi.Result = .{ .vcom_mv = 1530, .source = .record };

    try std.testing.expectEqual(@as(abi.RawErr, 0x501), abi.apply(&cfg, &result));
}

test "provision writes a record the resolver then accepts" {
    var panel: FakePanel = .{ .mv = 0 };
    var store: FakeStore = .{};
    var cfg = configWith(&panel, &store);

    try std.testing.expectEqual(ok, abi.provision(&cfg, 1530));
    try std.testing.expectEqual(@as(u32, 1), store.writes);

    var result: abi.Result = .{};
    try std.testing.expectEqual(ok, abi.resolve(&cfg, &result));
    try std.testing.expectEqual(abi.Source.record, result.source);
    try std.testing.expectEqual(@as(u16, 1530), result.vcom_mv);

    // Null config, no write seam, out-of-range value: all refused, nothing written.
    try std.testing.expectEqual(@as(abi.RawErr, 0x504), abi.provision(null, 1530));
    try std.testing.expectEqual(@as(abi.RawErr, 0x503), abi.provision(&cfg, 4001));
    cfg.store.write = null;
    try std.testing.expectEqual(@as(abi.RawErr, 0x107), abi.provision(&cfg, 1530));
    try std.testing.expectEqual(@as(u32, 1), store.writes);
}

test "provision propagates a store write failure" {
    var panel: FakePanel = .{};
    var store: FakeStore = .{ .write_err = hw_error };
    const cfg = configWith(&panel, &store);

    try std.testing.expectEqual(hw_error, abi.provision(&cfg, 1530));
}

test "vcom_in_range holds inclusive bounds and rejects zero and blank 0xFFFF" {
    try std.testing.expect(abi.vcomInRange(200, &test_limits));
    try std.testing.expect(abi.vcomInRange(4000, &test_limits));
    try std.testing.expect(!abi.vcomInRange(199, &test_limits));
    try std.testing.expect(!abi.vcomInRange(0, &test_limits));
    try std.testing.expect(!abi.vcomInRange(0xFFFF, &test_limits));
}

test "deserialize rejects corrupted magic bytes as not_found (MC/DC)" {
    const rec: abi.Record = .{ .vcom_mv = 1530, .schema_version = abi.schema_version };
    var good: [abi.blob_size]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.serialize(&rec, &good, good.len));

    var out: abi.Record = .{};
    for (0..4) |i| {
        var bad = good;
        bad[i] ^= 0x55;
        try std.testing.expectEqual(@as(abi.RawErr, 0x106), abi.deserialize(&bad, bad.len, &out));
    }
}

test "deserialize catches corrupt body CRC and reserved-field bit flips" {
    const rec: abi.Record = .{ .vcom_mv = 1530, .schema_version = abi.schema_version };
    var good: [abi.blob_size]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.serialize(&rec, &good, good.len));

    var out: abi.Record = .{};
    var bad_vcom = good;
    bad_vcom[8] ^= 0x01;
    try std.testing.expectEqual(@as(abi.RawErr, 0x405), abi.deserialize(&bad_vcom, bad_vcom.len, &out));

    var bad_reserved = good;
    bad_reserved[10] ^= 0x80;
    try std.testing.expectEqual(@as(abi.RawErr, 0x405), abi.deserialize(&bad_reserved, bad_reserved.len, &out));
}
