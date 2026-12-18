//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMAC Clause 22 PHY helpers (RA8FW-744), ported from ra8_rmac_mgmt.c.
//! MDIO reads/writes and logging come in through an `ops` value so the host
//! tests can drive a fake PHY. IEEE 802.3 Clause 22 sec 22.2.4 (BMCR, BMSR)
//! and Clause 28.2.4 (ANAR, ANLPAR); HUM Ch 33.4.1.1 MPSM carries the MDIO.

pub const codes = struct {
    pub const ok: u16 = 0x000;
    pub const invalid_arg: u16 = 0x103;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};
const err = codes;

pub const port_count: u8 = 2;
pub const phy_addr_max: u8 = 31;
const reset_iter_cap: u32 = 4096;
const anwait_iter_cap: u32 = 65536;
pub const anwait_iters_per_ms: u32 = 100;

pub const reg_bmcr: u8 = 0;
pub const reg_bmsr: u8 = 1;
const reg_anar: u8 = 4;
pub const reg_anlpar: u8 = 5;

pub const bmcr_an_restart: u16 = 0x0200;
pub const bmcr_an_enable: u16 = 0x1000;
pub const bmcr_reset: u16 = 0x8000;
pub const bmsr_link_up: u16 = 0x0004;
pub const bmsr_an_done: u16 = 0x0020;
pub const anar_selector: u16 = 0x0001;
pub const anlpar_10_hd: u16 = 0x0020;
const anlpar_10_fd: u16 = 0x0040;
const anlpar_100_hd: u16 = 0x0080;
const anlpar_100_fd: u16 = 0x0100;

const speed_unknown: u8 = 0;
const speed_10_hd: u8 = 1;
const speed_10_fd: u8 = 2;
const speed_100_hd: u8 = 3;
const speed_100_fd: u8 = 4;

/// Mirrors ra8_rmac_phy_link_t: bool up, then the u8 speed enum.
pub const Link = extern struct { up: bool, speed: u8 };

pub fn argsOk(port: u8, phy_addr: u8) bool {
    return port < port_count and phy_addr <= phy_addr_max;
}

/// Best resolved mode wins: 100FD, 100HD, 10FD, 10HD.
fn decodeAnlpar(anlpar: u16) u8 {
    if (anlpar & anlpar_100_fd != 0) return speed_100_fd;
    if (anlpar & anlpar_100_hd != 0) return speed_100_hd;
    if (anlpar & anlpar_10_fd != 0) return speed_10_fd;
    if (anlpar & anlpar_10_hd != 0) return speed_10_hd;
    return speed_unknown;
}

/// timeout_ms * 100 reads (10 us each); 0 means the 65536 cap, and a
/// product that wraps to 0 still gets one read.
fn waitBudget(timeout_ms: u32) u32 {
    if (timeout_ms == 0) return anwait_iter_cap;
    const cap = timeout_ms *% anwait_iters_per_ms;
    return if (cap == 0) 1 else cap;
}

pub fn reset(ops: anytype, port: u8, phy: u8) u16 {
    if (!argsOk(port, phy)) {
        ops.logError("phy_reset: bad args");
        return err.invalid_arg;
    }
    const w = ops.write(port, phy, reg_bmcr, bmcr_reset);
    if (w != err.ok) {
        ops.logError("phy_reset: bmcr write");
        return w;
    }
    var i: u32 = 0;
    while (i < reset_iter_cap) : (i += 1) {
        var bmcr: u16 = 0;
        const r = ops.read(port, phy, reg_bmcr, &bmcr);
        if (r != err.ok) {
            ops.logError("phy_reset: bmcr read");
            return r;
        }
        if (bmcr & bmcr_reset == 0) return err.ok;
    }
    ops.logError("phy_reset: bmcr.reset never cleared");
    return err.hw_timeout;
}

pub fn setAdvertise(ops: anytype, port: u8, phy: u8, caps: u16) u16 {
    if (!argsOk(port, phy)) {
        ops.logError("phy_set_advertise: bad args");
        return err.invalid_arg;
    }
    return ops.write(port, phy, reg_anar, caps | anar_selector);
}

pub fn autoNegStart(ops: anytype, port: u8, phy: u8) u16 {
    if (!argsOk(port, phy)) {
        ops.logError("phy_auto_neg_start: bad args");
        return err.invalid_arg;
    }
    return ops.write(port, phy, reg_bmcr, bmcr_an_enable | bmcr_an_restart);
}

fn readSpeed(ops: anytype, port: u8, phy: u8, link: *Link) u16 {
    var anlpar: u16 = 0;
    const r = ops.read(port, phy, reg_anlpar, &anlpar);
    if (r == err.ok) link.speed = decodeAnlpar(anlpar);
    return r;
}

