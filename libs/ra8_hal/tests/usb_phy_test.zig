//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const phy = @import("usb_phy");

const FakeIo = struct {
    mem: [0x120]u8 = @splat(0),
    lock_ok: bool = true,
    scke_ok: bool = true,
    delay_ms_calls: u32 = 0,

    pub fn read16(self: *FakeIo, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write16(self: *FakeIo, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], val, .little);
    }
    pub fn evalPllsta(self: *FakeIo, _: u32, _: bool) bool {
        return self.lock_ok;
    }
    pub fn evalSckePoll(self: *FakeIo, _: u32, _: bool) bool {
        return self.scke_ok;
    }
    pub fn delay1Us(_: *FakeIo) void {}
    pub fn delayMs(self: *FakeIo, ms: u32) void {
        self.delay_ms_calls += ms;
    }
    pub fn err(_: *FakeIo, _: [*:0]const u8) void {}
};

test "usbhsPhyBringup success and lock timeout" {
    var io = FakeIo{};
    var hs = FakeIo{};
    var probes = phy.ProbeState{};

    try std.testing.expectEqual(phy.ok, phy.usbhsPhyBringup(&io, &hs, &io, &probes));
    try std.testing.expectEqual(@as(u16, phy.syscfg_hse | phy.syscfg_usbe), io.read16(phy.off_syscfg));
    try std.testing.expectEqual(phy.buswait_default, io.read16(phy.off_buswait));
    try std.testing.expectEqual(@as(u8, phy.physet_clksel_24), probes.clksel_winner);

    hs.lock_ok = false;
    try std.testing.expectEqual(phy.err_hw_timeout, phy.usbhsPhyBringup(&io, &hs, &io, &probes));
    try std.testing.expectEqual(@as(u8, 0xFF), probes.clksel_winner);
}

test "usbfsModuleBringup and initCommon" {
    var io = FakeIo{};
    io.write16(phy.off_syscfg, phy.syscfg_drpd);
    try std.testing.expectEqual(phy.ok, phy.usbfsModuleBringup(&io));
    try std.testing.expectEqual(@as(u16, phy.syscfg_scke | phy.syscfg_usbe), io.read16(phy.off_syscfg));

    io.scke_ok = false;
    try std.testing.expectEqual(phy.err_hw_timeout, phy.usbfsModuleBringup(&io));

    phy.initCommon(&io);
    try std.testing.expectEqual(phy.int0_default_mask, io.read16(phy.off_intenb0));
    try std.testing.expectEqual(phy.dcp_max_packet, io.read16(phy.off_dcpmaxp));
}
