//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `fw_touch_cal`. The affine fit and the storage codec
//! live in `internal/root.zig`; this file owns the injected LCD and touch
//! seams, the argument guards and the `ra8_err_t` mapping.
//!
//! No LCD or touch header is reachable from here. The guided calibration
//! sequence reaches hardware only through the two function pointers in the
//! run config, which is what keeps the whole module host-testable without the
//! register fake.
//!
//! Guard order is part of the contract, not an implementation detail: the
//! MC/DC vector sets in `tests/graphics/` distinguish `null_ptr` from
//! `invalid_arg` by which guard fires first, so check ordering is pinned.

const std = @import("std");
const implementation = @import("internal/root.zig");

const Point = implementation.Point;
const Matrix = implementation.Matrix;

/// Subset of `ra8_err_t` this library returns.
const CalError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    invalid_size = 0x105,
    hw_error = 0x204,
    crc_mismatch = 0x405,
    null_ptr = 0x504,
};

/// Raw `ra8_err_t` as it crosses the ABI, so a seam may hand back any code in
/// the repo's error space and have it propagate unchanged.
const RawErr = u16;

/// LCD seam: paint a cross-hair at a screen coordinate
/// (`fw_touch_cal_draw_target_fn_t`).
const DrawTargetFn = *const fn (ctx: ?*anyopaque, target: Point) callconv(.c) RawErr;
/// Touch seam: block until one stable raw sample is captured
/// (`fw_touch_cal_read_raw_fn_t`).
const ReadRawFn = *const fn (ctx: ?*anyopaque, out_raw: *Point) callconv(.c) RawErr;

/// Everything `fw_touch_cal_run` needs (`fw_touch_cal_run_cfg_t`).
const RunConfig = extern struct {
    screen_width: u16 = 0,
    screen_height: u16 = 0,
    inset_px: u16 = 0,
    draw_target: ?DrawTargetFn = null,
    draw_ctx: ?*anyopaque = null,
    read_raw: ?ReadRawFn = null,
    read_ctx: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(CalError) != 2) @compileError("ra8_err_t width");
    if (@backingInt(CalError.ok) != 0) @compileError("k_ra8_ok value");
    if (@backingInt(CalError.invalid_arg) != 0x103) @compileError("k_ra8_err_invalid_arg value");
    if (@backingInt(CalError.invalid_size) != 0x105) @compileError("k_ra8_err_invalid_size value");
    if (@backingInt(CalError.hw_error) != 0x204) @compileError("k_ra8_err_hw_error value");
    if (@backingInt(CalError.crc_mismatch) != 0x405) @compileError("k_ra8_err_crc_mismatch value");
    if (@backingInt(CalError.null_ptr) != 0x504) @compileError("k_ra8_err_null_ptr value");

    // Pointer-width aware, so the same asserts hold for the 64-bit host build
    // and the 32-bit Arm cross build. Three `uint16_t` fields round up to the
    // pointer alignment before the first seam, which is 8 either way.
    const word = @sizeOf(usize);
    if (@offsetOf(RunConfig, "screen_height") != 2) @compileError("run_cfg screen_height offset");
    if (@offsetOf(RunConfig, "inset_px") != 4) @compileError("run_cfg inset_px offset");
    if (@offsetOf(RunConfig, "draw_target") != 8) @compileError("run_cfg draw_target offset");
    if (@offsetOf(RunConfig, "draw_ctx") != 8 + word) @compileError("run_cfg draw_ctx offset");
    if (@offsetOf(RunConfig, "read_raw") != 8 + (word * 2)) @compileError("run_cfg read_raw offset");
    if (@offsetOf(RunConfig, "read_ctx") != 8 + (word * 3)) @compileError("run_cfg read_ctx offset");
    if (@sizeOf(RunConfig) != 8 + (word * 4)) @compileError("fw_touch_cal_run_cfg_t size");
}

fn err(code: CalError) RawErr {
    return @backingInt(code);
}

