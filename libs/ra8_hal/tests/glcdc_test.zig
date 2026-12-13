//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const glcdc = @import("glcdc");

const MockHw = struct {
    bg_en: u32 = 0,
    sys_cfg: u32 = 0,
    sys_stat: u32 = 0x5,
    dtha: u32 = 0,
    bright1: u32 = 0,
    bright2: u32 = 0,
    contrast: u32 = 0,
    panel_clk: u32 = 0,
    mstp_enabled: bool = false,

    pub fn read32(self: *MockHw, off: usize) u32 {
        return switch (off) {
            glcdc.off_bg_en => self.bg_en,
            glcdc.off_sys_stat => self.sys_stat,
            else => 0,
        };
    }
    pub fn write32(self: *MockHw, off: usize, val: u32) void {
        switch (off) {
            glcdc.off_bg_en => self.bg_en = val,
            glcdc.off_sys_cfg => self.sys_cfg = val,
            glcdc.off_sys_stat => self.sys_stat = val,
            glcdc.off_panel_dtha => self.dtha = val,
            glcdc.off_out_bright1 => self.bright1 = val,
            glcdc.off_out_bright2 => self.bright2 = val,
            glcdc.off_out_contrast => self.contrast = val,
            glcdc.off_panel_clk => self.panel_clk = val,
            else => {},
        }
    }
    pub fn syscRead8(_: *MockHw, _: usize) u8 { return glcdc.pdctrgd_pdpgsf; }
    pub fn syscWrite8(_: *MockHw, _: usize, _: u8) void {}
    pub fn syscWrite16(_: *MockHw, _: usize, _: u16) void {}
    pub fn poll8(_: *MockHw, _: usize, _: u32, _: bool) bool { return true; }
    pub fn mstpEnable(self: *MockHw, _: u16) u16 { self.mstp_enabled = true; return 0; }
    pub fn mstpDisable(self: *MockHw, _: u16) u16 { self.mstp_enabled = false; return 0; }
    pub fn logInfoVal(_: *MockHw, _: [*:0]const u8, _: u32) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErrVal(_: *MockHw, _: [*:0]const u8, _: u16) void {}
};

test "init programs clocks and start enables pipeline" {
    var hw = MockHw{};
    const cfg: glcdc.Config = .{
        .framebuffer_addr = 0x2200_0000,
        .width_px = 1024,
        .height_px = 600,
        .format = 0,
        .timing = .{ .h_active = 1024, .h_front = 160, .h_back = 140, .h_sync = 20, .v_active = 600, .v_front = 12, .v_back = 20, .v_sync = 3 },
    };
    try std.testing.expectEqual(@as(u16, 0), glcdc.init(&hw, &cfg));
    try std.testing.expect(hw.mstp_enabled);
    try std.testing.expectEqual(@as(u32, (1 << 8) | (1 << 6) | 2), hw.panel_clk);
    try std.testing.expectEqual(@as(u16, 0), glcdc.start(&hw, true));
    try std.testing.expectEqual(@as(u32, (1 << 16) | (1 << 8) | 1), hw.bg_en);
    try std.testing.expectEqual(@as(u32, 1), hw.sys_cfg);
    try std.testing.expectEqual(@as(u16, 0x103), glcdc.setDithering(&hw, 9));
}
