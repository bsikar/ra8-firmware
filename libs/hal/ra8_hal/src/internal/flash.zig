//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure logic and register constants for the RA8D2 MRAM driver (RA8FW-1529,
//! HUM Ch 7 & Ch 59).

pub const code_start: usize = 0x0200_0000;
pub const code_size: usize = 0x0010_0000;
pub const write_size_bytes: u32 = 32;
pub const block_size_bytes: u32 = 32;

pub const mram_base: usize = 0x4013_C000;
pub const mram_cmd_base: usize = 0x4012_0000;

pub const off_mrcpfb: u16 = 0x0000;
pub const off_mrcfreq: u16 = 0x0004;
pub const off_mrefreq: u16 = 0x0008;
pub const off_mrcdecc: u16 = 0x0010;
pub const off_mrcraes: u16 = 0x0018;
pub const off_mreraes: u16 = 0x0038;
pub const off_mastat: u16 = 0x2010;
pub const off_mrezs: u16 = 0x0400;
pub const off_mstatr: u16 = 0x2080;
pub const off_mentryr: u16 = 0x2084;
pub const off_mcmdr: u16 = 0x20A0;
pub const off_mrpsc: u16 = 0x2800;
pub const off_mrcpc0: u16 = 0x3000;
const off_mrcpc1: u16 = 0x3004;
const off_mrcbprot0: u16 = 0x3008;
const off_mrcbprot1: u16 = 0x300C;
pub const off_mrcps: u16 = 0x3010;
pub const off_mrcflr: u16 = 0x3030;
pub const off_mrceecc: u16 = 0x3804;

pub const max_mrcfreq_mhz: u16 = 0x00FA;
pub const max_mrefreq_mhz: u8 = 0x7D;
pub const busy_spin_limit: u32 = 0x0001_0000;
pub const maci_spin_limit: u32 = 0x0010_0000;
pub const pe_spin_limit: u32 = 0x0001_0000;

pub const freq_key_shift: u5 = 24;
pub const mrcfreq_key: u32 = 0x1E;
pub const mrefreq_key: u32 = 0xE1;

pub const mrceecc_eccen: u16 = 0x0001;
pub const mrceecc_key_shift: u16 = 0xC000;
pub const mrcdecc_dececen: u16 = 0x0002;
pub const mrcdecc_key_shift: u16 = 0x8C00;

const mrcps_abufemp: u8 = 0x20;
const mrcps_abuffull: u8 = 0x40;
const mrcps_prgbsyc: u8 = 0x80;
pub const mrcps_errors: u8 = 0x03;

pub const mastat_cmdlk: u8 = 0x10;
pub const mstatr_mrdy: u32 = 0x0000_8000;

pub const mentryr_pe_enter: u16 = 0xAA80;
pub const mentryr_read_mode: u16 = 0xAA00;
pub const mentryr_pe_pause: u16 = 0xAAC0;
pub const mentryr_pe_resume: u16 = 0xAA80;
pub const mentryr_pe_mode: u16 = 0x0080;
pub const mentryr_pcka: u16 = 0x0040;

pub const mrpsc_mhspen: u8 = 0x01;
pub const mrcpc0_enable: u16 = 0x8601;
pub const mrcpc0_disable: u16 = 0x8600;
const mrcpc1_enable: u16 = 0x6801;
pub const mrcpc1_disable: u16 = 0x6800;

pub const mrcbprot0_lock: u16 = 0x8800;
const mrcbprot0_unlock: u16 = 0x8801;
pub const mrcbprot1_lock: u16 = 0x4400;
pub const mrcbprot1_unlock: u16 = 0x4401;

pub const mrcflr_key_flush: u16 = 0xC301;

pub const maci_cmd_status_clear: u8 = 0x50;
pub const maci_cmd_forced_stop: u8 = 0xB3;
pub const maci_log_cap: u32 = 32;

pub const world_ns: u8 = 0;
pub const world_s: u8 = 1;

pub const mrcbprot_key_byte_mask: u16 = 0xFF00;
pub const mrcbprot_key_ns: u16 = 0x8800;
pub const mrcbprot_key_s: u16 = 0x4400;
pub const mrcbprot_secure_bit: usize = 0x0008_0000;

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_out_of_range: u16 = 0x208;

/// Mirrors `ra8_flash_cfg_t`.
pub const Cfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

