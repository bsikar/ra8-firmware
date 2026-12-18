//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CAN FD acceptance filter list (RA8FW-583), ported from ra8_canfd_afl.c.
//! Validation, word packing and the write sequence for page 0; register
//! access comes in through a `regs` value so the host tests can record it.

pub const ok: u16 = 0x000;
pub const invalid_arg: u16 = 0x103;

/// Mirrors ra8_canfd_afl_rule_t (12 bytes).
pub const Rule = extern struct {
    id: u32,
    mask: u32,
    extended: bool,
    rtr: bool,
    target_rx: u8,
};

pub const rule_capacity: u8 = 16;
pub const rx_fifo_count: u8 = 2;

pub const id_std_mask: u32 = 0x0000_07FF;
pub const id_ext_mask: u32 = 0x1FFF_FFFF;
pub const id_rtr: u32 = 1 << 30;
pub const id_ide: u32 = 1 << 31;
pub const gaflm_rtrm: u32 = 1 << 30;
pub const gaflm_idem: u32 = 1 << 31;
pub const gaflp1_fdp0: u32 = 1 << 0;
pub const ectr_aflpn_mask: u32 = 0xF;
pub const ectr_afldae: u32 = 1 << 8;
pub const cfg0_rnc0_shift: u5 = 16;
pub const cfg0_rnc0_mask: u32 = 0x1F;
const page0: u32 = 0;

/// HUM Ch 41.2.17 to 41.2.22 (p 2734 to 2740).
pub const off_ectr: usize = 0x028;
pub const off_cfg0: usize = 0x02C;
pub const off_gafl: usize = 0x120;
pub const gafl_stride: usize = 16;

fn idMask(rule: Rule) u32 {
    return if (rule.extended) id_ext_mask else id_std_mask;
}

fn validateRule(rule: Rule) u16 {
    if (rule.target_rx >= rx_fifo_count) return invalid_arg;
    const m = idMask(rule);
    if (rule.id & ~m != 0 or rule.mask & ~m != 0) return invalid_arg;
    return ok;
}

pub fn validate(rules: []const Rule) u16 {
    for (rules) |r| {
        const v = validateRule(r);
        if (v != ok) return v;
    }
    return ok;
}

fn idWord(rule: Rule) u32 {
    var w = rule.id & idMask(rule);
    if (rule.extended) w |= id_ide;
    if (rule.rtr) w |= id_rtr;
    return w;
}

fn maskWord(rule: Rule) u32 {
    return (rule.mask & idMask(rule)) | gaflm_idem | gaflm_rtrm;
}

pub fn p1Word(rule: Rule) u32 {
    return gaflp1_fdp0 << @intCast(rule.target_rx);
}

pub fn cfg0With(cfg0: u32, count: u8) u32 {
    const field = cfg0_rnc0_mask << cfg0_rnc0_shift;
    return (cfg0 & ~field) | ((@as(u32, count) & cfg0_rnc0_mask) << cfg0_rnc0_shift);
}

/// Opens the AFL window on page 0, sets RNC0, writes each slot, re-locks.
/// The caller has already validated `rules` (1..rule_capacity entries).
pub fn program(regs: anytype, rules: []const Rule) void {
    regs.write(off_ectr, (page0 & ectr_aflpn_mask) | ectr_afldae);
    regs.write(off_cfg0, cfg0With(regs.read(off_cfg0), @intCast(rules.len)));
    for (rules, 0..) |r, i| {
        const slot = off_gafl + i * gafl_stride;
        regs.write(slot + 0x0, idWord(r));
        regs.write(slot + 0x4, maskWord(r));
        regs.write(slot + 0x8, 0);
        regs.write(slot + 0xC, p1Word(r));
    }
    regs.write(off_ectr, 0);
}

// --- tests ---

const std = @import("std");
const afl = @This();

/// Records every register write in order; reads return `cfg0`.
const Regs = struct {
    offs: [80]usize = undefined,
    vals: [80]u32 = undefined,
    n: usize = 0,
    cfg0: u32 = 0,

    pub fn read(self: *Regs, offset: usize) u32 {
        std.debug.assert(offset == afl.off_cfg0);
        return self.cfg0;
    }
    pub fn write(self: *Regs, offset: usize, value: u32) void {
        self.offs[self.n] = offset;
        self.vals[self.n] = value;
        self.n += 1;
    }
};

fn std_rule(id: u32, mask: u32, rx: u8) afl.Rule {
    return .{ .id = id, .mask = mask, .extended = false, .rtr = false, .target_rx = rx };
}

