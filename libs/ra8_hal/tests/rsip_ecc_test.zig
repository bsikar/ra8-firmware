//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ecc = @import("rsip_ecc");
const rsip = ecc.rsip;

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        if (off == rsip.off_isr) return rsip.mask_isr_asym_done;
        if (off == rsip.off_mbox_ret) return 0;
        return 0x42;
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "ecc fails closed when unguarded and signs/verifies when guarded" {
    var hw = MockHw{};
    const key: rsip.Handle = .{ .alg = rsip.oem_cmd_ecc_ed25519_priv, .body_words = 12 };
    const dig: [32]u8 = @splat(1);
    var sig: [64]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, ecc.ecdsaSign(&hw, false, &key, 2, &dig, 32, &sig));
    try std.testing.expectEqual(rsip.err_invalid_arg, ecc.ecdsaSign(&hw, true, &key, 8, &dig, 32, &sig));
    try std.testing.expectEqual(@as(u16, 0), ecc.eddsaSign(&hw, true, &key, &dig, 32, &sig));
    try std.testing.expectEqual(@as(u16, 0), ecc.eddsaVerify(&hw, true, &key, &dig, 32, &sig));
}
