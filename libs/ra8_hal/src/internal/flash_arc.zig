//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Anti-rollback counter (ARC) logic, moved out of ra8_flash_config.c
//! (RA8FW-802). HUM Ch 59.7.4. SEC and NSEC counts are popcounts of the
//! OFS words; OEMBL goes through the MACI read so RSIP can intercept it.

const arc_sec: u8 = 0;
pub const arc_oembl: u8 = 1;
pub const arc_nsec_0: u8 = 2;
pub const arc_count: u8 = 6;

pub const mram_base: usize = 0x4013C000;
pub const off_mastat: usize = 0x2010;
pub const off_mcntselr: usize = 0x2048;
pub const off_mcntdtr0: usize = 0x204C;
pub const off_mcntdtr1: usize = 0x2050;
pub const mastat_cmdlk: u8 = 0x10;
pub const mcntselr_mask: u8 = 0x07;

pub const cmd_increment: u8 = 0x35;
pub const cmd_read: u8 = 0x39;
pub const cmd_final: u8 = 0xD0;
pub const spin_limit: u32 = 0x00100000;

pub const arccs_addr: usize = 0x02E17932;
pub const sec_addr: usize = 0x02F27E00;
const nsec_addr: usize = 0x02F27E08;
pub const sec_max: u32 = 64;
pub const oembl_max: u32 = 64;
pub const nsec_single: u32 = 256;
pub const nsec_multiple: u32 = 64;
pub const max_words: u32 = 16;

/// MCNTSELR value for an ARC id (0 for anything out of range).
pub fn mcntselr(id: u8) u8 {
    return switch (id) {
        arc_sec => 1,
        arc_oembl => 2,
        2...5 => 4 + (id - arc_nsec_0),
        else => 0,
    };
}

/// ARCCS.ARCNS == 1 selects one 256-bit NSEC counter.
pub fn nsecSingle(arccs: u16) bool {
    return arccs & 0x03 == 1;
}

pub fn maxCount(id: u8, arccs: u16) u32 {
    if (id == arc_sec) return sec_max;
    if (id == arc_oembl) return oembl_max;
    return if (nsecSingle(arccs)) nsec_single else nsec_multiple;
}

/// Words per NSEC counter and the first word index for `id`.
fn nsecSpan(id: u8, arccs: u16) struct { first: u32, words: u32 } {
    const per: u32 = @min(if (nsecSingle(arccs)) @as(u32, 16) else 2, max_words);
    const slot: u32 = switch (id) {
        2 => 0,
        3 => 1,
        4 => 2,
        else => 3,
    };
    return .{ .first = per * slot, .words = per };
}

/// Sum of set bits over `n` consecutive u32 words at `addr`.
fn popWords(hw: anytype, addr: usize, n: u32) u32 {
    var count: u32 = 0;
    var w: u32 = 0;
    while (w < n) : (w += 1) count += @popCount(hw.read32(addr + @as(usize, w) * 4));
    return count;
}

/// Count for SEC or an NSEC counter, read straight from OFS.
pub fn ofsCount(hw: anytype, id: u8) u32 {
    if (id == arc_sec) return popWords(hw, sec_addr, sec_max >> 5);
    const span = nsecSpan(id, hw.read16(arccs_addr));
    return popWords(hw, nsec_addr + @as(usize, span.first) * 4, span.words);
}

// --- tests ---

const std = @import("std");
const arc = @This();

const expectEqual = std.testing.expectEqual;

/// OFS words: ARC_SEC (2 words) then ARC_NSEC (up to 64 words), plus ARCCS.
const Fake = struct {
    arccs: u16 = 0,
    sec: [2]u32 = .{ 0, 0 },
    nsec: [64]u32 = @splat(0),

    pub fn read16(self: *const Fake, a: usize) u16 {
        std.debug.assert(a == arc.arccs_addr);
        return self.arccs;
    }
    pub fn read32(self: *const Fake, a: usize) u32 {
        if (a >= arc.nsec_addr) return self.nsec[(a - arc.nsec_addr) / 4];
        return self.sec[(a - arc.sec_addr) / 4];
    }
};

test "MCNTSELR follows the HUM map and rejects out-of-range ids" {
    try expectEqual(@as(u8, 1), arc.mcntselr(arc.arc_sec));
    try expectEqual(@as(u8, 2), arc.mcntselr(arc.arc_oembl));
    try expectEqual(@as(u8, 4), arc.mcntselr(2));
    try expectEqual(@as(u8, 5), arc.mcntselr(3));
    try expectEqual(@as(u8, 6), arc.mcntselr(4));
    try expectEqual(@as(u8, 7), arc.mcntselr(5));
    try expectEqual(@as(u8, 0), arc.mcntselr(arc.arc_count));
}

test "maximum count per id and ARCNS mode" {
    try expectEqual(@as(u32, 64), arc.maxCount(arc.arc_sec, 1));
    try expectEqual(@as(u32, 64), arc.maxCount(arc.arc_oembl, 1));
    try expectEqual(@as(u32, 256), arc.maxCount(2, 1));
    try expectEqual(@as(u32, 256), arc.maxCount(5, 0xFFFD));
    try expectEqual(@as(u32, 64), arc.maxCount(2, 0));
    try expectEqual(@as(u32, 64), arc.maxCount(3, 3));
}

test "NSEC spans: 16 words per slot single, 2 words per slot multiple" {
    const single = arc.nsecSpan(4, 1);
    try expectEqual(@as(u32, 32), single.first);
    try expectEqual(@as(u32, 16), single.words);
    const multi = arc.nsecSpan(5, 2);
    try expectEqual(@as(u32, 6), multi.first);
    try expectEqual(@as(u32, 2), multi.words);
    try expectEqual(@as(u32, 0), arc.nsecSpan(2, 2).first);
    try expectEqual(@as(u32, 2), arc.nsecSpan(3, 2).first);
}

test "SEC count is the popcount of its two words only" {
    var hw = Fake{};
    hw.sec = .{ 0xFFFF_FFFF, 0x0000_0007 };
    hw.nsec[0] = 0xFFFF_FFFF; // next OFS word must not be counted
    try expectEqual(@as(u32, 35), arc.ofsCount(&hw, arc.arc_sec));
}

test "NSEC count reads only its own slot" {
    var hw = Fake{ .arccs = 2 };
    hw.nsec[2] = 0x0000_000F;
    hw.nsec[3] = 0x8000_0001;
    hw.nsec[4] = 0xFFFF_FFFF;
    try expectEqual(@as(u32, 6), arc.ofsCount(&hw, 3));
    try expectEqual(@as(u32, 0), arc.ofsCount(&hw, 2));
    hw.arccs = 1;
    try expectEqual(@as(u32, 6 + 32), arc.ofsCount(&hw, 2));
}

test "popWords sums n consecutive words" {
    var hw = Fake{};
    hw.nsec[10] = 0x3;
    hw.nsec[11] = 0x30;
    try expectEqual(@as(u32, 4), arc.popWords(&hw, arc.nsec_addr + 40, 2));
    try expectEqual(@as(u32, 2), arc.popWords(&hw, arc.nsec_addr + 40, 1));
    try expectEqual(@as(u32, 0), arc.popWords(&hw, arc.nsec_addr + 40, 0));
}
