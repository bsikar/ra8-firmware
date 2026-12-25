//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding decompression-limits policy and budget tracker mirroring
//! `libs/core/fw_core/src/internal/decomp/{policy,budget,ratio}.zig`.
//! Enforces output cap, expansion-ratio cap (with additive grace), and loop
//! iteration cap, plus optional external charge hooks for C/unarch integration.

const std = @import("std");

/// Owner-approved default bounds matching `ra8_decomp_limits_default()`.
pub const defaults = struct {
    pub const max_output_bytes: u64 = 64 * 1024 * 1024;
    pub const max_ratio: u32 = 1024;
    pub const ratio_grace_bytes: u32 = 64 * 1024;
    pub const max_iterations: u32 = 1024 * 1024;
};

/// Resource caps enforced during XZ decoding.
pub const Limits = struct {
    max_output_bytes: u64 = defaults.max_output_bytes,
    max_ratio: u32 = defaults.max_ratio,
    ratio_grace_bytes: u32 = defaults.ratio_grace_bytes,
    max_iterations: u32 = defaults.max_iterations,

    /// Reject zero caps (configuration bug: zero is ambiguous, not unlimited).
    pub fn usable(self: Limits) bool {
        if (self.max_output_bytes == 0) return false;
        if (self.max_ratio == 0) return false;
        if (self.ratio_grace_bytes == 0) return false;
        return self.max_iterations != 0;
    }
};

pub const Breach = error{
    InvalidLimits,
    OutputCapExceeded,
    RatioExceeded,
    IterationBudgetExceeded,
};

/// Optional external charge hook for integrating with an outer budget owner
/// (e.g. `ra8_decomp_budget_t` in `unarch_xz`).
pub const ChargeHook = struct {
    ctx: ?*anyopaque = null,
    on_iter: ?*const fn (ctx: ?*anyopaque) Breach!void = null,
    on_output: ?*const fn (ctx: ?*anyopaque, in_total: u64, out_delta: u64) Breach!void = null,
};

/// Maximum permitted output at `in_total` compressed bytes:
/// `in_total * max_ratio + ratio_grace_bytes` (saturating to `maxInt(u64)`).
pub fn ratioBound(limits: Limits, in_total: u64) u64 {
    const scaled = std.math.mul(u64, in_total, @as(u64, limits.max_ratio)) catch std.math.maxInt(u64);
    return std.math.add(u64, scaled, @as(u64, limits.ratio_grace_bytes)) catch std.math.maxInt(u64);
}

/// Stateful per-stream decompression budget tracker.
pub const Budget = struct {
    limits: Limits = .{},
    hook: ChargeHook = .{},
    in_bytes: u64 = 0,
    out_bytes: u64 = 0,
    iters: u32 = 0,

    pub fn init(limits: Limits, hook: ChargeHook) Breach!Budget {
        if (!limits.usable()) return error.InvalidLimits;
        return .{
            .limits = limits,
            .hook = hook,
        };
    }

    /// Charge one decode-loop turn against the iteration cap.
    pub fn chargeIter(self: *Budget) Breach!void {
        if (self.hook.on_iter) |f| {
            try f(self.hook.ctx);
        }
        if (self.iters >= self.limits.max_iterations) {
            return error.IterationBudgetExceeded;
        }
        self.iters += 1;
    }

    /// Charge newly produced output bytes against the output cap and ratio bound.
    pub fn chargeOutput(self: *Budget, in_total: u64, out_delta: u64) Breach!void {
        if (self.hook.on_output) |f| {
            try f(self.hook.ctx, in_total, out_delta);
        }
        self.out_bytes = std.math.add(u64, self.out_bytes, out_delta) catch std.math.maxInt(u64);
        self.in_bytes = in_total;
        if (self.out_bytes > self.limits.max_output_bytes) {
            return error.OutputCapExceeded;
        }
        if (self.out_bytes > ratioBound(self.limits, in_total)) {
            return error.RatioExceeded;
        }
    }

    /// Pre-check a header-declared block uncompressed size before decoding.
    pub fn checkDeclaredOutput(self: *const Budget, declared_uncompressed: u64) Breach!void {
        const projected = std.math.add(u64, self.out_bytes, declared_uncompressed) catch std.math.maxInt(u64);
        if (projected > self.limits.max_output_bytes) {
            return error.OutputCapExceeded;
        }
    }
};

test "budget: Limits.usable rejects zero caps and ratioBound saturates without overflow" {
    const testing = std.testing;
    try testing.expect((Limits{}).usable());
    try testing.expect(!(Limits{ .max_output_bytes = 0 }).usable());
    try testing.expect(!(Limits{ .max_ratio = 0 }).usable());
    try testing.expect(!(Limits{ .ratio_grace_bytes = 0 }).usable());
    try testing.expect(!(Limits{ .max_iterations = 0 }).usable());

    const lim = Limits{ .max_output_bytes = 1024, .max_ratio = 4, .ratio_grace_bytes = 16, .max_iterations = 8 };
    try testing.expectEqual(@as(u64, 56), ratioBound(lim, 10));
    try testing.expectEqual(std.math.maxInt(u64), ratioBound(lim, std.math.maxInt(u64)));
}

test "budget: chargeIter, chargeOutput, and checkDeclaredOutput enforce caps" {
    const testing = std.testing;
    try testing.expectError(error.InvalidLimits, Budget.init(.{ .max_ratio = 0 }, .{}));

    var b = try Budget.init(.{
        .max_output_bytes = 100,
        .max_ratio = 2,
        .ratio_grace_bytes = 10,
        .max_iterations = 2,
    }, .{});
    try b.chargeIter();
    try b.chargeIter();
    try testing.expectError(error.IterationBudgetExceeded, b.chargeIter());

    try b.checkDeclaredOutput(100);
    try testing.expectError(error.OutputCapExceeded, b.checkDeclaredOutput(101));

    try b.chargeOutput(10, 30);
    try testing.expectError(error.RatioExceeded, b.chargeOutput(10, 1));
    try testing.expectError(error.OutputCapExceeded, b.chargeOutput(100, 70));
}

test "budget: ChargeHook propagates external breaches before local state updates" {
    const testing = std.testing;
    const Hooks = struct {
        var iter_hits: u32 = 0;
        fn onIter(_: ?*anyopaque) Breach!void {
            iter_hits += 1;
            return error.IterationBudgetExceeded;
        }
        fn onOutput(_: ?*anyopaque, _: u64, _: u64) Breach!void {
            return error.RatioExceeded;
        }
    };
    Hooks.iter_hits = 0;
    var b = try Budget.init(.{}, .{ .on_iter = Hooks.onIter, .on_output = Hooks.onOutput });
    try testing.expectError(error.IterationBudgetExceeded, b.chargeIter());
    try testing.expectEqual(@as(u32, 1), Hooks.iter_hits);
    try testing.expectEqual(@as(u32, 0), b.iters);
    try testing.expectError(error.RatioExceeded, b.chargeOutput(1, 1));
    try testing.expectEqual(@as(u64, 0), b.out_bytes);
}
