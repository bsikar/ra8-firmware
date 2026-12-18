// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_decomp_limits.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_td_cap: u32 = 1000;
const k_td_ratio: u32 = 4;
const k_td_grace: u32 = 10;
const k_td_entries: u32 = 3;
const k_td_iters: u32 = 2;
const k_td_depth: u8 = 1;

const TdZipSource = struct {
    bytes: []const u8,
    short_read: bool = false,
};

fn internalTight() c.ra8_decomp_limits_t {
    var lim = std.mem.zeroes(c.ra8_decomp_limits_t);
    lim.max_output_bytes = k_td_cap;
    lim.max_ratio = k_td_ratio;
    lim.ratio_grace_bytes = k_td_grace;
    lim.max_entries = k_td_entries;
    lim.max_iterations = k_td_iters;
    lim.max_depth = k_td_depth;
    return lim;
}

fn internalZipRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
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

fn internalBuildEocd(eocd: *[22]u8, entries: u16, comment_bytes: u16) void {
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
    const lim = c.ra8_decomp_limits_default();
    try std.testing.expectEqual(@as(u64, c.k_ra8_decomp_def_output_bytes), lim.max_output_bytes);
    try std.testing.expectEqual(c.k_ra8_decomp_def_max_ratio, lim.max_ratio);
    try std.testing.expectEqual(c.k_ra8_decomp_def_ratio_grace, lim.ratio_grace_bytes);
    try std.testing.expectEqual(c.k_ra8_decomp_def_max_entries, lim.max_entries);
    try std.testing.expectEqual(c.k_ra8_decomp_def_max_iters, lim.max_iterations);
    try std.testing.expectEqual(c.k_ra8_decomp_def_max_depth, lim.max_depth);

    var b = std.mem.zeroes(c.ra8_decomp_budget_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));
    try std.testing.expectEqual(@as(u32, 0), b.entries);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, null));
    try std.testing.expectEqual(@as(u64, c.k_ra8_decomp_def_output_bytes), b.limits.max_output_bytes);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_budget_init(null, &lim));
}

test "decomp: zero-field policies rejected" {
    var b = std.mem.zeroes(c.ra8_decomp_budget_t);

    var lim = internalTight();
    lim.max_output_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));

    lim = internalTight();
    lim.max_ratio = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));

    lim = internalTight();
    lim.ratio_grace_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));

    lim = internalTight();
    lim.max_entries = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));

    lim = internalTight();
    lim.max_iterations = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));

    lim = internalTight();
    lim.max_depth = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_decomp_budget_init(&b, &lim));
}

test "decomp: output cap + ratio bound fire exactly" {
    const lim = internalTight();
    var b = std.mem.zeroes(c.ra8_decomp_budget_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_budget_charge_output(null, 0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_charge_output(&b, 100, 410));
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, c.ra8_decomp_budget_charge_output(&b, 100, 1));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_charge_output(&b, 500, k_td_cap));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        c.ra8_decomp_budget_charge_output(&b, 500, 1),
    );
}

test "decomp: hostile 64-bit values saturate, never wrap" {
    const lim = internalTight();
    var b = std.mem.zeroes(c.ra8_decomp_budget_t);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_charge_output(&b, 8, 8));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        c.ra8_decomp_budget_charge_output(&b, 8, std.math.maxInt(u64) - 2),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_budget_charge_output(&b, std.math.maxInt(u64) / 2, k_td_cap),
    );

    var one = internalTight();
    one.max_ratio = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &one));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_budget_charge_output(&b, std.math.maxInt(u64) - 2, k_td_cap),
    );
}

test "decomp: entry / iteration / depth budgets fire" {
    const lim = internalTight();
    var b = std.mem.zeroes(c.ra8_decomp_budget_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_init(&b, &lim));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_budget_charge_entry(null));
    for (0..k_td_entries) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_charge_entry(&b));
    }
    try std.testing.expectEqual(c.k_ra8_err_decomp_entries, c.ra8_decomp_budget_charge_entry(&b));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_budget_charge_iter(null));
    for (0..k_td_iters) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_charge_iter(&b));
    }
    try std.testing.expectEqual(c.k_ra8_err_decomp_iterations, c.ra8_decomp_budget_charge_iter(&b));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_budget_enter(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_budget_enter(&b));
    try std.testing.expectEqual(c.k_ra8_err_decomp_depth, c.ra8_decomp_budget_enter(&b));
    c.ra8_decomp_budget_leave(&b);
    try std.testing.expectEqual(@as(u8, 0), b.depth);
    c.ra8_decomp_budget_leave(&b);
    try std.testing.expectEqual(@as(u8, 0), b.depth);
    c.ra8_decomp_budget_leave(null);
}

test "decomp: declared-size header check" {
    const lim = internalTight();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_decomp_check_declared(null, 1, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_decomp_check_declared(&lim, 100, 300));
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_output_cap,
        c.ra8_decomp_check_declared(&lim, 100, @as(u64, k_td_cap) + 1),
    );
    try std.testing.expectEqual(c.k_ra8_err_decomp_ratio, c.ra8_decomp_check_declared(&lim, 10, 60));
}

test "decomp: ZIP entry preflight boundaries + fallback" {
    var bytes: [25]u8 = @splat(0);
    internalBuildEocd(bytes[0..22], @intCast(c.k_ra8_decomp_def_max_entries), 0);
    var source: TdZipSource = .{ .bytes = bytes[0..22], .short_read = false };

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_decomp_zip_entry_preflight(null, &source, 22),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, 21),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, 22),
    );

    internalBuildEocd(bytes[0..22], @intCast(c.k_ra8_decomp_def_max_entries + 1), 0);
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_entries,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, 22),
    );

    internalBuildEocd(bytes[0..22], std.math.maxInt(u16), 3);
    source.bytes = bytes[0..];
    try std.testing.expectEqual(
        c.k_ra8_err_decomp_entries,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, bytes.len),
    );

    bytes[20] = 2;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, bytes.len),
    );

    bytes[20] = 3;
    source.short_read = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decomp_zip_entry_preflight(internalZipRead, &source, bytes.len),
    );
}
