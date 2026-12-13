//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const rsa = @import("rsip_rsa");
const rsip = rsa.rsip;

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        return switch (off) {
            rsip.off_isr => rsip.mask_isr_asym_done,
            rsip.off_mbox_ret => 0,
            rsip.off_asym_arg => 8,
            else => 0xAA,
        };
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "rsa fails closed when unguarded and runs guarded sign/decrypt" {
    var hw = MockHw{};
    const key: rsip.Handle = .{ .alg = rsip.oem_cmd_rsa2048_priv, .body_words = 132 };
    const dig: [32]u8 = @splat(1);
    var out: [256]u8 = @splat(0);
    var rec: u32 = 0;
    try std.testing.expectEqual(rsip.err_not_supported, rsa.sign(&hw, false, &key, 2048, &dig, 32, &out));
    try std.testing.expectEqual(@as(u16, 0), rsa.sign(&hw, true, &key, 2048, &dig, 32, &out));
    try std.testing.expectEqual(@as(u16, 0), rsa.decrypt(&hw, true, &key, 2048, 1, &out, &out, 256, &rec));
    try std.testing.expectEqual(@as(u32, 8), rec);
}
