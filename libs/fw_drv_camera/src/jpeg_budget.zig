//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap adaptive JPEG size-budget rate-control loop for `fw_drv_camera`.
//!
//! Features:
//! - Bounded binary search over JPEG quality (`min_quality..max_quality`) to find
//!   the highest quality whose encoded baseline JFIF/JPEG (plus optional reserved
//!   EXIF APP1 headroom) fits strictly inside a caller byte budget
//! - Treats `jpeg_encoder.Error.BufferTooSmall` on oversized trial encodes as a
//!   soft bisection signal instead of aborting prematurely
//! - Supports both grayscale (`encodeGrayToBudget`) and YCbCr 4:2:0 RGB
//!   (`encodeRgbToBudget`) encoding with zero heap allocations
//! - Stateful `RateController` tracking smoothed warm-start quality across
//!   burst/timelapse streams so subsequent frames converge in 1–2 passes

const std = @import("std");
const jpeg = @import("jpeg_encoder.zig");

pub const Error = error{
    InvalidConfig,
    InvalidDimensions,
    SourceTooSmall,
    BudgetUnachievable,
    CorruptOutput,
};

/// Configuration for adaptive JPEG size-budget encoding.
pub const BudgetConfig = struct {
    /// Strict maximum total output byte budget (including `reserved_exif_bytes`).
    target_max_bytes: usize,
    /// Bytes reserved for downstream EXIF APP1 injection (subtracted from JPEG payload cap).
    reserved_exif_bytes: usize = 0,
    /// Lowest acceptable JPEG quality (`1..100`).
    min_quality: u8 = 20,
    /// Highest allowed JPEG quality (`min_quality..100`).
    max_quality: u8 = 95,
    /// Initial probe quality (clamped into `[min_quality, max_quality]`).
    initial_quality: u8 = 82,
    /// Upper bound on encoder invocations per frame (`1..16`; `7` covers 75 levels exactly).
    max_iterations: u8 = 7,

    pub fn validate(self: BudgetConfig, out_cap: usize) Error!usize {
        if (self.min_quality == 0 or self.max_quality > 100 or self.min_quality > self.max_quality) {
            return error.InvalidConfig;
        }
        if (self.max_iterations == 0 or self.max_iterations > 16) return error.InvalidConfig;
        if (self.target_max_bytes <= self.reserved_exif_bytes) return error.InvalidConfig;
        const payload_budget = self.target_max_bytes - self.reserved_exif_bytes;
        const effective_cap = @min(payload_budget, out_cap);
        if (effective_cap < 32) return error.InvalidConfig;
        return effective_cap;
    }
};

/// Outcome of a bounded JPEG size-budget solve.
pub const BudgetResult = struct {
    /// Exact encoded JPEG byte length written into `out[0..encoded_bytes]`.
    encoded_bytes: usize,
    /// Effective payload byte cap (`min(target_max_bytes - reserved_exif_bytes, out.len)`).
    payload_budget_bytes: usize,
    /// Final quality level (`min_quality..max_quality`) emitted into `out`.
    final_quality: u8,
    /// Number of encoder passes executed during the search.
    iterations: u8,
    /// True if the initial quality already satisfied the budget on pass 1.
    first_try_hit: bool,
};

/// Stateful rate controller for burst/timelapse streams that adapts the starting
/// quality hint across consecutive frames using Q8 exponential smoothing.
pub const RateController = struct {
    config: BudgetConfig,
    /// Smoothed quality hint in Q8 fixed-point (`quality * 256`).
    smoothed_q8: u16,
    /// EMA weight for new frame quality (`64` = 25%, `128` = 50%).
    alpha_q8: u16 = 128,
    frames_encoded: u32 = 0,
    total_iterations: u32 = 0,

    pub fn init(cfg: BudgetConfig) Error!RateController {
        _ = try cfg.validate(cfg.target_max_bytes);
        const start_q = std.math.clamp(cfg.initial_quality, cfg.min_quality, cfg.max_quality);
        return .{
            .config = cfg,
            .smoothed_q8 = @as(u16, start_q) << 8,
        };
    }

    pub fn nextInitialQuality(self: RateController) u8 {
        const q: u16 = (self.smoothed_q8 + 128) >> 8;
        return @intCast(std.math.clamp(q, self.config.min_quality, self.config.max_quality));
    }

    pub fn encodeRgb(
        self: *RateController,
        rgb: []const u8,
        width: u16,
        height: u16,
        rgb_stride: usize,
        out: []u8,
    ) Error!BudgetResult {
        var step_cfg = self.config;
        step_cfg.initial_quality = self.nextInitialQuality();
        const res = try encodeRgbToBudget(rgb, width, height, rgb_stride, step_cfg, out);
        self.recordOutcome(res);
        return res;
    }

    pub fn encodeGray(
        self: *RateController,
        luma: []const u8,
        width: u16,
        height: u16,
        stride: usize,
        out: []u8,
    ) Error!BudgetResult {
        var step_cfg = self.config;
        step_cfg.initial_quality = self.nextInitialQuality();
        const res = try encodeGrayToBudget(luma, width, height, stride, step_cfg, out);
        self.recordOutcome(res);
        return res;
    }

    fn recordOutcome(self: *RateController, res: BudgetResult) void {
        const sample_q8: u32 = @as(u32, res.final_quality) << 8;
        const keep_q8: u32 = 256 - self.alpha_q8;
        const blended: u32 = (sample_q8 * self.alpha_q8 + @as(u32, self.smoothed_q8) * keep_q8 + 128) >> 8;
        const min_q8: u32 = @as(u32, self.config.min_quality) << 8;
        const max_q8: u32 = @as(u32, self.config.max_quality) << 8;
        self.smoothed_q8 = @intCast(std.math.clamp(blended, min_q8, max_q8));
        self.frames_encoded +|= 1;
        self.total_iterations +|= res.iterations;
    }
};

