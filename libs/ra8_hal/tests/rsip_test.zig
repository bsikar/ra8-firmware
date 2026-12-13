//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const rsip = @import("rsip");

const MockHw = struct {
    regs: [32]u32 = @splat(0),
    mstp_on: bool = false,

    pub fn read32(self: *MockHw, off: u16) u32 {
        if (off == rsip.off_status) return rsip.mask_status_bistok;
        return self.regs[off >> 2];
    }
    pub fn write32(self: *MockHw, off: u16, val: u32) void {
        if ((off >> 2) < 32) self.regs[off >> 2] = val;
    }
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn mstpEnable(self: *MockHw, _: u16) u16 {
        self.mstp_on = true;
        return 0;
    }
    pub fn mstpDisable(self: *MockHw, _: u16) u16 {
        self.mstp_on = false;
        return 0;
    }
    pub fn logInfo(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErrVal(_: *MockHw, _: [*:0]const u8, _: u16) void {}
};

test "init/deinit, trngRead fail-closed, SHA-256 and HMAC-SHA-256 KAT" {
    var hw = MockHw{};
    const cfg: rsip.Config = .{ .run_bist = true };
    try std.testing.expectEqual(@as(u16, 0), rsip.init(&hw, &cfg));
    try std.testing.expect(hw.mstp_on);

    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, rsip.trngRead(&hw, &rnd, 16));
    try std.testing.expectEqual(rsip.err_invalid_arg, rsip.trngRead(&hw, &rnd, 3));

    var dig: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), rsip.sha256OneShot(&hw, "abc", 3, &dig));
    try std.testing.expectEqual(@as(u8, 0xBA), dig[0]);
    try std.testing.expectEqual(@as(u8, 0xAD), dig[31]);

    var hctx: rsip.HmacSha256Ctx = undefined;
    var mac: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Init(&hw, &hctx, "Jefe", 4));
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Update(&hw, &hctx, "what do ya want for nothing?", 28));
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Final(&hw, &hctx, &mac));
    try std.testing.expectEqual(@as(u8, 0x5B), mac[0]);
    try std.testing.expectEqual(@as(u8, 0x43), mac[31]);
}
