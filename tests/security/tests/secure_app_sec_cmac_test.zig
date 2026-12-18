// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_secure_app_sec_cmac.c`.
//! Pins AES-CMAC to NIST SP 800-38B vectors for AES-128 and AES-256 and
//! exercises verify verdict MC/DC and argument validation via the C ABI.

const std = @import("std");
const c = @import("security_test_compat");

const k_kat_len_0: u32 = 0;
const k_kat_len_16: u32 = 16;
const k_kat_len_40: u32 = 40;
const k_kat_len_64: u32 = 64;
const k_kat_flip_idx: usize = 3;
const k_kat_short_len: u16 = 15;

const s_key128 = [c.k_ra8_sec_cmac_key_128]u8{
    0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
    0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
};

const s_key256 = [c.k_ra8_sec_cmac_key_256]u8{
    0x60, 0x3d, 0xeb, 0x10, 0x15, 0xca, 0x71, 0xbe,
    0x2b, 0x73, 0xae, 0xf0, 0x85, 0x7d, 0x77, 0x81,
    0x1f, 0x35, 0x2c, 0x07, 0x3b, 0x61, 0x08, 0xd7,
    0x2d, 0x98, 0x10, 0xa3, 0x09, 0x14, 0xdf, 0xf4,
};

const s_msg = [k_kat_len_64]u8{
    0x6b, 0xc1, 0xbe, 0xe2, 0x2e, 0x40, 0x9f, 0x96, 0xe9, 0x3d, 0x7e, 0x11, 0x73, 0x93, 0x17, 0x2a,
    0xae, 0x2d, 0x8a, 0x57, 0x1e, 0x03, 0xac, 0x9c, 0x9e, 0xb7, 0x6f, 0xac, 0x45, 0xaf, 0x8e, 0x51,
    0x30, 0xc8, 0x1c, 0x46, 0xa3, 0x5c, 0xe4, 0x11, 0xe5, 0xfb, 0xc1, 0x19, 0x1a, 0x0a, 0x52, 0xef,
    0xf6, 0x9f, 0x24, 0x45, 0xdf, 0x4f, 0x9b, 0x17, 0xad, 0x2b, 0x41, 0x7b, 0xe6, 0x6c, 0x37, 0x10,
};

const s_tag128_0 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0xbb, 0x1d, 0x69, 0x29, 0xe9, 0x59, 0x37, 0x28, 0x7f, 0xa3, 0x7d, 0x12, 0x9b, 0x75, 0x67, 0x46 };
const s_tag128_16 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0x07, 0x0a, 0x16, 0xb4, 0x6b, 0x4d, 0x41, 0x44, 0xf7, 0x9b, 0xdd, 0x9d, 0xd0, 0x4a, 0x28, 0x7c };
const s_tag128_40 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0xdf, 0xa6, 0x67, 0x47, 0xde, 0x9a, 0xe6, 0x30, 0x30, 0xca, 0x32, 0x61, 0x14, 0x97, 0xc8, 0x27 };
const s_tag128_64 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0x51, 0xf0, 0xbe, 0xbf, 0x7e, 0x3b, 0x9d, 0x92, 0xfc, 0x49, 0x74, 0x17, 0x79, 0x36, 0x3c, 0xfe };

const s_tag256_0 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0x02, 0x89, 0x62, 0xf6, 0x1b, 0x7b, 0xf8, 0x9e, 0xfc, 0x6b, 0x55, 0x1f, 0x46, 0x67, 0xd9, 0x83 };
const s_tag256_16 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0x28, 0xa7, 0x02, 0x3f, 0x45, 0x2e, 0x8f, 0x82, 0xbd, 0x4b, 0xf2, 0x8d, 0x8c, 0x37, 0xc3, 0x5c };
const s_tag256_40 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0xaa, 0xf3, 0xd8, 0xf1, 0xde, 0x56, 0x40, 0xc2, 0x32, 0xf5, 0xb1, 0x69, 0xb9, 0xc9, 0x11, 0xe6 };
const s_tag256_64 = [c.k_ra8_sec_cmac_tag_bytes]u8{ 0xe1, 0x99, 0x21, 0x90, 0x54, 0x9f, 0x6e, 0xd5, 0x69, 0x6a, 0x2c, 0x05, 0x6c, 0x31, 0x54, 0x10 };

fn expectCmacKat(key: [*]const u8, key_len: u16, msg_len: u32, expected: *const [c.k_ra8_sec_cmac_tag_bytes]u8) !void {
    var mac: [c.k_ra8_sec_cmac_tag_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_sec_cmac_compute(key, key_len, &s_msg, msg_len, &mac));
    try std.testing.expectEqualSlices(u8, expected, &mac);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_sec_cmac_verify(key, key_len, &s_msg, msg_len, &mac, c.k_ra8_sec_cmac_tag_bytes),
    );
}

test "sec_cmac: NIST SP 800-38B AES-128 + AES-256 known-answer tests" {
    try expectCmacKat(&s_key128, c.k_ra8_sec_cmac_key_128, k_kat_len_0, &s_tag128_0);
    try expectCmacKat(&s_key128, c.k_ra8_sec_cmac_key_128, k_kat_len_16, &s_tag128_16);
    try expectCmacKat(&s_key128, c.k_ra8_sec_cmac_key_128, k_kat_len_40, &s_tag128_40);
    try expectCmacKat(&s_key128, c.k_ra8_sec_cmac_key_128, k_kat_len_64, &s_tag128_64);
    try expectCmacKat(&s_key256, c.k_ra8_sec_cmac_key_256, k_kat_len_0, &s_tag256_0);
    try expectCmacKat(&s_key256, c.k_ra8_sec_cmac_key_256, k_kat_len_16, &s_tag256_16);
    try expectCmacKat(&s_key256, c.k_ra8_sec_cmac_key_256, k_kat_len_40, &s_tag256_40);
    try expectCmacKat(&s_key256, c.k_ra8_sec_cmac_key_256, k_kat_len_64, &s_tag256_64);
}

test "sec_cmac MC/DC: verify verdict (len-bad || tag-bad)" {
    var good: [c.k_ra8_sec_cmac_tag_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_sec_cmac_compute(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, &good),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_sec_cmac_verify(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, &good, c.k_ra8_sec_cmac_tag_bytes),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_sec_cmac_verify(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, &good, k_kat_short_len),
    );

    var tampered = good;
    tampered[k_kat_flip_idx] ^= 1;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_sec_cmac_verify(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, &tampered, c.k_ra8_sec_cmac_tag_bytes),
    );
}

test "sec_cmac: argument validation" {
    var mac: [c.k_ra8_sec_cmac_tag_bytes]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_sec_cmac_compute(null, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, &mac));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_sec_cmac_compute(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_sec_cmac_verify(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, k_kat_len_16, null, c.k_ra8_sec_cmac_tag_bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_sec_cmac_compute(&s_key256, @intCast(k_kat_len_40), &s_msg, k_kat_len_16, &mac));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_sec_cmac_compute(&s_key128, c.k_ra8_sec_cmac_key_128, null, k_kat_len_16, &mac));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_ra8_sec_cmac_compute(&s_key128, c.k_ra8_sec_cmac_key_128, &s_msg, c.k_ra8_sec_cmac_max_msg_bytes + 1, &mac));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_sec_cmac_compute(&s_key128, c.k_ra8_sec_cmac_key_128, null, k_kat_len_0, &mac));
    try std.testing.expectEqualSlices(u8, &s_tag128_0, &mac);
}
