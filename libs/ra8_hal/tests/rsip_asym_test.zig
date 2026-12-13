//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const asym = @import("rsip_asym");
const rsip = asym.rsip;

const MockHw = struct {
    bl_ver: u32 = 1,
    bl_lock: u32 = 0,
    dotf0: u32 = 0,

    pub fn read32(self: *MockHw, off: u16) u32 {
        return switch (off) {
            rsip.off_oem_bl_ver => self.bl_ver,
            rsip.off_oem_bl_lock => self.bl_lock,
            rsip.off_isr => rsip.mask_isr_kdf_done | rsip.mask_isr_kv_done | rsip.mask_isr_done,
            rsip.off_hash_status => rsip.mask_isr_done,
            rsip.off_mbox_ret => 0,
            rsip.off_kw_handle => rsip.oem_cmd_aes128,
            else => 0x55,
        };
    }
    pub fn write32(self: *MockHw, off: u16, val: u32) void {
        if (off == rsip.off_oem_bl_ver) self.bl_ver = val;
        if (off == rsip.off_oem_bl_lock) self.bl_lock = val;
        if (off == rsip.off_dotf0_ctrl) self.dotf0 = val;
    }
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

test "asym unguarded fails closed; guarded KV/BL/DOTF/KDF run" {
    var hw = MockHw{};
    var ver: u32 = 0;
    try std.testing.expectEqual(rsip.err_not_supported, asym.oemBlVerGet(&hw, false, &ver));
    try std.testing.expectEqual(@as(u16, 0), asym.oemBlVerInc(&hw, true));
    try std.testing.expectEqual(@as(u32, 2), hw.bl_ver);
    try std.testing.expectEqual(@as(u16, 0), asym.oemBlVerLock(&hw, true));
    try std.testing.expectEqual(rsip.err_invalid_state, asym.oemBlVerInc(&hw, true));
    try std.testing.expectEqual(rsip.err_not_supported, asym.dotfRoute(&hw, false, 0, 3, true));
    try std.testing.expectEqual(@as(u16, 0), asym.dotfRoute(&hw, true, 0, 3, true));
    try std.testing.expectEqual(@as(u32, (3 << 16) | 1), hw.dotf0);
}