/// Mirrors `ra8_flash_status_ext_t`.
pub const StatusExt = extern struct {
    mrcps: u8 = 0,
    mastat: u8 = 0,
    mrezs: u8 = 0,
    mcmdr: u16 = 0,
    mstatr: u32 = 0,
};

/// Mirrors `ra8_flash_runtime_t`.
pub const Runtime = extern struct {
    cb: ?*const anyopaque = null,
    user_ctx: ?*anyopaque = null,
    initialized: bool = false,
    prefetch_on: bool = false,
    win_low: usize = 0,
    win_high: usize = 0,
};

comptime {
    if (@sizeOf(Cfg) != 6 or @alignOf(Cfg) != 2) @compileError("ra8_flash_cfg_t layout");
    if (@offsetOf(StatusExt, "mcmdr") != 4 or @offsetOf(StatusExt, "mstatr") != 8 or @sizeOf(StatusExt) != 12) {
        @compileError("ra8_flash_status_ext_t layout");
    }
    if (@offsetOf(Runtime, "initialized") != 2 * @sizeOf(usize) or @offsetOf(Runtime, "win_low") != 3 * @sizeOf(usize)) {
        @compileError("ra8_flash_runtime_t layout");
    }
}

pub fn regAddr(off: u16) usize {
    return mram_base + @as(usize, off);
}

pub fn mrcfreqWord(mhz: u16) u32 {
    return (mrcfreq_key << freq_key_shift) | @as(u32, mhz);
}

pub fn mrefreqWord(mhz: u8) u32 {
    return (mrefreq_key << freq_key_shift) | @as(u32, mhz);
}

pub fn mrceeccWord(enable: bool) u16 {
    return mrceecc_key_shift | (if (enable) mrceecc_eccen else @as(u16, 0));
}

pub fn mrcdeccWord(enable: bool) u16 {
    return mrcdecc_key_shift | (if (enable) mrcdecc_dececen else @as(u16, 0));
}

pub fn validateInitFreq(mrcfreq_mhz: u16, mrefreq_mhz: u8) bool {
    return mrcfreq_mhz <= max_mrcfreq_mhz and mrefreq_mhz <= max_mrefreq_mhz;
}

pub fn programGateReg(world: u8, enable: bool) struct { off: u16, value: u16 } {
    if (world == world_s) {
        return .{ .off = off_mrcpc1, .value = if (enable) mrcpc1_enable else mrcpc1_disable };
    }
    return .{ .off = off_mrcpc0, .value = if (enable) mrcpc0_enable else mrcpc0_disable };
}

pub fn blockProtectReg(world: u8, lock: bool) struct { off: u16, value: u16 } {
    if (world == world_s) {
        return .{ .off = off_mrcbprot1, .value = if (lock) mrcbprot1_lock else mrcbprot1_unlock };
    }
    return .{ .off = off_mrcbprot0, .value = if (lock) mrcbprot0_lock else mrcbprot0_unlock };
}

pub fn windowAllows(addr: usize, len: u32, win_low: usize, win_high: usize) bool {
    if (win_low == 0 and win_high == 0) return true;
    if (win_low > win_high or addr < win_low or addr > win_high) return false;
    return @as(usize, len) <= (win_high - addr);
}

fn validateWriteBlock(mram_addr: u32, len: u32, win_low: usize, win_high: usize) u16 {
    if (len == 0 or len > write_size_bytes) return err_invalid_arg;
    const end_excl: u64 = @as(u64, mram_addr) + @as(u64, len);
    const code_lo: u64 = code_start;
    const code_hi: u64 = code_start + code_size;
    if (@as(u64, mram_addr) < code_lo or end_excl > code_hi) return err_invalid_arg;
    const page_mask: u64 = write_size_bytes - 1;
    if ((@as(u64, mram_addr) & ~page_mask) != ((end_excl - 1) & ~page_mask)) {
        return err_invalid_arg;
    }
    if (!windowAllows(@as(usize, mram_addr), len, win_low, win_high)) {
        return err_out_of_range;
    }
    return ok;
}

pub fn lockSetReg(addr: usize, lock_bits: u16) ?u16 {
    const code_lo: usize = code_start;
    const code_hi: usize = code_start + code_size;
    if (addr < code_lo or addr >= code_hi) return null;
    const key: u16 = lock_bits & mrcbprot_key_byte_mask;
    if (key != mrcbprot_key_ns and key != mrcbprot_key_s) return null;
    return if ((addr & mrcbprot_secure_bit) != 0) off_mrcbprot1 else off_mrcbprot0;
}