/// Encode an RGB888 image as baseline YCbCr 4:2:0 JPEG at the highest quality
/// in `[cfg.min_quality, cfg.max_quality]` that fits within `cfg.target_max_bytes`.
pub fn encodeRgbToBudget(
    rgb: []const u8,
    width: u16,
    height: u16,
    rgb_stride: usize,
    cfg: BudgetConfig,
    out: []u8,
) Error!BudgetResult {
    const budget = try cfg.validate(out.len);
    const Ctx = struct {
        rgb: []const u8,
        width: u16,
        height: u16,
        stride: usize,
        pub fn encode(self: @This(), q: u8, dst: []u8) jpeg.Error!usize {
            return jpeg.encodeRgbYCbCr420(self.rgb, self.width, self.height, self.stride, q, dst);
        }
    };
    return solveBudget(Ctx{ .rgb = rgb, .width = width, .height = height, .stride = rgb_stride }, cfg, budget, out);
}

/// Encode an 8-bit grayscale image as baseline JPEG at the highest quality
/// in `[cfg.min_quality, cfg.max_quality]` that fits within `cfg.target_max_bytes`.
pub fn encodeGrayToBudget(
    luma: []const u8,
    width: u16,
    height: u16,
    stride: usize,
    cfg: BudgetConfig,
    out: []u8,
) Error!BudgetResult {
    const budget = try cfg.validate(out.len);
    const Ctx = struct {
        luma: []const u8,
        width: u16,
        height: u16,
        stride: usize,
        pub fn encode(self: @This(), q: u8, dst: []u8) jpeg.Error!usize {
            return jpeg.encodeGrayscale(self.luma, self.width, self.height, self.stride, q, dst);
        }
    };
    return solveBudget(Ctx{ .luma = luma, .width = width, .height = height, .stride = stride }, cfg, budget, out);
}

fn solveBudget(encoder: anytype, cfg: BudgetConfig, budget: usize, out: []u8) Error!BudgetResult {
    const work_slice = out[0..budget];
    var lo: u8 = cfg.min_quality;
    var hi: u8 = cfg.max_quality;
    var probe_q: u8 = std.math.clamp(cfg.initial_quality, lo, hi);

    var best_q: u8 = 0;
    var best_bytes: usize = 0;
    var last_written_q: u8 = 0;
    var last_written_bytes: usize = 0;
    var iters: u8 = 0;
    var first_try_hit = false;

    while (iters < cfg.max_iterations and lo <= hi) {
        iters += 1;
        const attempt = encoder.encode(probe_q, work_slice);
        if (attempt) |written| {
            last_written_q = probe_q;
            last_written_bytes = written;
            if (written <= budget) {
                if (iters == 1) first_try_hit = true;
                if (probe_q >= best_q) {
                    best_q = probe_q;
                    best_bytes = written;
                }
                if (probe_q == hi) break;
                lo = probe_q + 1;
            } else {
                if (probe_q == lo) break;
                hi = probe_q - 1;
            }
        } else |err| switch (err) {
            error.BufferTooSmall => {
                // Partial encode dirtied `work_slice`; invalidate cached buffer tag.
                last_written_q = 0;
                if (probe_q == lo) break;
                hi = probe_q - 1;
            },
            error.InvalidDimensions => return error.InvalidDimensions,
            error.SourceTooSmall => return error.SourceTooSmall,
            error.InvalidQuality => return error.InvalidConfig,
        }

        if (lo > hi) break;
        probe_q = @intCast((@as(u16, lo) + @as(u16, hi) + 1) / 2);
    }

    // If initial probe overshot and we never tested `min_quality`, try `min_quality` as a floor check.
    if (best_q == 0) {
        if (encoder.encode(cfg.min_quality, work_slice)) |written| {
            iters +|= 1;
            if (written <= budget) {
                best_q = cfg.min_quality;
                best_bytes = written;
                last_written_q = cfg.min_quality;
                last_written_bytes = written;
            }
        } else |err| switch (err) {
            error.BufferTooSmall => return error.BudgetUnachievable,
            error.InvalidDimensions => return error.InvalidDimensions,
            error.SourceTooSmall => return error.SourceTooSmall,
            error.InvalidQuality => return error.InvalidConfig,
        }
    }

    if (best_q == 0 or best_bytes == 0) return error.BudgetUnachievable;

    // Ensure `out[0..best_bytes]` holds the exact winning `best_q` bitstream (if a later higher probe failed).
    if (last_written_q != best_q) {
        const final_written = encoder.encode(best_q, work_slice) catch return error.BudgetUnachievable;
        best_bytes = final_written;
    } else {
        best_bytes = last_written_bytes;
    }

    if (best_bytes < 4 or out[0] != 0xFF or out[1] != 0xD8 or out[best_bytes - 2] != 0xFF or out[best_bytes - 1] != 0xD9) {
        return error.CorruptOutput;
    }

    return .{
        .encoded_bytes = best_bytes,
        .payload_budget_bytes = budget,
        .final_quality = best_q,
        .iterations = iters,
        .first_try_hit = first_try_hit,
    };
}

