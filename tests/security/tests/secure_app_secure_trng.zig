// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises the host-PRNG-stub TRNG entropy reader and MC/DC bounds.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const fw_err = fw_core.err;
const sec = fw_secure_app.abi;

const t_prefill: u8 = 0xA5;
const test_trng_buf_bytes: usize = 256;
const test_trng_len_one: u32 = 1;
const test_trng_len_seven: u32 = 7;
const test_trng_len_eight: u32 = 8;
const test_trng_len_max: u32 = 256;
const test_trng_len_too_big: u32 = 257;

test "secure_trng: reset returns ok and reseeds" {
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());
}

test "secure_trng: read fills buffer" {
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());

    var buf: [test_trng_buf_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&buf, test_trng_len_max));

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
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());

    var buf: [test_trng_buf_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, sec.trngRead(null, test_trng_len_one));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.trngRead(&buf, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.trngRead(&buf, test_trng_len_too_big));
}

test "secure_trng MC/DC: len==0 || len>max" {
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());
    var buf: [test_trng_buf_bytes]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&buf, test_trng_len_one));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.trngRead(&buf, test_trng_len_too_big));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.trngRead(&buf, 0));
}

test "secure_trng MC/DC: inner-loop b<8 && written<len" {
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());

    var buf: [test_trng_buf_bytes]u8 = @splat(t_prefill);
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&buf, test_trng_len_one));
    try std.testing.expectEqual(t_prefill, buf[1]);

    @memset(&buf, t_prefill);
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&buf, test_trng_len_seven));
    try std.testing.expectEqual(t_prefill, buf[7]);

    @memset(&buf, t_prefill);
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&buf, test_trng_len_eight));
    try std.testing.expectEqual(t_prefill, buf[8]);
}
