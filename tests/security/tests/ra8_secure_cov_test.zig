// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_secure_cov.c`.
//! Verifies constant-time comparison and volatile memory zeroization via the C ABI.

const std = @import("std");
const c = @import("c");

const k_t_ref_b4: u8 = 5;
const k_t_ref_b6: u8 = 7;
const k_t_mismatch_val: u8 = 0xFF;
const k_ct_buf_len: usize = 8;

test "ra8_ct_equal: equal buffers + zero length" {
    const a = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const b = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expect(c.ra8_ct_equal(&a, &b, k_ct_buf_len));
    try std.testing.expect(c.ra8_ct_equal(&a, &b, 0));
}

test "ra8_ct_equal: difference at first/middle/last byte" {
    const a = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };

    var first = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    first[0] = k_t_mismatch_val;
    try std.testing.expect(!c.ra8_ct_equal(&a, &first, k_ct_buf_len));

    var middle = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    middle[4] = k_t_mismatch_val;
    try std.testing.expect(!c.ra8_ct_equal(&a, &middle, k_ct_buf_len));

    var last = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    last[k_ct_buf_len - 1] = k_t_mismatch_val;
    try std.testing.expect(!c.ra8_ct_equal(&a, &last, k_ct_buf_len));
}

test "ra8_ct_equal: NULL pointer guards" {
    const buf: [k_ct_buf_len]u8 = @splat(0);
    try std.testing.expect(!c.ra8_ct_equal(null, &buf, k_ct_buf_len));
    try std.testing.expect(!c.ra8_ct_equal(&buf, null, k_ct_buf_len));
}

test "ra8_secure_memzero: clears buffer + NULL/zero-length guards" {
    var buf = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    const zero: [k_ct_buf_len]u8 = @splat(0);
    c.ra8_secure_memzero(&buf, k_ct_buf_len);
    try std.testing.expect(c.ra8_ct_equal(&buf, &zero, k_ct_buf_len));

    var partial = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    c.ra8_secure_memzero(&partial, 4);
    try std.testing.expectEqual(@as(u8, 0), partial[0]);
    try std.testing.expectEqual(@as(u8, 0), partial[3]);
    try std.testing.expectEqual(@as(u8, 5), partial[4]);
    try std.testing.expectEqual(@as(u8, 8), partial[k_ct_buf_len - 1]);

    c.ra8_secure_memzero(null, k_ct_buf_len);
    const orig = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var unchanged = [_]u8{ 1, 2, 3, 4, k_t_ref_b4, 6, k_t_ref_b6, 8 };
    c.ra8_secure_memzero(&unchanged, 0);
    try std.testing.expect(c.ra8_ct_equal(&unchanged, &orig, k_ct_buf_len));
}
