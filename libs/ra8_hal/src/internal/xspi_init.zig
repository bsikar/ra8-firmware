//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XSPI block clock, ra8_xspi_init, ra8_xspi_direct_command and
//! ra8_xspi_deinit (RA8FW-868, the last of ra8_xspi.c). Exports live in
//! src/xspi_init_abi.zig. HUM Ch 9.2.40 / 9.2.45 (OCTACKDIVCR, OCTACKCR),
//! Ch 11.2.7 (MSTPCRB), Ch 44 p 2986.

const ev = @import("xspi_events.zig");

/// `k_ra8_xspi_ckcr_spin`, `k_ra8_xspi_reset_spin`.
pub const ckcr_spin: u32 = 262144;
pub const reset_spin: u32 = 100000;
/// OCTACKCR: source MOCO, SREQ bit 6, SRDY bit 7.
pub const src_moco: u8 = 0x01;
pub const sreq: u8 = 1 << 6;
pub const srdy: u8 = 1 << 7;
pub const prcr_unlock_cgc: u16 = 0xA501;
pub const prcr_lock_all: u16 = 0xA500;

pub const off_wrapcfg: usize = 0x000;
pub const off_comcfg: usize = 0x004;
pub const off_liocfg0: usize = 0x050;
const off_liocfg1: usize = 0x054;
pub const off_bmctl0: usize = 0x060;
pub const off_cmctlch0: usize = 0x068;
pub const off_cmctlch1: usize = 0x06C;
pub const off_cdctl0: usize = 0x070;
pub const off_cdbuf: usize = 0x080;
const off_lioctl: usize = 0x108;
const off_inte: usize = 0x198;

/// IS25LX512M sits on controller CS1; CDCTL0.CSSEL is bit 3.
pub const onboard_cs: u32 = 1;
pub const cdctl0_cssel: u32 = (onboard_cs << 3) & (1 << 3);
pub const lioctl_wpcs: u32 = 1 << 0;
pub const lioctl_rstcs: u32 = 1 << 16;
/// A CDBUF slot holds 16 bytes.
pub const cmd_max_bytes: u8 = 16;

pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

fn clockHandshake(hw: anytype) u16 {
    hw.writeDivcr(0);
    hw.writeCkcr(src_moco | sreq);
    if (!hw.waitSrdy(true)) {
        hw.err("xspi: OCTACKSRDY=1 timeout");
        return hw_timeout;
    }
    hw.writeCkcr(src_moco);
    if (!hw.waitSrdy(false)) {
        hw.err("xspi: OCTACKSRDY=0 timeout");
        return hw_timeout;
    }
    return 0;
}

/// Switch OCTACLK to MOCO /1 once per boot. PRCR is re-locked on every
/// path (the C left it unlocked after an SRDY timeout).
pub fn clockInit(hw: anytype, done: *bool) u16 {
    if (done.*) return 0;
    hw.prcr(prcr_unlock_cgc);
    const rc = clockHandshake(hw);
    hw.prcr(prcr_lock_all);
    if (rc != 0) return rc;
    done.* = true;
    hw.info("octa block clock stable");
    return 0;
}

pub fn applyConfig(regs: anytype, mode: u32) void {
    regs.write(off_bmctl0, 0);
    regs.write(off_cmctlch0, 0);
    regs.write(off_cmctlch1, 0);
    regs.write(off_wrapcfg, 0);
    regs.write(off_comcfg, 0);
    regs.write(off_liocfg1, mode);
    regs.write(off_cdctl0, cdctl0_cssel);
    regs.write(ev.off_intc, ev.ints_mask_all);
}

/// WPCS stays high (write-protect deasserted); only RSTCS toggles.
pub fn resetDevice(regs: anytype) void {
    regs.write(off_lioctl, lioctl_wpcs);
    regs.spin();
    regs.write(off_lioctl, lioctl_wpcs | lioctl_rstcs);
    regs.spin();
}

/// Clock first: MSTPB16/17 must be written after OCTACLK is stable.
pub fn init(hw: anytype, instance: u8, mode: u32, done: *bool) u16 {
    if (!ev.inRange(instance)) {
        hw.err("instance out of range");
        return null_ptr;
    }
    const clk = clockInit(hw, done);
    if (clk != 0) return clk;
    const mst = hw.mstpEnable(ev.mstp_ids[instance]);
    if (mst != 0) {
        hw.fail("xspi_init: mstp enable", mst);
        return mst;
    }
    const regs = hw.regs(instance);
    applyConfig(regs, mode);
    resetDevice(regs);
    hw.infoVal("xspi_init inst", instance);
    return 0;
}

/// Little-endian pack into CDBUF[0..3], one store per word, including a
/// final partial word.
pub fn packCommand(regs: anytype, bytes: []const u8) void {
    var word: u32 = 0;
    for (bytes, 0..) |b, i| {
        word |= @as(u32, b) << @intCast((i % 4) * 8);
        if (i % 4 == 3) {
            regs.write(off_cdbuf + (i / 4) * 4, word);
            word = 0;
        }
    }
    if (bytes.len % 4 != 0) regs.write(off_cdbuf + (bytes.len / 4) * 4, word);
}

pub fn deinit(regs: anytype) void {
    regs.write(off_liocfg0, 0);
    regs.write(off_inte, 0);
    regs.write(ev.off_intc, ev.ints_mask_all);
}

// --- tests ---

const std = @import("std");
const ini = @This();

