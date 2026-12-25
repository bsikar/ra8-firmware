//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Start-up area and configuration-set words moved out of
//! ra8_flash_config.c (RA8FW-808), plus the extra-MRAM write / erase
//! bounds and packing (RA8FW-810). HUM Ch 7 p 278, Ch 59.7.4.5 / 59.7.4.8.

pub const mram_base: usize = 0x4013C000;
pub const off_msaddr: usize = 0x2030;
pub const off_mstatr: usize = 0x2080;
pub const off_msuasmon: usize = 0x20DC;
pub const off_msuacr: usize = 0x20E8;

pub const ofs_start: u32 = 0x02C9F000;
pub const ofs_size: u32 = 0x00001000;
pub const extra_start: u32 = 0x02E07600;
pub const extra_size: u32 = 0x00010400;
pub const startup_addr: u32 = 0x02C9F070;
/// PBPS, POFSPS, REVOKE, HUK-zeroize enable and ARC start here; the general
/// write path stops short of them. HUM Ch 59.7.4.5 Table 59.15 p 3592.
pub const extra_locked_start: u32 = 0x02E17700;
pub const page_bytes: u32 = 32;
pub const set_bytes: u32 = 16;

pub const word_count: usize = 8;
pub const cmd_program: u8 = 0xE8;
pub const cmd_config_set: u8 = 0x40;
pub const cmd_word_count: u8 = 0x08;
pub const cmd_final: u8 = 0xD0;
pub const maci_spin_limit: u32 = 0x00100000;
pub const mstatr_any_err: u32 = 0x00B85020;

/// ra8_flash_startup_t: default 0, alternate 1, btflg 2 (the last valid one).
const startup_default: u8 = 0;
const startup_alternate: u8 = 1;
pub const startup_max: u8 = 2;

pub fn reg(off: usize) usize {
    return mram_base + off;
}

pub const Region = enum { none, ofs, extra };

/// Which MACI target a configuration-set address falls in.
pub fn region(addr: u32) Region {
    if (addr >= ofs_start and addr - ofs_start < ofs_size) return .ofs;
    if (addr >= extra_start and addr - extra_start < extra_size) return .extra;
    return .none;
}

/// Program (0xE8) for the extra-MRAM data area, Configuration Set (0x40)
/// for OFS; Config-Set leaves the data area blank and sets CFGSETERR.
pub fn opener(r: Region) u8 {
    return if (r == .extra) cmd_program else cmd_config_set;
}

/// MSUACR: key 0x6600 with SAS bit 0 set for the alternate area.
pub fn msuacrWord(target: u8) u16 {
    return 0x6600 | @as(u16, @intFromBool(target == startup_alternate));
}

/// The BTFLG configuration set: all ones, word 3 bit 15 = 1 for default.
pub fn startupWords(target: u8) [word_count]u16 {
    var words: [word_count]u16 = @splat(0xFFFF);
    const btflg: u16 = if (target == startup_default) 0x8000 else 0x0000;
    words[3] = btflg | 0x1FFF;
    return words;
}

pub const Flags = struct { btflg: u8, fspr: u8 };

/// MSUASMON: BTFLG in bit 31, FSPR in bit 15.
pub fn startupFlags(v: u32) Flags {
    return .{
        .btflg = @intFromBool(v & 0x80000000 != 0),
        .fspr = @intFromBool(v & 0x00008000 != 0),
    };
}

/// ra8_flash_extra_mram_write bounds, in the C's order: 1..32 bytes, at or
/// above the extra window, ending at or before the locked area, one page.
pub fn writeOk(addr: u32, len: u32) bool {
    if (len == 0 or len > page_bytes) return false;
    if (addr < extra_start) return false;
    const end_excl: u64 = @as(u64, addr) + @as(u64, len);
    if (end_excl > extra_locked_start) return false;
    const page: u64 = ~@as(u64, page_bytes - 1);
    return (@as(u64, addr) & page) == ((end_excl - 1) & page);
}

/// One config set: src[done..done+16] as little-endian halfwords, with any
/// byte at or past src.len padded to 0xFF.
pub fn packWords(src: []const u8, done: u32) [word_count]u16 {
    var words: [word_count]u16 = undefined;
    for (&words, 0..) |*w, i| {
        const at = done + @as(u32, @intCast(i)) * 2;
        const lo: u16 = if (at < src.len) src[at] else 0xFF;
        const hi: u16 = if (at + 1 < src.len) src[at + 1] else 0xFF;
        w.* = lo | hi << 8;
    }
    return words;
}

