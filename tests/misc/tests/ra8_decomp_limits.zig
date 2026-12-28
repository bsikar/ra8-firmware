// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `fw_core.decomp`.

const std = @import("std");
const c = @import("misc_part1_api");
const fw_core = @import("fw_core");
const decomp = fw_core.decomp;

const td_cap: u32 = 1000;
const td_ratio: u32 = 4;
const td_grace: u32 = 10;
const td_entries: u32 = 3;
const td_iters: u32 = 2;
const td_depth: u8 = 1;

const TdZipSource = struct {
    bytes: []const u8,
    short_read: bool = false,
};

fn tight() decomp.Limits {
    return .{
        .max_output_bytes = td_cap,
        .max_ratio = td_ratio,
        .ratio_grace_bytes = td_grace,
        .max_entries = td_entries,
        .max_iterations = td_iters,
        .max_depth = td_depth,
    };
}

fn budgetInit(b: ?*decomp.Budget, limits: ?*const decomp.Limits) c.Ra8Err {
    const tracker = b orelse return c.k_ra8_err_null_ptr;
    return decomp.budgetInit(tracker, limits);
}

fn budgetChargeOutput(b: ?*decomp.Budget, in_total: u64, out_delta: u64) c.Ra8Err {
    const tracker = b orelse return c.k_ra8_err_null_ptr;
    return decomp.budgetChargeOutput(tracker, in_total, out_delta);
}

fn budgetChargeEntry(b: ?*decomp.Budget) c.Ra8Err {
    const tracker = b orelse return c.k_ra8_err_null_ptr;
    return decomp.budgetChargeEntry(tracker);
}

fn budgetChargeIter(b: ?*decomp.Budget) c.Ra8Err {
    const tracker = b orelse return c.k_ra8_err_null_ptr;
    return decomp.budgetChargeIter(tracker);
}

fn budgetEnter(b: ?*decomp.Budget) c.Ra8Err {
    const tracker = b orelse return c.k_ra8_err_null_ptr;
    tracker.enter() catch |breach| return decomp.breachToCode(breach);
    return c.k_ra8_ok;
}

fn budgetLeave(b: ?*decomp.Budget) void {
    const tracker = b orelse return;
    tracker.leave();
}

fn checkDeclared(limits: ?*const decomp.Limits, comp_size: u64, out_size: u64) c.Ra8Err {
    const lim = limits orelse return c.k_ra8_err_null_ptr;
    return decomp.checkDeclaredCode(lim, comp_size, out_size);
}

fn zipRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) usize {
    if (ctx == null or buf == null or offset > std.math.maxInt(usize)) {
        return 0;
    }
    const source: *const TdZipSource = @ptrCast(@alignCast(ctx.?));
    const at: usize = @intCast(offset);
    if (at > source.bytes.len or len > (source.bytes.len - at)) {
        return 0;
    }
    const transferred = if (source.short_read and len > 0) len - 1 else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    @memcpy(dst[0..transferred], source.bytes[at..][0..transferred]);
    return transferred;
}

fn buildEocd(eocd: *[22]u8, entries: u16, comment_bytes: u16) void {
    @memset(eocd, 0);
    eocd[0] = 0x50;
    eocd[1] = 0x4B;
    eocd[2] = 0x05;
    eocd[3] = 0x06;
    eocd[10] = @truncate(entries);
    eocd[11] = @truncate(entries >> 8);
    eocd[20] = @truncate(comment_bytes);
    eocd[21] = @truncate(comment_bytes >> 8);
}

test "decomp: default policy populated + binds" {
    const lim = decomp.defaultLimits();
    try std.testing.expectEqual(@as(u64, decomp.defaults.output_bytes), lim.max_output_bytes);
    try std.testing.expectEqual(decomp.defaults.max_ratio, lim.max_ratio);
    try std.testing.expectEqual(decomp.defaults.ratio_grace, lim.ratio_grace_bytes);
    try std.testing.expectEqual(decomp.defaults.max_entries, lim.max_entries);
    try std.testing.expectEqual(decomp.defaults.max_iters, lim.max_iterations);
    try std.testing.expectEqual(decomp.defaults.max_depth, lim.max_depth);

    var b: decomp.Budget = .{};
    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));
    try std.testing.expectEqual(@as(u32, 0), b.entries);

    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, null));
    try std.testing.expectEqual(@as(u64, decomp.defaults.output_bytes), b.limits.max_output_bytes);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, budgetInit(null, &lim));
}