pub fn bufferReady(mrcps: u8) bool {
    return (mrcps & mrcps_prgbsyc) == 0 and (mrcps & mrcps_abuffull) == 0;
}

pub fn commitDone(mrcps: u8) bool {
    return (mrcps & mrcps_abufemp) != 0 and (mrcps & mrcps_prgbsyc) == 0;
}

const std = @import("std");
const flash = @This();

test "freq and ecc register words" {
    try std.testing.expectEqual(@as(u32, 0x1E00_00FA), flash.mrcfreqWord(250));
    try std.testing.expectEqual(@as(u32, 0xE100_007D), flash.mrefreqWord(125));
    try std.testing.expectEqual(@as(u16, 0xC001), flash.mrceeccWord(true));
    try std.testing.expectEqual(@as(u16, 0xC000), flash.mrceeccWord(false));
    try std.testing.expectEqual(@as(u16, 0x8C02), flash.mrcdeccWord(true));
    try std.testing.expectEqual(@as(u16, 0x8C00), flash.mrcdeccWord(false));
    try std.testing.expect(flash.validateInitFreq(250, 125));
    try std.testing.expect(!flash.validateInitFreq(251, 125));
    try std.testing.expect(!flash.validateInitFreq(250, 126));
}

test "window allows and write block validation" {
    try std.testing.expect(flash.windowAllows(0xFFFF_FFF0, 0x20, 0, 0));
    try std.testing.expect(flash.windowAllows(0x0200_0100, 32, 0x0200_0100, 0x0200_0200));
    try std.testing.expect(!flash.windowAllows(0x0200_01F0, 32, 0x0200_0100, 0x0200_0200));

    try std.testing.expectEqual(flash.ok, flash.validateWriteBlock(0x0200_0000, 32, 0, 0));
    try std.testing.expectEqual(flash.err_invalid_arg, flash.validateWriteBlock(0x0200_0000, 0, 0, 0));
    try std.testing.expectEqual(flash.err_invalid_arg, flash.validateWriteBlock(0x0200_0010, 32, 0, 0));
    try std.testing.expectEqual(flash.err_out_of_range, flash.validateWriteBlock(0x0200_0000, 32, 0x0200_1000, 0x0200_2000));
}

test "program gate, block protect, lock_set and mrcps helpers" {
    const en = flash.programGateReg(flash.world_s, true);
    try std.testing.expectEqual(flash.off_mrcpc1, en.off);
    try std.testing.expectEqual(flash.mrcpc1_enable, en.value);

    const ns_dis = flash.blockProtectReg(flash.world_ns, false);
    try std.testing.expectEqual(flash.off_mrcbprot0, ns_dis.off);
    try std.testing.expectEqual(flash.mrcbprot0_unlock, ns_dis.value);

    try std.testing.expectEqual(@as(?u16, flash.off_mrcbprot0), flash.lockSetReg(0x0200_0000, 0x8801));
    try std.testing.expectEqual(@as(?u16, flash.off_mrcbprot1), flash.lockSetReg(0x0208_0000, 0x4401));
    try std.testing.expectEqual(@as(?u16, null), flash.lockSetReg(0x01FF_FFFF, 0x8801));
    try std.testing.expectEqual(@as(?u16, null), flash.lockSetReg(0x0200_0000, 0x1200));

    try std.testing.expect(flash.bufferReady(0));
    try std.testing.expect(!flash.bufferReady(flash.mrcps_prgbsyc));
    try std.testing.expect(!flash.bufferReady(flash.mrcps_abuffull));
    try std.testing.expect(flash.commitDone(flash.mrcps_abufemp));
    try std.testing.expect(!flash.commitDone(0));
    try std.testing.expect(!flash.commitDone(flash.mrcps_abufemp | flash.mrcps_prgbsyc));
}

test "windowAllows handles high addresses and inverted windows without overflow" {
    try std.testing.expect(!flash.windowAllows(std.math.maxInt(usize) - 4, 16, 0x0200_0000, 0x0210_0000));
    try std.testing.expect(!flash.windowAllows(0x0200_0000, 32, 0x0210_0000, 0x0200_0000));
    try std.testing.expect(flash.windowAllows(0x0200_0000, 32, 0x0200_0000, 0x0200_0020));
    try std.testing.expect(!flash.windowAllows(0x0200_0000, 33, 0x0200_0000, 0x0200_0020));
}