const std = @import("std");
const cfg = @This();
const expectEqual = std.testing.expectEqual;

test "region accepts the OFS and extra-MRAM windows only" {
    try expectEqual(cfg.Region.ofs, cfg.region(0x02C9F000));
    try expectEqual(cfg.Region.ofs, cfg.region(0x02C9FFFF));
    try expectEqual(cfg.Region.none, cfg.region(0x02CA0000));
    try expectEqual(cfg.Region.none, cfg.region(0x02C9EFFF));
    try expectEqual(cfg.Region.extra, cfg.region(0x02E07600));
    try expectEqual(cfg.Region.extra, cfg.region(0x02E179FF));
    try expectEqual(cfg.Region.none, cfg.region(0x02E17A00));
    try expectEqual(cfg.Region.none, cfg.region(0xFFFFFFFF));
}

test "opener is Program for extra MRAM and Config Set for OFS" {
    try expectEqual(@as(u8, 0xE8), cfg.opener(.extra));
    try expectEqual(@as(u8, 0x40), cfg.opener(.ofs));
}

test "MSUACR word carries key 0x66 and the alternate bit" {
    try expectEqual(@as(u16, 0x6600), cfg.msuacrWord(cfg.startup_default));
    try expectEqual(@as(u16, 0x6601), cfg.msuacrWord(cfg.startup_alternate));
    try expectEqual(@as(u16, 0x6600), cfg.msuacrWord(cfg.startup_max));
    try expectEqual(@as(usize, 0x4013E0E8), cfg.reg(cfg.off_msuacr));
}

test "BTFLG configuration set is all ones except word 3" {
    const d = cfg.startupWords(cfg.startup_default);
    const a = cfg.startupWords(cfg.startup_alternate);
    try expectEqual(@as(u16, 0x9FFF), d[3]);
    try expectEqual(@as(u16, 0x1FFF), a[3]);
    for (d, 0..) |w, i| if (i != 3) try expectEqual(@as(u16, 0xFFFF), w);
    try expectEqual(@as(u32, 0x02C9F070), cfg.startup_addr);
}

test "MSUASMON decodes BTFLG bit 31 and FSPR bit 15" {
    const both = cfg.startupFlags(0x80008000);
    try expectEqual(@as(u8, 1), both.btflg);
    try expectEqual(@as(u8, 1), both.fspr);
    const none = cfg.startupFlags(0x7FFF7FFF);
    try expectEqual(@as(u8, 0), none.btflg);
    try expectEqual(@as(u8, 0), none.fspr);
}

test "extra-MRAM write accepts 1..32 bytes inside one page below the lock" {
    try expectEqual(true, cfg.writeOk(0x02E07600, 32));
    try expectEqual(true, cfg.writeOk(0x02E07610, 16));
    try expectEqual(true, cfg.writeOk(0x02E176E0, 32));
    try expectEqual(false, cfg.writeOk(0x02E07600, 0));
    try expectEqual(false, cfg.writeOk(0x02E07600, 33));
    try expectEqual(false, cfg.writeOk(0x02E075E0, 32));
    try expectEqual(false, cfg.writeOk(0x02E17700, 1));
    try expectEqual(false, cfg.writeOk(0x02E07610, 32));
}

test "packWords packs little-endian halfwords and pads past len" {
    const src = [_]u8{ 0x11, 0x22, 0x33 };
    const w = cfg.packWords(&src, 0);
    try expectEqual(@as(u16, 0x2211), w[0]);
    try expectEqual(@as(u16, 0xFF33), w[1]);
    for (w[2..]) |x| try expectEqual(@as(u16, 0xFFFF), x);
}

test "packWords takes the second config set from offset 16" {
    var src: [32]u8 = undefined;
    for (&src, 0..) |*b, i| b.* = @intCast(i);
    const w = cfg.packWords(&src, cfg.set_bytes);
    try expectEqual(@as(u16, 0x1110), w[0]);
    try expectEqual(@as(u16, 0x1F1E), w[7]);
}

test "writeOk rejects u32 wraparound addresses past extra_locked_start" {
    try expectEqual(false, cfg.writeOk(0xFFFF_FFE0, 32));
    try expectEqual(false, cfg.writeOk(0xFFFF_FFF0, 16));
    try expectEqual(false, cfg.writeOk(0xFFFF_FFFF, 1));
}