test "decomp: zero-field policies rejected" {
    var b: decomp.Budget = .{};

    var lim = tight();
    lim.max_output_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));

    lim = tight();
    lim.max_ratio = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));

    lim = tight();
    lim.ratio_grace_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));

    lim = tight();
    lim.max_entries = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));

    lim = tight();
    lim.max_iterations = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));

    lim = tight();
    lim.max_depth = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, budgetInit(&b, &lim));
}

test "decomp: output cap + ratio bound fire exactly" {
    const lim = tight();
    var b: decomp.Budget = .{};
    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, budgetChargeOutput(null, 0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, budgetChargeOutput(&b, 100, 410));
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, budgetChargeOutput(&b, 100, 1));

    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));
    try std.testing.expectEqual(c.k_ra8_ok, budgetChargeOutput(&b, 500, td_cap));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        budgetChargeOutput(&b, 500, 1),
    );
}

test "decomp: hostile 64-bit values saturate, never wrap" {
    const lim = tight();
    var b: decomp.Budget = .{};

    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));
    try std.testing.expectEqual(c.k_ra8_ok, budgetChargeOutput(&b, 8, 8));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        budgetChargeOutput(&b, 8, std.math.maxInt(u64) - 2),
    );

    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        budgetChargeOutput(&b, std.math.maxInt(u64) / 2, td_cap),
    );

    var one = tight();
    one.max_ratio = 1;
    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &one));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        budgetChargeOutput(&b, std.math.maxInt(u64) - 2, td_cap),
    );
}

test "decomp: entry / iteration / depth budgets fire" {
    const lim = tight();
    var b: decomp.Budget = .{};
    try std.testing.expectEqual(c.k_ra8_ok, budgetInit(&b, &lim));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, budgetChargeEntry(null));
    for (0..td_entries) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, budgetChargeEntry(&b));
    }
    try std.testing.expectEqual(c.k_ra8_err_decomp_entries, budgetChargeEntry(&b));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, budgetChargeIter(null));
    for (0..td_iters) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, budgetChargeIter(&b));
    }
    try std.testing.expectEqual(c.k_ra8_err_decomp_iterations, budgetChargeIter(&b));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, budgetEnter(null));
    try std.testing.expectEqual(c.k_ra8_ok, budgetEnter(&b));
    try std.testing.expectEqual(c.k_ra8_err_decomp_depth, budgetEnter(&b));
    budgetLeave(&b);
    try std.testing.expectEqual(@as(u8, 0), b.depth);
    budgetLeave(&b);
    try std.testing.expectEqual(@as(u8, 0), b.depth);
    budgetLeave(null);
}

test "decomp: declared-size header check" {
    const lim = tight();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, checkDeclared(null, 1, 1));
    try std.testing.expectEqual(c.k_ra8_ok, checkDeclared(&lim, 100, 300));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        checkDeclared(&lim, 100, @as(u64, td_cap) + 1),
    );
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, checkDeclared(&lim, 10, 60));
}

test "decomp: ZIP entry preflight boundaries + fallback" {
    var bytes: [25]u8 = @splat(0);
    buildEocd(bytes[0..22], @intCast(decomp.defaults.max_entries), 0);
    var source: TdZipSource = .{ .bytes = bytes[0..22], .short_read = false };

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        decomp.zipEntryPreflight(null, &source, 22),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        decomp.zipEntryPreflight(zipRead, &source, 21),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        decomp.zipEntryPreflight(zipRead, &source, 22),
    );

    buildEocd(bytes[0..22], @intCast(decomp.defaults.max_entries + 1), 0);
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_entries,
        decomp.zipEntryPreflight(zipRead, &source, 22),
    );

    buildEocd(bytes[0..22], std.math.maxInt(u16), 3);
    source.bytes = bytes[0..];
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_entries,
        decomp.zipEntryPreflight(zipRead, &source, bytes.len),
    );

    bytes[20] = 2;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        decomp.zipEntryPreflight(zipRead, &source, bytes.len),
    );

    bytes[20] = 3;
    source.short_read = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        decomp.zipEntryPreflight(zipRead, &source, bytes.len),
    );
}