pub fn autoNegWait(ops: anytype, port: u8, phy: u8, timeout_ms: u32, out: ?*Link) u16 {
    const link = out orelse {
        ops.logError("phy_auto_neg_wait: out_link null");
        return err.null_ptr;
    };
    if (!argsOk(port, phy)) {
        ops.logError("phy_auto_neg_wait: bad args");
        return err.invalid_arg;
    }
    link.* = .{ .up = false, .speed = speed_unknown };
    const need = bmsr_an_done | bmsr_link_up;
    var i: u32 = 0;
    const cap = waitBudget(timeout_ms);
    while (i < cap) : (i += 1) {
        var bmsr: u16 = 0;
        const r = ops.read(port, phy, reg_bmsr, &bmsr);
        if (r != err.ok) return r;
        if (bmsr & need == need) {
            var resolved: Link = .{ .up = true, .speed = speed_unknown };
            const lp = readSpeed(ops, port, phy, &resolved);
            if (lp != err.ok) return lp;
            link.* = resolved;
            return err.ok;
        }
    }
    ops.logError("phy_auto_neg_wait: timeout");
    return err.hw_timeout;
}

pub fn linkStatus(ops: anytype, port: u8, phy: u8, out: ?*Link) u16 {
    const link = out orelse {
        ops.logError("phy_link_status: out_link null");
        return err.null_ptr;
    };
    if (!argsOk(port, phy)) {
        ops.logError("phy_link_status: bad args");
        return err.invalid_arg;
    }
    link.* = .{ .up = false, .speed = speed_unknown };
    var bmsr: u16 = 0;
    const r = ops.read(port, phy, reg_bmsr, &bmsr);
    if (r != err.ok) return r;
    link.up = bmsr & bmsr_link_up != 0;
    if (link.up and bmsr & bmsr_an_done != 0) return readSpeed(ops, port, phy, link);
    return err.ok;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

/// A PHY register file. `reset_reads` is how many BMCR reads still show
/// RESET set; `fail_read_at` fails the Nth read (1-based) with 0x203.
const Fake = struct {
    regs: [32]u16 = @splat(0),
    reset_reads: u32 = 0,
    reads: u32 = 0,
    writes: u32 = 0,
    last_reg: u8 = 0xFF,
    last_value: u16 = 0,
    fail_read_at: u32 = 0,
    fail_write: bool = false,
    logs: u32 = 0,

    pub fn read(self: *Fake, _: u8, _: u8, reg: u8, out: *u16) u16 {
        self.reads += 1;
        if (self.reads == self.fail_read_at) return 0x203;
        if (reg == test_sut.reg_bmcr and self.reset_reads > 0) {
            self.reset_reads -= 1;
            out.* = test_sut.bmcr_reset;
            return 0;
        }
        out.* = self.regs[reg];
        return 0;
    }
    pub fn write(self: *Fake, _: u8, _: u8, reg: u8, value: u16) u16 {
        self.writes += 1;
        if (self.fail_write) return 0x203;
        self.last_reg = reg;
        self.last_value = value;
        self.regs[reg] = value & ~test_sut.bmcr_reset;
        return 0;
    }
    pub fn logError(self: *Fake, _: [*:0]const u8) void {
        self.logs += 1;
    }
};

test "bad port or PHY address is refused and logged before any MDIO" {
    var f: Fake = .{};
    var link: test_sut.Link = .{ .up = true, .speed = 4 };
    try std.testing.expectEqual(codes.invalid_arg, test_sut.reset(&f, 2, 1));
    try std.testing.expectEqual(codes.invalid_arg, test_sut.setAdvertise(&f, 0, 32, 0));
    try std.testing.expectEqual(codes.invalid_arg, test_sut.autoNegStart(&f, 9, 0));
    try std.testing.expectEqual(codes.invalid_arg, test_sut.autoNegWait(&f, 0, 40, 10, &link));
    try std.testing.expectEqual(codes.invalid_arg, test_sut.linkStatus(&f, 3, 0, &link));
    try std.testing.expectEqual(codes.null_ptr, test_sut.autoNegWait(&f, 0, 1, 10, null));
    try std.testing.expectEqual(codes.null_ptr, test_sut.linkStatus(&f, 0, 1, null));
    try std.testing.expectEqual(@as(u32, 7), f.logs);
    try std.testing.expectEqual(@as(u32, 0), f.reads + f.writes);
    try std.testing.expect(test_sut.argsOk(1, 31));
}

test "reset writes BMCR.RESET and polls until it clears" {
    var f: Fake = .{ .reset_reads = 3 };
    try std.testing.expectEqual(codes.ok, test_sut.reset(&f, 1, 31));
    try std.testing.expectEqual(test_sut.reg_bmcr, f.last_reg);
    try std.testing.expectEqual(test_sut.bmcr_reset, f.last_value);
    try std.testing.expectEqual(@as(u32, 4), f.reads);
    f = .{ .reset_reads = test_sut.reset_iter_cap };
    try std.testing.expectEqual(codes.hw_timeout, test_sut.reset(&f, 0, 1));
    try std.testing.expectEqual(test_sut.reset_iter_cap, f.reads);
    f = .{ .fail_write = true };
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.reset(&f, 0, 1));
    try std.testing.expectEqual(@as(u32, 0), f.reads);
    f = .{ .reset_reads = 5, .fail_read_at = 2 };
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.reset(&f, 0, 1));
    try std.testing.expectEqual(@as(u32, 1), f.logs);
}