const Regs = struct {
    mem: [0x200 / 4]u32 = @splat(0),
    writes: usize = 0,
    spins: usize = 0,
    lioctl: [2]u32 = .{ 0, 0 },

    pub fn write(self: *Regs, off: usize, v: u32) void {
        if (off == ini.off_lioctl and self.spins < 2) self.lioctl[self.spins] = v;
        self.mem[off / 4] = v;
        self.writes += 1;
    }
    pub fn spin(self: *Regs) void {
        self.spins += 1;
    }
};

/// A fixed 32-byte call trace. std.BoundedArray is gone in Zig 0.17.
const Trace = struct {
    buf: [32]u8 = undefined,
    len: usize = 0,

    fn append(self: *Trace, c: u8) error{Overflow}!void {
        if (self.len == self.buf.len) return error.Overflow;
        self.buf[self.len] = c;
        self.len += 1;
    }
    fn slice(self: *const Trace) []const u8 {
        return self.buf[0..self.len];
    }
};

const Hw = struct {
    r: *Regs,
    trace: Trace = .{},
    srdy_ok: bool = true,
    mstp_rc: u16 = 0,

    fn mark(self: *Hw, c: u8) void {
        self.trace.append(c) catch unreachable;
    }
    pub fn prcr(self: *Hw, v: u16) void {
        self.mark(if (v == ini.prcr_unlock_cgc) 'U' else 'L');
    }
    pub fn writeDivcr(self: *Hw, _: u8) void {
        self.mark('d');
    }
    pub fn writeCkcr(self: *Hw, _: u8) void {
        self.mark('c');
    }
    pub fn waitSrdy(self: *Hw, _: bool) bool {
        self.mark('w');
        return self.srdy_ok;
    }
    pub fn mstpEnable(self: *Hw, _: u16) u16 {
        self.mark('M');
        return self.mstp_rc;
    }
    pub fn regs(self: *Hw, _: u8) *Regs {
        self.mark('R');
        return self.r;
    }
    pub fn info(self: *Hw, _: [*:0]const u8) void {
        self.mark('i');
    }
    pub fn infoVal(self: *Hw, _: [*:0]const u8, _: u32) void {
        self.mark('v');
    }
    pub fn err(self: *Hw, _: [*:0]const u8) void {
        self.mark('e');
    }
    pub fn fail(self: *Hw, _: [*:0]const u8, _: u16) void {
        self.mark('f');
    }
};

test "init runs the clock once, then MSTP, config and reset" {
    var r = Regs{};
    var hw = Hw{ .r = &r };
    var done = false;
    try std.testing.expectEqual(@as(u16, 0), ini.init(&hw, 1, 0x3FF, &done));
    try std.testing.expectEqualStrings("UdcwcwLiMRv", hw.trace.slice());
    try std.testing.expectEqual(@as(u32, 0x3FF), r.mem[ini.off_liocfg1 / 4]);
    try std.testing.expectEqual(@as(u32, 8), r.mem[ini.off_cdctl0 / 4]);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), r.mem[0x194 / 4]);
    try std.testing.expectEqual(@as(u32, 1), r.lioctl[0]);
    try std.testing.expectEqual(@as(u32, 0x0001_0001), r.lioctl[1]);
    try std.testing.expectEqual(@as(usize, 2), r.spins);
    hw.trace.len = 0;
    try std.testing.expectEqual(@as(u16, 0), ini.init(&hw, 0, 0x3FF, &done));
    try std.testing.expectEqualStrings("MRv", hw.trace.slice());
}

test "an SRDY timeout re-locks PRCR and leaves the clock un-inited" {
    var r = Regs{};
    var hw = Hw{ .r = &r, .srdy_ok = false };
    var done = false;
    try std.testing.expectEqual(ini.hw_timeout, ini.init(&hw, 0, 0, &done));
    try std.testing.expectEqualStrings("UdcweL", hw.trace.slice());
    try std.testing.expect(!done);
}

test "init rejects a bad instance and reports an MSTP failure" {
    var r = Regs{};
    var hw = Hw{ .r = &r };
    var done = true;
    try std.testing.expectEqual(ini.null_ptr, ini.init(&hw, 2, 0, &done));
    try std.testing.expectEqualStrings("e", hw.trace.slice());
    hw.trace.len = 0;
    hw.mstp_rc = 0x301;
    try std.testing.expectEqual(@as(u16, 0x301), ini.init(&hw, 0, 0, &done));
    try std.testing.expectEqualStrings("Mf", hw.trace.slice());
    try std.testing.expectEqual(@as(usize, 0), r.writes);
}

test "packCommand stores little-endian words plus a final partial" {
    var r = Regs{};
    ini.packCommand(&r, &.{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 });
    try std.testing.expectEqual(@as(u32, 0x0403_0201), r.mem[ini.off_cdbuf / 4]);
    try std.testing.expectEqual(@as(u32, 0x0000_0605), r.mem[ini.off_cdbuf / 4 + 1]);
    try std.testing.expectEqual(@as(usize, 2), r.writes);
    var e = Regs{};
    ini.packCommand(&e, &.{});
    try std.testing.expectEqual(@as(usize, 0), e.writes);
}

test "deinit clears LIOCFGCS0 and INTE and every pending flag" {
    var r = Regs{};
    r.mem[ini.off_liocfg0 / 4] = 5;
    r.mem[ini.off_inte / 4] = 7;
    ini.deinit(&r);
    try std.testing.expectEqual(@as(u32, 0), r.mem[ini.off_liocfg0 / 4]);
    try std.testing.expectEqual(@as(u32, 0), r.mem[ini.off_inte / 4]);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), r.mem[0x194 / 4]);
}
