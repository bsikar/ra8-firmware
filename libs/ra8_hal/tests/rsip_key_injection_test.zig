//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ki = @import("rsip_key_injection");
const rsip = ki.rsip;

const MockHw = struct {
    pub fn ctEqual(_: *MockHw, a: [*]const u8, b: [*]const u8, len: usize) bool {
        var diff: u8 = 0;
        for (0..len) |i| diff |= a[i] ^ b[i];
        return diff == 0;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "key_injection fails closed when unguarded and roundtrips wrapped AES/ECC keys" {
    var hw = MockHw{};
    const raw: [16]u8 = @splat(0x5A);
    var wrapped: [ki.wrapped_max_total]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, ki.injectAes(&hw, false, &wrapped, &raw, 128));
    try std.testing.expectEqual(@as(u16, 0), ki.injectAes(&hw, true, &wrapped, &raw, 128));
    try std.testing.expectEqual(rsip.err_not_supported, ki.validate(&hw, false, &wrapped, ki.wrapped_type_aes));
    try std.testing.expectEqual(@as(u16, 0), ki.validate(&hw, true, &wrapped, ki.wrapped_type_aes));
    try std.testing.expectEqual(rsip.err_invalid_arg, ki.validate(&hw, true, &wrapped, ki.wrapped_type_ecc_pub));
    wrapped[635] ^= 1;
    try std.testing.expectEqual(rsip.err_hw_error, ki.validate(&hw, true, &wrapped, ki.wrapped_type_aes));
}
