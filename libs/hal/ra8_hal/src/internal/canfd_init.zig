//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CANFD block clock, ra8_canfd_init and ra8_canfd_deinit (RA8FW-864, the
//! last of ra8_canfd). Exports live in src/canfd_init.zig.
//! HUM Ch 9.2.41 / 9.2.46 (CANFDCKDIVCR, CANFDCKCR), Ch 41 p 2730.

const ctrl = @import("canfd_ctrl.zig");

pub const channels: u8 = 2;
/// CANFD clock-control and mode-transition poll budgets.
pub const ckcr_spin: u32 = 262144;
pub const graminit_spin: u32 = 20000;
/// CANFDCKCR: source MOCO, SREQ bit 6, SRDY bit 7.
pub const src_moco: u8 = 0x01;
pub const sreq: u8 = 1 << 6;
pub const srdy: u8 = 1 << 7;
/// CFDGSTS GRAMINIT, bit 3.
pub const off_gsts: usize = 0x01C;
pub const graminit: u32 = 1 << 3;
pub const prcr_unlock_cgc: u16 = 0xA501;
pub const prcr_lock_all: u16 = 0xA500;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

fn clockHandshake(hw: anytype) u16 {
    hw.writeDivcr(0);
    hw.writeCkcr(src_moco | sreq);
    if (!hw.waitSrdy(true)) {
        hw.err("canfd: CANFDCKSRDY=1 timeout");
        return hw_timeout;
    }
    hw.writeCkcr(src_moco);
    if (!hw.waitSrdy(false)) {
        hw.err("canfd: CANFDCKSRDY=0 timeout");
        return hw_timeout;
    }
    return 0;
}

/// Switch CANFDCLK to MOCO /1 once per boot. PRCR is re-locked on every
/// path (the C left it unlocked after an SRDY timeout).
pub fn clockInit(hw: anytype, done: *bool) u16 {
    if (done.*) return 0;
    hw.prcr(prcr_unlock_cgc);
    const rc = clockHandshake(hw);
    hw.prcr(prcr_lock_all);
    if (rc != 0) return rc;
    done.* = true;
    hw.info("canfd block clock stable");
    return 0;
}

/// Clock first: MSTPC26/27 must be written after CANFDCLK is stable.
pub fn init(hw: anytype, channel: u8, done: *bool) u16 {
    if (channel >= channels) {
        hw.err("channel out of range");
        return null_ptr;
    }
    const clk = clockInit(hw, done);
    if (clk != 0) return clk;
    const mst = hw.mstpEnable(ctrl.mstp_ids[channel]);
    if (mst != 0) {
        hw.fail("canfd_init: mstp enable", mst);
        return mst;
    }
    if (!hw.waitGramInit(channel)) {
        hw.err("canfd_init: GRAMINIT timeout");
        _ = hw.mstpDisable(ctrl.mstp_ids[channel]);
        return hw_timeout;
    }
    const open = hw.openChannel(channel);
    if (open != 0) {
        _ = hw.mstpDisable(ctrl.mstp_ids[channel]);
        return open;
    }
    hw.infoVal("canfd_init ch", channel);
    return 0;
}

pub fn deinit(hw: anytype, channel: u8) u16 {
    if (channel >= channels) {
        hw.err("channel out of range");
        return null_ptr;
    }
    _ = hw.channelReset(channel);
    return hw.mstpDisable(ctrl.mstp_ids[channel]);
}

const std = @import("std");
const ini = @This();

const Fake = struct {
    srdy_fail: ?bool = null,
    mstp_rc: u16 = 0,
    mstp_disable_rc: u16 = 0,
    graminit_fail: bool = false,
    open_rc: u16 = 0,
    last_mstp_enable_id: u16 = 0,
    last_mstp_disable_id: u16 = 0,
    ckcr: [4]u8 = undefined,
    nck: usize = 0,
    trail: [64]u8 = undefined,
    n: usize = 0,

    fn mark(self: *Fake, c: u8) void {
        self.trail[self.n] = c;
        self.n += 1;
    }
    pub fn prcr(self: *Fake, v: u16) void {
        self.mark(if (v == ini.prcr_unlock_cgc) 'U' else 'L');
    }
    pub fn writeDivcr(self: *Fake, v: u8) void {
        std.debug.assert(v == 0);
        self.mark('d');
    }
    pub fn writeCkcr(self: *Fake, v: u8) void {
        self.ckcr[self.nck] = v;
        self.nck += 1;
        self.mark('k');
    }
    pub fn waitSrdy(self: *Fake, set: bool) bool {
        self.mark(if (set) 'S' else 's');
        return self.srdy_fail != set;
    }
    pub fn mstpEnable(self: *Fake, id: u16) u16 {
        self.last_mstp_enable_id = id;
        self.mark('M');
        return self.mstp_rc;
    }
    pub fn mstpDisable(self: *Fake, id: u16) u16 {
        self.last_mstp_disable_id = id;
        self.mark('m');
        return self.mstp_disable_rc;
    }
    pub fn waitGramInit(self: *Fake, _: u8) bool {
        self.mark('G');
        return !self.graminit_fail;
    }
    pub fn openChannel(self: *Fake, _: u8) u16 {
        self.mark('O');
        return self.open_rc;
    }
    pub fn channelReset(self: *Fake, _: u8) u16 {
        self.mark('R');
        return 0;
    }
    pub fn info(self: *Fake, _: [:0]const u8) void {
        self.mark('i');
    }
    pub fn infoVal(self: *Fake, _: [:0]const u8, _: u32) void {
        self.mark('v');
    }
    pub fn err(self: *Fake, _: [:0]const u8) void {
        self.mark('e');
    }
    pub fn fail(self: *Fake, _: [:0]const u8, _: u16) void {
        self.mark('f');
    }
};

