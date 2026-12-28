// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises the host-PRNG-stub TRNG entropy reader and MC/DC bounds.

const std = @import("std");
const c = @import("security_api");

const t_prefill: u8 = 0xA5;
const test_trng_buf_bytes: usize = 256;
const test_trng_len_one: u32 = 1;
const test_trng_len_seven: u32 = 7;
const test_trng_len_eight: u32 = 8;
const test_trng_len_max: u32 = 256;
const test_trng_len_too_big: u32 = 257;

test "secure_trng: reset returns ok and reseeds" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());
}

test "secure_trng: read fills buffer" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());

    var buf: [test_trng_buf_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_read(&buf, test_trng_len_max));

    var any_nonzero = false;
    for (buf[0..8]) |byte| {
        if (byte != 0) {
            any_nonzero = true;
            break;
        }
    }
    try std.testing.expect(any_nonzero);
}

test "secure_trng: read arg validation" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());

    var buf: [test_trng_buf_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_secure_trng_read(null, test_trng_len_one));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_secure_trng_read(&buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_secure_trng_read(&buf, test_trng_len_too_big));
}

test "secure_trng MC/DC: len==0 || len>max" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());
    var buf: [test_trng_buf_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_read(&buf, test_trng_len_one));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_secure_trng_read(&buf, test_trng_len_too_big));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_secure_trng_read(&buf, 0));
}

test "secure_trng MC/DC: inner-loop b<8 && written<len" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_reset());

    var buf: [test_trng_buf_bytes]u8 = @splat(t_prefill);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_read(&buf, test_trng_len_one));
    try std.testing.expectEqual(t_prefill, buf[1]);

    @memset(&buf, t_prefill);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_read(&buf, test_trng_len_seven));
    try std.testing.expectEqual(t_prefill, buf[7]);

    @memset(&buf, t_prefill);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_secure_trng_read(&buf, test_trng_len_eight));
    try std.testing.expectEqual(t_prefill, buf[8]);
}
