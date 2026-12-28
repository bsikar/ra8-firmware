// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_api");

test "rsip sha256_update data span (MC/DC)" {
    const data: u8 = 0;
    var ctx = std.mem.zeroes(c.Ra8RsipSha256Ctx);
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&ctx));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_update(&ctx, @ptrCast(&data), 1));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_update(&ctx, null, 0));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_null_ptr), c.ra8_rsip_sha256_update(&ctx, null, 1));
}

test "rsip sha256_update length overflow (MC/DC)" {
    const max_bytes: u64 = std.math.maxInt(u64) / 8;
    const data: u8 = 0;
    var below = std.mem.zeroes(c.Ra8RsipSha256Ctx);
    var at = std.mem.zeroes(c.Ra8RsipSha256Ctx);
    var above = std.mem.zeroes(c.Ra8RsipSha256Ctx);

    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&below));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&at));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&above));

    below.total_bytes = max_bytes - 1;
    at.total_bytes = max_bytes;
    above.total_bytes = max_bytes + 1;

    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_update(&below, @ptrCast(&data), 1));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_size), c.ra8_rsip_sha256_update(&at, @ptrCast(&data), 1));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_size), c.ra8_rsip_sha256_update(&above, @ptrCast(&data), 1));
}

test "rsip sha256_update partial block loop (MC/DC)" {
    const data: u8 = 0;
    var empty = std.mem.zeroes(c.Ra8RsipSha256Ctx);
    var partial = std.mem.zeroes(c.Ra8RsipSha256Ctx);

    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&empty));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_init(&partial));
    partial.used = 1;

    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_update(&empty, @ptrCast(&data), 1));
    try testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_rsip_sha256_update(&partial, @ptrCast(&data), 1));
    try testing.expectEqual(@as(u32, 2), partial.used);
}