test "advertise ORs the 802.3 selector, auto-neg start kicks BMCR" {
    var f: Fake = .{};
    try std.testing.expectEqual(codes.ok, test_sut.setAdvertise(&f, 0, 1, 0x01E0));
    try std.testing.expectEqual(test_sut.reg_anar, f.last_reg);
    try std.testing.expectEqual(@as(u16, 0x01E1), f.last_value);
    try std.testing.expectEqual(codes.ok, test_sut.autoNegStart(&f, 0, 1));
    try std.testing.expectEqual(test_sut.reg_bmcr, f.last_reg);
    try std.testing.expectEqual(@as(u16, 0x1200), f.last_value);
}

test "ANLPAR decodes to the best common mode" {
    try std.testing.expectEqual(test_sut.speed_100_fd, test_sut.decodeAnlpar(0x01E0));
    try std.testing.expectEqual(test_sut.speed_100_hd, test_sut.decodeAnlpar(0x00E0));
    try std.testing.expectEqual(test_sut.speed_10_fd, test_sut.decodeAnlpar(0x0060));
    try std.testing.expectEqual(test_sut.speed_10_hd, test_sut.decodeAnlpar(0x0020));
    try std.testing.expectEqual(test_sut.speed_unknown, test_sut.decodeAnlpar(0x001F));
}

test "the wait budget is timeout_ms * 100, 65536 for zero and one on wrap" {
    try std.testing.expectEqual(@as(u32, 1000), test_sut.waitBudget(10));
    try std.testing.expectEqual(test_sut.anwait_iter_cap, test_sut.waitBudget(0));
    // 2^30 * 100 = 25 * 2^32, which wraps to 0 in 32 bits.
    try std.testing.expectEqual(@as(u32, 1), test_sut.waitBudget(0x4000_0000));
}

test "auto-neg wait needs AN_DONE and LINK_UP, then reads the partner" {
    var f: Fake = .{};
    var link: test_sut.Link = .{ .up = true, .speed = 4 };
    f.regs[test_sut.reg_bmsr] = test_sut.bmsr_link_up;
    try std.testing.expectEqual(codes.hw_timeout, test_sut.autoNegWait(&f, 0, 1, 1, &link));
    try std.testing.expectEqual(@as(u32, 100), f.reads);
    try std.testing.expectEqual(test_sut.Link{ .up = false, .speed = test_sut.speed_unknown }, link);
    f = .{};
    f.regs[test_sut.reg_bmsr] = test_sut.bmsr_link_up | test_sut.bmsr_an_done;
    f.regs[test_sut.reg_anlpar] = test_sut.anlpar_100_hd | test_sut.anlpar_10_fd;
    try std.testing.expectEqual(codes.ok, test_sut.autoNegWait(&f, 1, 3, 0, &link));
    try std.testing.expectEqual(test_sut.Link{ .up = true, .speed = test_sut.speed_100_hd }, link);
    f.reads = 0;
    f.fail_read_at = 2;
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.autoNegWait(&f, 1, 3, 0, &link));
    try std.testing.expect(!link.up);
    f.reads = 0;
    f.fail_read_at = 1;
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.autoNegWait(&f, 1, 3, 0, &link));
}

test "link status reads ANLPAR only when the link is up and AN is done" {
    var f: Fake = .{};
    var link: test_sut.Link = .{ .up = true, .speed = 4 };
    try std.testing.expectEqual(codes.ok, test_sut.linkStatus(&f, 0, 1, &link));
    try std.testing.expectEqual(test_sut.Link{ .up = false, .speed = test_sut.speed_unknown }, link);
    f.regs[test_sut.reg_bmsr] = test_sut.bmsr_link_up;
    f.regs[test_sut.reg_anlpar] = test_sut.anlpar_100_fd;
    f.reads = 0;
    try std.testing.expectEqual(codes.ok, test_sut.linkStatus(&f, 0, 1, &link));
    try std.testing.expectEqual(test_sut.Link{ .up = true, .speed = test_sut.speed_unknown }, link);
    try std.testing.expectEqual(@as(u32, 1), f.reads);
    f.regs[test_sut.reg_bmsr] |= test_sut.bmsr_an_done;
    try std.testing.expectEqual(codes.ok, test_sut.linkStatus(&f, 0, 1, &link));
    try std.testing.expectEqual(test_sut.Link{ .up = true, .speed = test_sut.speed_100_fd }, link);
    f.reads = 0;
    f.fail_read_at = 1;
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.linkStatus(&f, 0, 1, &link));
    f.reads = 0;
    f.fail_read_at = 2;
    try std.testing.expectEqual(@as(u16, 0x203), test_sut.linkStatus(&f, 0, 1, &link));
}
