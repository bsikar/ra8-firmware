// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");

const k_t_tc2_data_len: u32 = 28;
const k_t_tc6_data_len: u32 = 54;
const k_t_tc7_data_len: u32 = 152;

const k_hmac_key_20: usize = 20;
const k_hmac_key_25: usize = 25;
const k_hmac_key_131: usize = 131;
const k_hmac_data_50: usize = 50;
const k_hmac_fill_0b: u8 = 0x0B;
const k_hmac_fill_aa: u8 = 0xAA;
const k_hmac_fill_dd: u8 = 0xDD;
const k_hmac_fill_cd: u8 = 0xCD;

fn expectHmac(key: []const u8, data: []const u8, expect_hex: []const u8) !void {
    var expect: [c.k_ra8_rsip_sha256_digest_bytes]u8 = undefined;
    _ = try std.fmt.hexToBytes(&expect, expect_hex);

    var ctx = std.mem.zeroes(c.ra8_rsip_hmac_sha256_ctx_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_hmac_sha256_init(&ctx, key.ptr, @intCast(key.len)));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_hmac_sha256_update(&ctx, data.ptr, @intCast(data.len)));
    var mac: [c.k_ra8_rsip_sha256_digest_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_hmac_sha256_final(&ctx, &mac));
    try testing.expectEqualSlices(u8, &expect, &mac);
}

fn hmacKatInit() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg = c.ra8_rsip_config_t{ .run_bist = false };
    const init_err = c.ra8_rsip_init(&cfg);
    if (init_err != c.k_ra8_ok) {
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_exists), init_err);
    }
}

test "RSIP HMAC-SHA-256 RFC 4231 known-answer vectors" {
    try hmacKatInit();

    var s_key: [k_hmac_key_131]u8 = undefined;
    var s_data: [k_hmac_data_50]u8 = undefined;

    @memset(s_key[0..k_hmac_key_20], k_hmac_fill_0b);
    try expectHmac(s_key[0..k_hmac_key_20], "Hi There", "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");

    try expectHmac("Jefe", "what do ya want for nothing?"[0..k_t_tc2_data_len], "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");

    @memset(s_key[0..k_hmac_key_20], k_hmac_fill_aa);
    @memset(s_data[0..k_hmac_data_50], k_hmac_fill_dd);
    try expectHmac(s_key[0..k_hmac_key_20], s_data[0..k_hmac_data_50], "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe");

    for (0..k_hmac_key_25) |i| {
        s_key[i] = @truncate(i + 1);
    }
    @memset(s_data[0..k_hmac_data_50], k_hmac_fill_cd);
    try expectHmac(s_key[0..k_hmac_key_25], s_data[0..k_hmac_data_50], "82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b");

    @memset(&s_key, k_hmac_fill_aa);
    try expectHmac(&s_key, "Test Using Larger Than Block-Size Key - Hash Key First"[0..k_t_tc6_data_len], "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54");

    try expectHmac(&s_key, ("This is a test using a larger than block-size key and a larger " ++
        "than block-size data. The key needs to be hashed before being " ++
        "used by the HMAC algorithm.")[0..k_t_tc7_data_len], "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2");
}
