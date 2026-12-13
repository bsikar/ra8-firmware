//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const cph = @import("rsip_cipher");
const rsip = cph.rsip;

const MockHw = struct {
    pub fn read32(_: *MockHw, off: u16) u32 {
        if (off == rsip.off_isr) return rsip.mask_isr_done;
        if (off == rsip.off_mbox_ret) return 0;
        return 0x11223344;
    }
    pub fn write32(_: *MockHw, _: u16, _: u32) void {}
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "unguarded production mode fails closed, guarded stub runs" {
    var hw = MockHw{};
    const key: [16]u8 = @splat(0xAA);
    var handle: rsip.Handle = .{};
    try std.testing.expectEqual(rsip.err_not_supported, cph.installPlain(&hw, false, rsip.oem_cmd_aes128, 16, &key, &handle));
    try std.testing.expectEqual(@as(u16, 0), cph.installPlain(&hw, true, rsip.oem_cmd_aes128, 16, &key, &handle));
    try std.testing.expectEqual(@as(u32, 8), handle.body_words);

    var out: [16]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, cph.aesCipher(&hw, false, &handle, 0, 0, null, &key, &out, 16));
    try std.testing.expectEqual(@as(u16, 0), cph.aesCipher(&hw, true, &handle, 0, 0, null, &key, &out, 16));
    try std.testing.expectEqual(rsip.err_invalid_arg, cph.aesCipher(&hw, true, &handle, 3, 0, null, &key, &out, 16));
}