/// `fw_touch_cal_compute`: fit the affine transform from N sample pairs.
///
/// Pure math, no hardware, and the workhorse the unit suites drive.
pub export fn fw_touch_cal_compute(
    raw: ?[*]const Point,
    screen: ?[*]const Point,
    n: u8,
    out_mtx: ?*Matrix,
) callconv(.c) RawErr {
    const raw_points = raw orelse return err(.null_ptr);
    const screen_points = screen orelse return err(.null_ptr);
    const out = out_mtx orelse return err(.null_ptr);

    // Bound the spans before slicing: `n` is validated inside `compute`, but a
    // slice of an unvalidated length would be built first.
    if (n < implementation.min_targets or n > implementation.max_targets) {
        return err(.invalid_arg);
    }

    const fitted = implementation.compute(raw_points[0..n], screen_points[0..n], n) catch |fit_err| switch (fit_err) {
        // Both refusals map to `invalid_arg`: the samples cannot produce a transform.
        error.SampleCountOutOfRange, error.SingularSystem => return err(.invalid_arg),
    };

    out.* = fitted;
    return err(.ok);
}

/// `fw_touch_cal_run`: drive the on-screen sequence and fit the result.
///
/// Five targets, painted in a fixed order, each followed by one blocking
/// read. Any seam failure is reported as `hw_error` rather than passed
/// through, because the caller's recovery is the same whichever shim broke.
pub export fn fw_touch_cal_run(cfg: ?*const RunConfig, out_matrix: ?*Matrix) callconv(.c) RawErr {
    const config = cfg orelse return err(.null_ptr);
    const out = out_matrix orelse return err(.null_ptr);

    const draw = config.draw_target orelse return err(.null_ptr);
    const read = config.read_raw orelse return err(.null_ptr);

    if (config.screen_width == 0 or config.screen_height == 0) return err(.invalid_arg);
    if (!implementation.insetFits(config.screen_width, config.screen_height, config.inset_px)) {
        return err(.invalid_arg);
    }

    const targets = implementation.targetsFor(config.screen_width, config.screen_height, config.inset_px);
    var samples: [implementation.n_targets]Point = @splat(.{});

    for (targets, 0..) |target, i| {
        if (draw(config.draw_ctx, target) != err(.ok)) return err(.hw_error);
        if (read(config.read_ctx, &samples[i]) != err(.ok)) return err(.hw_error);
    }

    return fw_touch_cal_compute(&samples, &targets, implementation.n_targets, out);
}

fn matrixIsFinite(m: Matrix) bool {
    return std.math.isFinite(m.a) and
        std.math.isFinite(m.b) and
        std.math.isFinite(m.c) and
        std.math.isFinite(m.d) and
        std.math.isFinite(m.e) and
        std.math.isFinite(m.f);
}

/// `fw_touch_cal_apply`: map one raw sample onto the panel.
pub export fn fw_touch_cal_apply(
    raw: Point,
    matrix: ?*const Matrix,
    screen_width: u16,
    screen_height: u16,
    out_screen: ?*Point,
) callconv(.c) RawErr {
    const transform = matrix orelse return err(.null_ptr);
    const out = out_screen orelse return err(.null_ptr);
    if (screen_width == 0 or screen_height == 0) return err(.invalid_arg);
    if (!matrixIsFinite(transform.*)) return err(.invalid_arg);

    out.* = implementation.applyMatrix(raw, transform.*, screen_width, screen_height);
    return err(.ok);
}

/// `fw_touch_cal_save`: serialise a matrix into the fixed-size blob.
///
/// The blob is written but never stored here: the caller owns the flash page,
/// so this module keeps no opinion about where a calibration lives.
pub export fn fw_touch_cal_save(
    matrix: ?*const Matrix,
    dst: ?[*]u8,
    dst_size: usize,
) callconv(.c) RawErr {
    const transform = matrix orelse return err(.null_ptr);
    const destination = dst orelse return err(.null_ptr);
    if (!matrixIsFinite(transform.*)) return err(.invalid_arg);

    implementation.serialize(transform.*, destination[0..dst_size]) catch |encode_err| switch (encode_err) {
        error.ShortBuffer => return err(.invalid_size),
    };
    return err(.ok);
}

/// `fw_touch_cal_load`: decode a blob back into a matrix.
///
/// On any refusal `out_matrix` is left exactly as the caller had it, so a
/// failed load cannot half-replace a calibration that was already good.
pub export fn fw_touch_cal_load(
    src: ?[*]const u8,
    src_size: usize,
    out_matrix: ?*Matrix,
) callconv(.c) RawErr {
    const source = src orelse return err(.null_ptr);
    const out = out_matrix orelse return err(.null_ptr);

    const decoded = implementation.deserialize(source[0..src_size]) catch |decode_err| switch (decode_err) {
        error.ShortBuffer => return err(.invalid_size),
        error.BadHeader => return err(.invalid_arg),
        error.CrcMismatch => return err(.crc_mismatch),
    };
    if (!matrixIsFinite(decoded)) return err(.invalid_arg);

    out.* = decoded;
    return err(.ok);
}

