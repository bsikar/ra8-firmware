// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies constant-time comparison and volatile memory zeroization via the C ABI.

const std = @import("std");
const fw_core = @import("fw_core");

const t_ref_b4: u8 = 5;
const t_ref_b6: u8 = 7;
const t_mismatch_val: u8 = 0xFF;
const ct_buf_len: usize = 8;

test "fw_ct_equal: equal buffers + zero length" {
    const a = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const b = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expect(fw_core.secure.ctEqual(&a, &b, ct_buf_len));
    try std.testing.expect(fw_core.secure.ctEqual(&a, &b, 0));
}

test "fw_ct_equal: difference at first/middle/last byte" {
    const a = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };

    var first = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    first[0] = t_mismatch_val;
    try std.testing.expect(!fw_core.secure.ctEqual(&a, &first, ct_buf_len));

    var middle = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    middle[4] = t_mismatch_val;
    try std.testing.expect(!fw_core.secure.ctEqual(&a, &middle, ct_buf_len));

    var last = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    last[ct_buf_len - 1] = t_mismatch_val;
    try std.testing.expect(!fw_core.secure.ctEqual(&a, &last, ct_buf_len));
}

test "fw_ct_equal: NULL pointer guards" {
    const buf: [ct_buf_len]u8 = @splat(0);
    try std.testing.expect(!fw_core.secure.ctEqual(null, &buf, ct_buf_len));
    try std.testing.expect(!fw_core.secure.ctEqual(&buf, null, ct_buf_len));
}

test "ra8_secure_memzero: clears buffer + NULL/zero-length guards" {
    var buf = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    const zero: [ct_buf_len]u8 = @splat(0);
    fw_core.secure.memzero(&buf, ct_buf_len);
    try std.testing.expect(fw_core.secure.ctEqual(&buf, &zero, ct_buf_len));

    var partial = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    fw_core.secure.memzero(&partial, 4);
    try std.testing.expectEqual(@as(u8, 0), partial[0]);
    try std.testing.expectEqual(@as(u8, 0), partial[3]);
    try std.testing.expectEqual(@as(u8, 5), partial[4]);
    try std.testing.expectEqual(@as(u8, 8), partial[ct_buf_len - 1]);

    fw_core.secure.memzero(null, ct_buf_len);
    const orig = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var unchanged = [_]u8{ 1, 2, 3, 4, t_ref_b4, 6, t_ref_b6, 8 };
    fw_core.secure.memzero(&unchanged, 0);
    try std.testing.expect(fw_core.secure.ctEqual(&unchanged, &orig, ct_buf_len));
}