fn fillDetailedRgb(buf: []u8, width: u16, height: u16) void {
    var s: u32 = 0x1357_9BDF;
    for (0..height) |y| {
        for (0..width) |x| {
            s = s *% 1664525 +% 1013904223;
            const idx = (y * width + x) * 3;
            buf[idx + 0] = @truncate((s >> 16) ^ @as(u32, @intCast((x * 7) & 0xFF)));
            buf[idx + 1] = @truncate((s >> 20) ^ @as(u32, @intCast((y * 11) & 0xFF)));
            buf[idx + 2] = @truncate((s >> 24) ^ @as(u32, @intCast(((x + y) * 5) & 0xFF)));
        }
    }
}

test "jpeg_budget bisects down from oversized Q=95 to fit tight byte budget with valid SOI/EOI" {
    const w: u16 = 32;
    const h: u16 = 32;
    var rgb: [w * h * 3]u8 = undefined;
    fillDetailedRgb(&rgb, w, h);

    var probe_buf: [8192]u8 = undefined;
    const hi_size = try jpeg.encodeRgbYCbCr420(&rgb, w, h, w * 3, 95, &probe_buf);
    const lo_size = try jpeg.encodeRgbYCbCr420(&rgb, w, h, w * 3, 20, &probe_buf);
    try std.testing.expect(hi_size > lo_size);

    // Choose a target strictly between lo_size and hi_size so bisection MUST search.
    const mid_budget = lo_size + (hi_size - lo_size) / 2;
    var out: [8192]u8 = undefined;
    const res = try encodeRgbToBudget(&rgb, w, h, w * 3, .{
        .target_max_bytes = mid_budget + 128,
        .reserved_exif_bytes = 128,
        .min_quality = 20,
        .max_quality = 95,
        .initial_quality = 95,
        .max_iterations = 8,
    }, &out);

    try std.testing.expect(!res.first_try_hit);
    try std.testing.expectEqual(mid_budget, res.payload_budget_bytes);
    try std.testing.expect(res.encoded_bytes <= mid_budget);
    try std.testing.expect(res.final_quality >= 20 and res.final_quality < 95);
    try std.testing.expectEqual(@as(u8, 0xFF), out[0]);
    try std.testing.expectEqual(@as(u8, 0xD8), out[1]);
    try std.testing.expectEqual(@as(u8, 0xFF), out[res.encoded_bytes - 2]);
    try std.testing.expectEqual(@as(u8, 0xD9), out[res.encoded_bytes - 1]);
}

test "jpeg_budget returns BudgetUnachievable when even min_quality overflows" {
    const w: u16 = 32;
    const h: u16 = 32;
    var luma: [w * h]u8 = undefined;
    for (0..luma.len) |i| luma[i] = @truncate((i * 73) ^ (i >> 3));

    var out: [512]u8 = undefined;
    try std.testing.expectError(error.BudgetUnachievable, encodeGrayToBudget(&luma, w, h, w, .{
        .target_max_bytes = 200,
        .min_quality = 30,
        .max_quality = 90,
        .initial_quality = 80,
    }, &out));
}

test "jpeg_budget RateController adapts warm-start quality across burst frames" {
    const w: u16 = 32;
    const h: u16 = 32;
    var rgb: [w * h * 3]u8 = undefined;
    fillDetailedRgb(&rgb, w, h);

    var probe_buf: [8192]u8 = undefined;
    const hi_size = try jpeg.encodeRgbYCbCr420(&rgb, w, h, w * 3, 95, &probe_buf);
    const lo_size = try jpeg.encodeRgbYCbCr420(&rgb, w, h, w * 3, 20, &probe_buf);
    const budget = lo_size + (hi_size - lo_size) / 3;

    var rc = try RateController.init(.{
        .target_max_bytes = budget,
        .min_quality = 20,
        .max_quality = 95,
        .initial_quality = 95,
        .max_iterations = 8,
    });

    var out: [8192]u8 = undefined;
    const r0 = try rc.encodeRgb(&rgb, w, h, w * 3, &out);
    try std.testing.expect(r0.encoded_bytes <= budget);
    try std.testing.expect(rc.nextInitialQuality() < 95);

    const r1 = try rc.encodeRgb(&rgb, w, h, w * 3, &out);
    try std.testing.expect(r1.encoded_bytes <= budget);
    try std.testing.expectEqual(@as(u32, 2), rc.frames_encoded);
}