test {
    _ = implementation;
}

const identity: Matrix = .{ .a = 1, .b = 0, .c = 0, .d = 0, .e = 1, .f = 0 };

/// Stub state behind both seams: records what was painted and replays a
/// scripted list of raw samples.
const Stub = struct {
    draws: [implementation.n_targets]Point = @splat(.{}),
    n_draws: u8 = 0,
    reads: []const Point = &.{},
    reads_idx: u8 = 0,
    forced_err: u16 = 0,

    fn draw(ctx: ?*anyopaque, target: Point) callconv(.c) u16 {
        const self: *Stub = @ptrCast(@alignCast(ctx orelse return err(.null_ptr)));
        if (self.forced_err != 0) return self.forced_err;
        if (self.n_draws < implementation.n_targets) {
            self.draws[self.n_draws] = target;
            self.n_draws += 1;
        }
        return 0;
    }

    fn read(ctx: ?*anyopaque, out_raw: *Point) callconv(.c) u16 {
        const self: *Stub = @ptrCast(@alignCast(ctx orelse return err(.null_ptr)));
        if (self.reads_idx >= self.reads.len) return err(.hw_error);
        out_raw.* = self.reads[self.reads_idx];
        self.reads_idx += 1;
        return 0;
    }

    fn config(self: *Stub, w: u16, h: u16, inset: u16) RunConfig {
        return .{
            .screen_width = w,
            .screen_height = h,
            .inset_px = inset,
            .draw_target = &draw,
            .draw_ctx = self,
            .read_raw = &read,
            .read_ctx = self,
        };
    }
};

test "compute rejects each null pointer in declaration order" {
    var pts: [5]Point = @splat(.{});
    var m: Matrix = .{};
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_compute(null, &pts, 5, &m));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_compute(&pts, null, 5, &m));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_compute(&pts, &pts, 5, null));
}

test "compute rejects a sample count outside the accepted range" {
    var pts: [6]Point = @splat(.{});
    var m: Matrix = .{};
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_compute(&pts, &pts, 2, &m));
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_compute(&pts, &pts, 6, &m));
}

test "compute reports a singular system as invalid_arg" {
    var raw = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 100, .y = 100 }, .{ .x = 200, .y = 200 } };
    var screen = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 10, .y = 10 }, .{ .x = 20, .y = 20 } };
    var m: Matrix = .{};
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_compute(&raw, &screen, 3, &m));
}

test "compute leaves the destination untouched when it refuses" {
    var pts: [5]Point = @splat(.{});
    var m: Matrix = .{ .a = 7, .b = 7, .c = 7, .d = 7, .e = 7, .f = 7 };
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_compute(&pts, &pts, 2, &m));
    try std.testing.expectEqual(@as(f32, 7), m.a);
}

test "compute publishes a matrix on the happy path" {
    var raw = [_]Point{
        .{ .x = 100, .y = 100 },
        .{ .x = 3900, .y = 100 },
        .{ .x = 2000, .y = 3900 },
    };
    var screen = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 1023, .y = 0 }, .{ .x = 512, .y = 599 } };
    var m: Matrix = .{};
    try std.testing.expectEqual(err(.ok), fw_touch_cal_compute(&raw, &screen, 3, &m));
    try std.testing.expect(m.a != 0);
}

test "run rejects a null config or destination before touching a seam" {
    var stub: Stub = .{};
    var m: Matrix = .{};
    const cfg = stub.config(1024, 600, 32);
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_run(null, &m));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_run(&cfg, null));
    try std.testing.expectEqual(@as(u8, 0), stub.n_draws);
}

test "run rejects an unbound seam as null_ptr, not invalid_arg" {
    var stub: Stub = .{};
    var m: Matrix = .{};
    var no_draw = stub.config(1024, 600, 32);
    no_draw.draw_target = null;
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_run(&no_draw, &m));

    var no_read = stub.config(1024, 600, 32);
    no_read.read_raw = null;
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_run(&no_read, &m));
}

test "run checks the seams before the panel geometry" {
    // Both guards would fire; the seam guard is first, so the caller sees
    // null_ptr. MC/DC vectors pin this ordering.
    var stub: Stub = .{};
    var m: Matrix = .{};
    var cfg = stub.config(0, 600, 32);
    cfg.draw_target = null;
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_run(&cfg, &m));
}

