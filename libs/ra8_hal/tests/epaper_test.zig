//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const epaper = @import("epaper");
const geom = epaper.geom;

const MockHw = struct {
    rx_queue: [128]u8 = @splat(0),
    rx_idx: usize = 0,
    rx_len: usize = 0,
    tx_log: [128]u8 = @splat(0),
    tx_len: usize = 0,
    xfer_calls: u32 = 0,
    fail_at: u32 = 0,
    busy_fail: bool = false,
    lut_fail: bool = false,

    pub fn xfer8(self: *MockHw, _: geom.BusOps, tx: u8, rx: ?*u8) u16 {
        self.xfer_calls += 1;
        if (self.fail_at != 0 and self.xfer_calls >= self.fail_at) return 0x204;
        if (self.tx_len < self.tx_log.len) {
            self.tx_log[self.tx_len] = tx;
            self.tx_len += 1;
        }
        if (rx) |r| {
            r.* = if (self.rx_idx < self.rx_len) blk: {
                const v = self.rx_queue[self.rx_idx];
                self.rx_idx += 1;
                break :blk v;
            } else 0;
        }
        return 0;
    }
    pub fn gpioWrite(_: *MockHw, _: u16, _: u8) void {}
    pub fn gpioRead(_: *MockHw, _: u16, out_level: *u8) u16 { out_level.* = 1; return 0; }
    pub fn delayMs(_: *MockHw, _: u32) void {}
    pub fn pollBusy(self: *MockHw, _: u16, _: u32, cond: bool) bool {
        return if (self.busy_fail) false else cond;
    }
    pub fn pollLut(self: *MockHw, _: ?*anyopaque, _: u32, _: bool) bool {
        return !self.lut_fail;
    }
    pub fn logInfo(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logWarn(_: *MockHw, _: [*:0]const u8) void {}
    pub fn logErr(_: *MockHw, _: [*:0]const u8) void {}
};

fn dummyXfer(_: ?*anyopaque, _: u8, _: ?*u8) callconv(.c) u16 {
    return 0;
}

fn makeCfg() geom.Cfg {
    return .{
        .bus = .{ .xfer8 = @ptrCast(&dummyXfer), .ctx = null },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0x0100,
        .busy_pin = 0x0101,
        .panel_width = 1872,
        .panel_height = 1404,
    };
}

test "init faults at each bus xfer step and succeeds cleanly" {
    var fail_step: u32 = 1;
    while (fail_step <= 88) : (fail_step += 1) {
        var hw = MockHw{ .fail_at = fail_step };
        var p: epaper.Panel = .{};
        try std.testing.expectEqual(@as(u16, 0x204), epaper.init(&hw, &p, &makeCfg()));
        try std.testing.expectEqual(epaper.PanelState.uninit, p.state);
    }

    var hw = MockHw{};
    hw.rx_queue[2] = 0x07;
    hw.rx_queue[3] = 0x50;
    hw.rx_queue[4] = 0x05;
    hw.rx_queue[5] = 0x7C;
    hw.rx_len = 42;
    var p: epaper.Panel = .{};
    try std.testing.expectEqual(@as(u16, 0), epaper.init(&hw, &p, &makeCfg()));
    try std.testing.expectEqual(epaper.PanelState.ready, p.state);
    try std.testing.expectEqual(@as(u16, 0x104), epaper.init(&hw, &p, &makeCfg()));
}

test "INV-VCOM-1 gate, mismatch revokes permit, match enables display, sleep resets" {
    var hw = MockHw{};
    hw.rx_queue[2] = 0x07;
    hw.rx_queue[3] = 0x50;
    hw.rx_queue[4] = 0x05;
    hw.rx_queue[5] = 0x7C;
    hw.rx_len = 42;
    var p: epaper.Panel = .{};
    try std.testing.expectEqual(@as(u16, 0), epaper.init(&hw, &p, &makeCfg()));

    const area: geom.Area = .{ .x = 0, .y = 0, .width = 32, .height = 2 };
    try std.testing.expectEqual(@as(u16, 0x501), epaper.displayArea(&hw, &p, &area, 2));
    try std.testing.expectEqual(@as(u16, 0x103), epaper.setVcom(&hw, &p, 0));

    hw.rx_idx = 0;
    hw.rx_queue[2] = 0x08;
    hw.rx_queue[3] = 0x66; // 2150
    hw.rx_len = 4;
    try std.testing.expectEqual(@as(u16, 0), epaper.setVcom(&hw, &p, 2150));
    try std.testing.expect(p.vcom_verified);

    // Mismatch clears permit
    hw.rx_idx = 0;
    hw.rx_queue[2] = 0x09;
    try std.testing.expectEqual(@as(u16, 0x501), epaper.setVcom(&hw, &p, 2150));
    try std.testing.expect(!p.vcom_verified);

    // Re-verify then test displayArea faults and sleep fault
    hw.rx_idx = 0;
    hw.rx_queue[2] = 0x08;
    try std.testing.expectEqual(@as(u16, 0), epaper.setVcom(&hw, &p, 2150));
    try std.testing.expectEqual(@as(u16, 0x103), epaper.displayArea(&hw, &p, &area, 9));
    hw.lut_fail = true;
    try std.testing.expectEqual(@as(u16, 0x203), epaper.displayArea(&hw, &p, &area, 2));
    hw.lut_fail = false;
    try std.testing.expectEqual(@as(u16, 0), epaper.displayArea(&hw, &p, &area, 2));

    hw.fail_at = hw.xfer_calls + 1;
    try std.testing.expectEqual(@as(u16, 0x204), epaper.sleep(&hw, &p));
    try std.testing.expectEqual(epaper.PanelState.uninit, p.state);
    try std.testing.expect(!p.vcom_verified);
}

test "loadImage streams pixels with white pad on odd tail and propagates bus faults" {
    var hw = MockHw{};
    var p: epaper.Panel = .{ .cfg = makeCfg(), .state = .ready };
    const area: geom.Area = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const px = [_]u8{0xAB};
    try std.testing.expectEqual(@as(u16, 0), epaper.loadImage(&hw, &p, &area, &px, 1, geom.pf_8bpp, 0));
    // Last two TX words before LD_IMG_END(0x0022): white-padded pixel 0xABFF, then cmd 0x6000, 0x0022
    try std.testing.expectEqual(@as(u8, 0xAB), hw.tx_log[hw.tx_len - 6]);
    try std.testing.expectEqual(@as(u8, 0xFF), hw.tx_log[hw.tx_len - 5]);
    try std.testing.expectEqual(@as(u8, 0x00), hw.tx_log[hw.tx_len - 2]);
    try std.testing.expectEqual(@as(u8, 0x22), hw.tx_log[hw.tx_len - 1]);

    // Fault mid-transaction
    hw.xfer_calls = 0;
    hw.fail_at = 20;
    try std.testing.expectEqual(@as(u16, 0x204), epaper.loadImage(&hw, &p, &area, &px, 1, geom.pf_8bpp, 0));

    // Alignment and size guards
    const bad_1bpp: geom.Area = .{ .x = 8, .y = 0, .width = 32, .height = 1 };
    const buf4: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0x103), epaper.loadImage(&hw, &p, &bad_1bpp, &buf4, 4, geom.pf_1bpp, 0));
    try std.testing.expectEqual(@as(u16, 0x105), epaper.loadImage(&hw, &p, &area, &px, 2, geom.pf_8bpp, 0));
}