test "the rule layout matches ra8_canfd_afl_rule_t" {
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(afl.Rule));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(afl.Rule, "extended"));
    try std.testing.expectEqual(@as(usize, 9), @offsetOf(afl.Rule, "rtr"));
    try std.testing.expectEqual(@as(usize, 10), @offsetOf(afl.Rule, "target_rx"));
}

test "validation bounds the FIFO and the ID width" {
    try std.testing.expectEqual(afl.ok, afl.validateRule(std_rule(0x7FF, 0x7FF, 1)));
    try std.testing.expectEqual(afl.invalid_arg, afl.validateRule(std_rule(0x123, 0x7FF, 2)));
    try std.testing.expectEqual(afl.invalid_arg, afl.validateRule(std_rule(0x800, 0x7FF, 0)));
    try std.testing.expectEqual(afl.invalid_arg, afl.validateRule(std_rule(0x100, 0x800, 0)));
    var ext = std_rule(0x1FFF_FFFF, 0x1FFF_FFFF, 0);
    ext.extended = true;
    try std.testing.expectEqual(afl.ok, afl.validateRule(ext));
    ext.id = 0x2000_0000;
    try std.testing.expectEqual(afl.invalid_arg, afl.validateRule(ext));
    ext.id = 1;
    ext.mask = 0x2000_0000;
    try std.testing.expectEqual(afl.invalid_arg, afl.validateRule(ext));
}

test "validate stops at the first bad rule" {
    const rules = [_]afl.Rule{ std_rule(1, 1, 0), std_rule(1, 1, 5), std_rule(0x900, 1, 0) };
    try std.testing.expectEqual(afl.ok, afl.validate(rules[0..1]));
    try std.testing.expectEqual(afl.invalid_arg, afl.validate(&rules));
}

test "ID, mask and pointer words carry the flag bits" {
    var r = std_rule(0x123, 0x7F0, 1);
    try std.testing.expectEqual(@as(u32, 0x123), afl.idWord(r));
    try std.testing.expectEqual(@as(u32, 0xC000_07F0), afl.maskWord(r));
    try std.testing.expectEqual(@as(u32, 2), afl.p1Word(r));
    r.extended = true;
    r.rtr = true;
    r.id = 0x1ABC_DEF0;
    try std.testing.expectEqual(@as(u32, 0xDABC_DEF0), afl.idWord(r));
    try std.testing.expectEqual(@as(u32, 1), afl.p1Word(std_rule(0, 0, 0)));
}

test "cfg0 keeps the other bits and sets RNC0" {
    try std.testing.expectEqual(@as(u32, 0xFFE3_FFFF | (3 << 16)), afl.cfg0With(0xFFFF_FFFF, 3));
    try std.testing.expectEqual(@as(u32, 16 << 16), afl.cfg0With(0, 16));
}

test "program writes the window, count and each slot in order" {
    var regs: Regs = .{ .cfg0 = 0x0000_00AA };
    const rules = [_]afl.Rule{ std_rule(0x10, 0x7FF, 0), std_rule(0x20, 0x7F0, 1) };
    afl.program(&regs, &rules);
    try std.testing.expectEqual(@as(usize, 2 + 4 * 2 + 1), regs.n);
    try std.testing.expectEqual(afl.off_ectr, regs.offs[0]);
    try std.testing.expectEqual(@as(u32, 0x100), regs.vals[0]);
    try std.testing.expectEqual(afl.off_cfg0, regs.offs[1]);
    try std.testing.expectEqual(@as(u32, 0x0002_00AA), regs.vals[1]);
    try std.testing.expectEqual(@as(usize, 0x130), regs.offs[6]);
    try std.testing.expectEqual(@as(u32, 0x20), regs.vals[6]);
    try std.testing.expectEqual(@as(usize, 0x138), regs.offs[8]);
    try std.testing.expectEqual(@as(u32, 0), regs.vals[8]);
    try std.testing.expectEqual(@as(usize, 0x13C), regs.offs[9]);
    try std.testing.expectEqual(@as(u32, 2), regs.vals[9]);
    try std.testing.expectEqual(afl.off_ectr, regs.offs[10]);
    try std.testing.expectEqual(@as(u32, 0), regs.vals[10]);
}

test "a full page reaches the last slot" {
    var regs: Regs = .{};
    var rules: [afl.rule_capacity]afl.Rule = undefined;
    for (&rules, 0..) |*r, i| r.* = std_rule(@intCast(i), 0x7FF, 0);
    afl.program(&regs, &rules);
    try std.testing.expectEqual(@as(usize, 0x120 + 15 * 16 + 0xC), regs.offs[regs.n - 2]);
    try std.testing.expectEqual(@as(u32, 16 << 16), regs.vals[1]);
}