test "run rejects a zero-sized panel on either axis" {
    var stub: Stub = .{};
    var m: Matrix = .{};
    const zero_w = stub.config(0, 600, 8);
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_run(&zero_w, &m));
    const zero_h = stub.config(320, 0, 8);
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_run(&zero_h, &m));
    try std.testing.expectEqual(@as(u8, 0), stub.n_draws);
}

test "run rejects an inset that collapses either axis" {
    var stub: Stub = .{};
    var m: Matrix = .{};
    const both = stub.config(100, 100, 60);
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_run(&both, &m));
    const height_only = stub.config(200, 100, 60);
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_run(&height_only, &m));
}

test "run maps any seam failure onto hw_error" {
    var samples: [5]Point = @splat(.{});
    var draw_fails: Stub = .{ .reads = &samples, .forced_err = err(.hw_error) };
    var m: Matrix = .{};
    const cfg_draw = draw_fails.config(1024, 600, 32);
    try std.testing.expectEqual(err(.hw_error), fw_touch_cal_run(&cfg_draw, &m));

    // A seam may hand back any code in the repo's error space; the caller's
    // recovery is identical, so the module collapses them all to hw_error.
    var odd_code: Stub = .{ .reads = &samples, .forced_err = err(.crc_mismatch) };
    const cfg_odd = odd_code.config(1024, 600, 32);
    try std.testing.expectEqual(err(.hw_error), fw_touch_cal_run(&cfg_odd, &m));

    var read_fails: Stub = .{ .reads = &.{} };
    const cfg_read = read_fails.config(1024, 600, 32);
    try std.testing.expectEqual(err(.hw_error), fw_touch_cal_run(&cfg_read, &m));
    try std.testing.expectEqual(@as(u8, 1), read_fails.n_draws);
}

test "run paints five targets in order and fits the samples" {
    const truth: Matrix = .{ .a = 0.25, .b = 0, .c = 0, .d = 0, .e = 0.20, .f = 0 };
    const targets = [_]Point{
        .{ .x = 32, .y = 32 },
        .{ .x = 991, .y = 32 },
        .{ .x = 991, .y = 567 },
        .{ .x = 32, .y = 567 },
        .{ .x = 512, .y = 300 },
    };
    var raw: [5]Point = @splat(.{});
    for (targets, 0..) |target, i| {
        raw[i] = .{
            .x = @intFromFloat(@as(f32, @floatFromInt(target.x)) / truth.a),
            .y = @intFromFloat(@as(f32, @floatFromInt(target.y)) / truth.e),
        };
    }

    var stub: Stub = .{ .reads = &raw };
    var m: Matrix = .{};
    const cfg = stub.config(1024, 600, 32);
    try std.testing.expectEqual(err(.ok), fw_touch_cal_run(&cfg, &m));
    try std.testing.expectEqual(@as(u8, 5), stub.n_draws);
    try std.testing.expectEqual(@as(u8, 5), stub.reads_idx);
    try std.testing.expectEqualSlices(Point, &targets, &stub.draws);

    for (raw, 0..) |point, i| {
        var mapped: Point = .{};
        try std.testing.expectEqual(err(.ok), fw_touch_cal_apply(point, &m, 1024, 600, &mapped));
        try std.testing.expect(@abs(mapped.x - targets[i].x) <= 5);
        try std.testing.expect(@abs(mapped.y - targets[i].y) <= 5);
    }
}

test "apply rejects each null pointer and a zero-sized panel" {
    var out: Point = .{};
    const raw: Point = .{};
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_apply(raw, null, 100, 100, &out));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_apply(raw, &identity, 100, 100, null));
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_apply(raw, &identity, 0, 100, &out));
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_apply(raw, &identity, 100, 0, &out));
}

test "apply clips an identity transform to the panel rectangle" {
    var out: Point = .{};
    try std.testing.expectEqual(
        err(.ok),
        fw_touch_cal_apply(.{ .x = -50, .y = -50 }, &identity, 100, 100, &out),
    );
    try std.testing.expectEqual(Point{ .x = 0, .y = 0 }, out);
    try std.testing.expectEqual(
        err(.ok),
        fw_touch_cal_apply(.{ .x = 9999, .y = 9999 }, &identity, 100, 100, &out),
    );
    try std.testing.expectEqual(Point{ .x = 99, .y = 99 }, out);
}

