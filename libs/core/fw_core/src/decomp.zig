//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig decompression-bomb budget and preflight unit (zero `export fn`,
//! zero `extern fn`).

pub const policy = @import("decomp_policy");
pub const budget = @import("decomp_budget");
pub const zip = @import("decomp_zip_eocd");

pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
    pub const decomp_output: u16 = 0xD01;
    pub const decomp_ratio: u16 = 0xD02;
    pub const decomp_entries: u16 = 0xD03;
    pub const decomp_depth: u16 = 0xD04;
    pub const decomp_iters: u16 = 0xD05;
};

pub const ErrLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
pub var err_log_hook: ?ErrLogFn = null;

const tag: [*:0]const u8 = "decomp";

fn rejectNull(message: [*:0]const u8) u16 {
    if (err_log_hook) |cb| cb(tag, message);
    return err.null_ptr;
}

fn errorFor(breach: budget.Breach) u16 {
    return switch (breach) {
        error.OutputCap => err.decomp_output,
        error.Ratio => err.decomp_ratio,
        error.Entries => err.decomp_entries,
        error.Depth => err.decomp_depth,
        error.Iterations => err.decomp_iters,
    };
}

pub fn limitsDefault() policy.Limits {
    return policy.default();
}

pub fn budgetInit(b: ?*budget.Budget, limits: ?*const policy.Limits) u16 {
    const tracker = b orelse return rejectNull("budget init: null budget");
    tracker.* = .{};
    const bound = limits orelse {
        tracker.limits = policy.default();
        return err.ok;
    };
    if (!bound.usable()) return err.invalid_arg;
    tracker.limits = bound.*;
    return err.ok;
}

pub fn budgetChargeOutput(b: ?*budget.Budget, in_total: u64, out_delta: u64) u16 {
    const tracker = b orelse return rejectNull("charge output: null budget");
    tracker.chargeOutput(in_total, out_delta) catch |breach| return errorFor(breach);
    return err.ok;
}

pub fn budgetChargeEntry(b: ?*budget.Budget) u16 {
    const tracker = b orelse return rejectNull("charge entry: null budget");
    tracker.chargeEntry() catch |breach| return errorFor(breach);
    return err.ok;
}

pub fn budgetChargeIter(b: ?*budget.Budget) u16 {
    const tracker = b orelse return rejectNull("charge iter: null budget");
    tracker.chargeIter() catch |breach| return errorFor(breach);
    return err.ok;
}

pub fn budgetEnter(b: ?*budget.Budget) u16 {
    const tracker = b orelse return rejectNull("enter: null budget");
    tracker.enter() catch |breach| return errorFor(breach);
    return err.ok;
}

pub fn budgetLeave(b: ?*budget.Budget) void {
    const tracker = b orelse return;
    tracker.leave();
}

pub fn checkDeclared(limits: ?*const policy.Limits, comp_size: u64, out_size: u64) u16 {
    const bound = limits orelse return rejectNull("check declared: null limits");
    budget.checkDeclared(bound.*, comp_size, out_size) catch |breach| return errorFor(breach);
    return err.ok;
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

pub fn zipEntryPreflight(read: ?ReadFn, ctx: ?*anyopaque, archive_size: u64) u16 {
    const callback = read orelse return rejectNull("zip preflight: null reader");
    var bridge = Bridge{ .read = callback, .ctx = ctx };
    var scratch: [zip.scratch_bytes]u8 = undefined;
    const reader = zip.Reader{ .ctx = &bridge, .read = Bridge.call };
    return switch (zip.preflight(reader, archive_size, &scratch, policy.defaults.max_entries)) {
        .inconclusive => err.ok,
        .over_entry_cap => err.decomp_entries,
    };
}
