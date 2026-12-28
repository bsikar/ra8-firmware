// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rsip_fld = ra8_regs.rsip.fields;

const t_tc2_data_len: u32 = 28;
const t_tc6_data_len: u32 = 54;
const t_tc7_data_len: u32 = 152;

const hmac_key_20: usize = 20;
const hmac_key_25: usize = 25;
const hmac_key_131: usize = 131;
const hmac_data_50: usize = 50;
const hmac_fill_0b: u8 = 0x0B;
const hmac_fill_aa: u8 = 0xAA;
const hmac_fill_dd: u8 = 0xDD;
const hmac_fill_cd: u8 = 0xCD;

fn expectHmac(key: []const u8, data: []const u8, expect_hex: []const u8) !void {
    var expect: [rsip_fld.ra8_rsip_sha256_digest_bytes]u8 = undefined;
    _ = try std.fmt.hexToBytes(&expect, expect_hex);

    var ctx: hal.rsip.HmacSha256Ctx = std.mem.zeroInit(hal.rsip.HmacSha256Ctx, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_init(&ctx, key.ptr, @intCast(key.len)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_update(&ctx, data.ptr, @intCast(data.len)));
    var mac: [rsip_fld.ra8_rsip_sha256_digest_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_sha256_final(&ctx, &mac));
    try testing.expectEqualSlices(u8, &expect, &mac);
}

fn hmacKatInit() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const cfg = hal.rsip.Config{ .run_bist = false };
    const init_err = hal.abi.ra8_rsip_init(&cfg);
    if (init_err != fw_err.ok) {
        try testing.expectEqual(@as(fw_err.Err, fw_err.exists), init_err);
    }
}

test "RSIP HMAC-SHA-256 RFC 4231 known-answer vectors" {
    try hmacKatInit();

    var test_key: [hmac_key_131]u8 = undefined;
    var test_data: [hmac_data_50]u8 = undefined;

    @memset(test_key[0..hmac_key_20], hmac_fill_0b);
    try expectHmac(test_key[0..hmac_key_20], "Hi There", "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");

    try expectHmac("Jefe", "what do ya want for nothing?"[0..t_tc2_data_len], "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");

    @memset(test_key[0..hmac_key_20], hmac_fill_aa);
    @memset(test_data[0..hmac_data_50], hmac_fill_dd);
    try expectHmac(test_key[0..hmac_key_20], test_data[0..hmac_data_50], "773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe");

    for (0..hmac_key_25) |i| {
        test_key[i] = @truncate(i + 1);
    }
    @memset(test_data[0..hmac_data_50], hmac_fill_cd);
    try expectHmac(test_key[0..hmac_key_25], test_data[0..hmac_data_50], "82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b");

    @memset(&test_key, hmac_fill_aa);
    try expectHmac(&test_key, "Test Using Larger Than Block-Size Key - Hash Key First"[0..t_tc6_data_len], "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54");

    try expectHmac(&test_key, ("This is a test using a larger than block-size key and a larger " ++
        "than block-size data. The key needs to be hashed before being " ++
        "used by the HMAC algorithm.")[0..t_tc7_data_len], "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2");
}