test "save rejects each null pointer and a short buffer" {
    var blob: [implementation.blob_size]u8 = @splat(0);
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_save(null, &blob, blob.len));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_save(&identity, null, blob.len));
    try std.testing.expectEqual(
        err(.invalid_size),
        fw_touch_cal_save(&identity, &blob, implementation.blob_size - 1),
    );
}

test "load rejects each null pointer and a short buffer" {
    var blob: [implementation.blob_size]u8 = @splat(0);
    var out: Matrix = .{};
    try std.testing.expectEqual(err(.ok), fw_touch_cal_save(&identity, &blob, blob.len));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_load(null, blob.len, &out));
    try std.testing.expectEqual(err(.null_ptr), fw_touch_cal_load(&blob, blob.len, null));
    try std.testing.expectEqual(
        err(.invalid_size),
        fw_touch_cal_load(&blob, implementation.blob_size - 1, &out),
    );
}

test "save then load round-trips every coefficient" {
    const m: Matrix = .{ .a = 0.25, .b = 0.001, .c = 5.5, .d = -0.01, .e = 0.19, .f = -3.25 };
    var blob: [implementation.blob_size]u8 = @splat(0);
    try std.testing.expectEqual(err(.ok), fw_touch_cal_save(&m, &blob, blob.len));
    try std.testing.expectEqualSlices(u8, "TCAL", blob[0..4]);

    var out: Matrix = .{};
    try std.testing.expectEqual(err(.ok), fw_touch_cal_load(&blob, blob.len, &out));
    try std.testing.expectEqual(m, out);
}

test "load maps a bad header to invalid_arg and a bad body to crc_mismatch" {
    var blob: [implementation.blob_size]u8 = @splat(0);
    var out: Matrix = .{};
    try std.testing.expectEqual(err(.ok), fw_touch_cal_save(&identity, &blob, blob.len));

    var bad_magic = blob;
    bad_magic[0] = 'X';
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_load(&bad_magic, blob.len, &out));

    var bad_version = blob;
    bad_version[4] = 0xFF;
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_load(&bad_version, blob.len, &out));

    var bad_reserved = blob;
    bad_reserved[5] = 0x42;
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_load(&bad_reserved, blob.len, &out));

    var bad_coeff = blob;
    bad_coeff[8] ^= 0xFF;
    try std.testing.expectEqual(err(.crc_mismatch), fw_touch_cal_load(&bad_coeff, blob.len, &out));
}

test "a refused load leaves the caller's matrix alone" {
    var blob: [implementation.blob_size]u8 = @splat(0);
    var out: Matrix = .{ .a = 9, .b = 9, .c = 9, .d = 9, .e = 9, .f = 9 };
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_load(&blob, blob.len, &out));
    try std.testing.expectEqual(@as(f32, 9), out.a);
}

test "save accepts a destination larger than the blob and writes only the blob" {
    var big: [implementation.blob_size * 2]u8 = @splat(0xAA);
    try std.testing.expectEqual(err(.ok), fw_touch_cal_save(&identity, &big, big.len));
    for (big[implementation.blob_size..]) |byte| try std.testing.expectEqual(@as(u8, 0xAA), byte);
}

test "apply, save, and load reject non-finite NaN and Inf calibration matrices" {
    const bad_nan: Matrix = .{ .a = std.math.nan(f32), .e = 1 };
    const bad_inf: Matrix = .{ .a = 1, .e = std.math.inf(f32) };
    var out: Point = .{ .x = 77, .y = 88 };
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_apply(.{ .x = 10, .y = 10 }, &bad_nan, 800, 480, &out));
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_apply(.{ .x = 10, .y = 10 }, &bad_inf, 800, 480, &out));
    try std.testing.expectEqual(@as(i32, 77), out.x);

    var blob: [implementation.blob_size]u8 = @splat(0);
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_save(&bad_nan, &blob, blob.len));
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_save(&bad_inf, &blob, blob.len));

    // Craft a valid-CRC blob containing a NaN coefficient via internal serializer.
    try implementation.serialize(bad_nan, &blob);
    var loaded: Matrix = identity;
    try std.testing.expectEqual(err(.invalid_arg), fw_touch_cal_load(&blob, blob.len, &loaded));
    try std.testing.expectEqual(identity, loaded);
}
