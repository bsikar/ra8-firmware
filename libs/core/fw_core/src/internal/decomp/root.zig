//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig decompression policy and budget module.

pub const policy = @import("decomp_policy");
pub const ratio = @import("decomp_ratio");
pub const budget = @import("decomp_budget");
pub const zip_eocd = @import("decomp_zip_eocd");
const err = @import("err");

pub const Limits = policy.Limits;
pub const Budget = budget.Budget;
pub const Breach = budget.Breach;
pub const defaults = policy.defaults;

pub fn defaultLimits() Limits {
    return policy.default();
}

pub fn checkDeclared(limits: Limits, comp_size: u64, out_size: u64) Breach!void {
    return budget.checkDeclared(limits, comp_size, out_size);
}

pub fn breachToCode(breach: Breach) err.ra8_err_t {
    return switch (breach) {
        error.OutputCap => err.k_ra8_err_decomp_output_cap,
        error.Ratio => err.k_ra8_err_decomp_ratio,
        error.Entries => err.k_ra8_err_decomp_entries,
        error.Iterations => err.k_ra8_err_decomp_iterations,
        error.Depth => err.k_ra8_err_decomp_depth,
    };
}

pub fn budgetInit(tracker: *Budget, limits: ?*const Limits) err.ra8_err_t {
    tracker.* = .{};
    const bound = limits orelse {
        tracker.limits = policy.default();
        return err.k_ra8_ok;
    };
    if (!bound.usable()) return err.k_ra8_err_invalid_arg;
    tracker.limits = bound.*;
    return err.k_ra8_ok;
}

pub fn budgetChargeOutput(tracker: *Budget, in_total: u64, out_delta: u64) err.ra8_err_t {
    tracker.chargeOutput(in_total, out_delta) catch |breach| return breachToCode(breach);
    return err.k_ra8_ok;
}

pub fn budgetChargeEntry(tracker: *Budget) err.ra8_err_t {
    tracker.chargeEntry() catch |breach| return breachToCode(breach);
    return err.k_ra8_ok;
}

pub fn budgetChargeIter(tracker: *Budget) err.ra8_err_t {
    tracker.chargeIter() catch |breach| return breachToCode(breach);
    return err.k_ra8_ok;
}

pub fn checkDeclaredCode(limits: *const Limits, comp_size: u64, out_size: u64) err.ra8_err_t {
    budget.checkDeclared(limits.*, comp_size, out_size) catch |breach| return breachToCode(breach);
    return err.k_ra8_ok;
}

pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

const Bridge = struct {
    read: ReadFn,
    ctx: ?*anyopaque,

    fn call(opaque_self: ?*anyopaque, dst: []u8, offset: u64) usize {
        const raw = opaque_self orelse return 0;
        const self: *const Bridge = @ptrCast(@alignCast(raw));
        return self.read(self.ctx, offset, dst.ptr, dst.len);
    }
};

pub fn zipEntryPreflight(read: ?ReadFn, ctx: ?*anyopaque, archive_size: u64) err.ra8_err_t {
    const callback = read orelse return err.k_ra8_err_null_ptr;
    var bridge = Bridge{ .read = callback, .ctx = ctx };
    var scratch: [zip_eocd.scratch_bytes]u8 = undefined;
    const reader = zip_eocd.Reader{ .ctx = &bridge, .read = Bridge.call };
    return switch (zip_eocd.preflight(reader, archive_size, &scratch, policy.defaults.max_entries)) {
        .inconclusive => err.k_ra8_ok,
        .over_entry_cap => err.k_ra8_err_decomp_entries,
    };
}

pub const abi = struct {
    pub extern fn ra8_decomp_limits_default() callconv(.c) Limits;
    pub extern fn ra8_decomp_check_declared(limits: ?*const Limits, comp_size: u64, out_size: u64) callconv(.c) u16;
    pub extern fn ra8_decomp_zip_entry_preflight(read: ?ReadFn, ctx: ?*anyopaque, archive_size: u64) callconv(.c) u16;
};