test "init runs the clock once, then MSTP, GRAMINIT and open" {
    var f = Fake{};
    var done = false;
    try std.testing.expectEqual(@as(u16, 0), ini.init(&f, 1, &done));
    try std.testing.expectEqualStrings("UdkSksLiMGOv", f.trail[0..f.n]);
    try std.testing.expectEqual(@as(u8, 0x41), f.ckcr[0]);
    try std.testing.expectEqual(@as(u8, 0x01), f.ckcr[1]);
    try std.testing.expect(done);
    f.n = 0;
    try std.testing.expectEqual(@as(u16, 0), ini.init(&f, 0, &done));
    try std.testing.expectEqualStrings("MGOv", f.trail[0..f.n]);
}

test "an SRDY timeout re-locks PRCR and leaves the clock un-inited" {
    var f = Fake{ .srdy_fail = true };
    var done = false;
    try std.testing.expectEqual(@as(u16, 0x203), ini.init(&f, 0, &done));
    try std.testing.expectEqualStrings("UdkSeL", f.trail[0..f.n]);
    try std.testing.expect(!done);
    var g = Fake{ .srdy_fail = false };
    try std.testing.expectEqual(@as(u16, 0x203), ini.clockInit(&g, &done));
    try std.testing.expectEqualStrings("UdkSkseL", g.trail[0..g.n]);
}

test "init reports a bad channel, MSTP and open failures" {
    var done = true;
    var f = Fake{};
    try std.testing.expectEqual(@as(u16, 0x504), ini.init(&f, 2, &done));
    try std.testing.expectEqualStrings("e", f.trail[0..f.n]);
    var g = Fake{ .mstp_rc = 0x204 };
    try std.testing.expectEqual(@as(u16, 0x204), ini.init(&g, 0, &done));
    try std.testing.expectEqualStrings("Mf", g.trail[0..g.n]);
    var h = Fake{ .open_rc = 0x203 };
    try std.testing.expectEqual(@as(u16, 0x203), ini.init(&h, 0, &done));
    try std.testing.expectEqualStrings("MGOm", h.trail[0..h.n]);
    try std.testing.expectEqual(ctrl.mstp_ids[0], h.last_mstp_disable_id);
}

test "init returns hw_timeout and releases MSTP when GRAMINIT times out" {
    var done = true;
    var f = Fake{ .graminit_fail = true };
    try std.testing.expectEqual(ini.hw_timeout, ini.init(&f, 1, &done));
    try std.testing.expectEqualStrings("MGem", f.trail[0..f.n]);
    try std.testing.expectEqual(ctrl.mstp_ids[1], f.last_mstp_enable_id);
    try std.testing.expectEqual(ctrl.mstp_ids[1], f.last_mstp_disable_id);
}

test "deinit parks the channel in reset and drops MSTP refcount" {
    var f = Fake{};
    try std.testing.expectEqual(@as(u16, 0), ini.deinit(&f, 1));
    try std.testing.expectEqualStrings("Rm", f.trail[0..f.n]);
    try std.testing.expectEqual(ctrl.mstp_ids[1], f.last_mstp_disable_id);
    var g = Fake{ .mstp_disable_rc = 0x104 };
    try std.testing.expectEqual(@as(u16, 0x104), ini.deinit(&g, 0));
    try std.testing.expectEqual(ctrl.mstp_ids[0], g.last_mstp_disable_id);
    try std.testing.expectEqual(@as(u16, 0x504), ini.deinit(&f, 2));
}
