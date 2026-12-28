//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M PMSAv8 MPU configuration for Raspberry Pi RP2350 (Cortex-M33,
//! 8 hardware regions) (RA8FW-1828).
//!
//! Provides pure-Zig region encoding (`RBAR`/`RLAR`/`MAIR0`), 32-byte
//! alignment, overlap and W^X enforcement, canonical RP2350 flash/SRAM/MMIO
//! region map, and hardware programming gated on `is_cortex_m33`.

const std = @import("std");
const builtin = @import("builtin");

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const hw_region_count: usize = 8;
pub const granularity_bytes: u32 = 32;

/// Armv8-M PMSAv8 MPU MMIO registers.
pub const regs = struct {
    pub const mpu_type: usize = 0xE000_ED90;
    pub const mpu_ctrl: usize = 0xE000_ED94;
    pub const mpu_rnr: usize = 0xE000_ED98;
    pub const mpu_rbar: usize = 0xE000_ED9C;
    pub const mpu_rlar: usize = 0xE000_EDA0;
    pub const mpu_mair0: usize = 0xE000_EDC0;
    pub const mpu_mair1: usize = 0xE000_EDC4;

    pub const ctrl_enable: u32 = 1 << 0;
    pub const ctrl_hfnmiena: u32 = 1 << 1;
    pub const ctrl_privdefena: u32 = 1 << 2;

    pub const rbar_base_mask: u32 = 0xFFFF_FFE0;
    pub const rbar_sh_shift: u5 = 3;
    pub const rbar_ap_shift: u5 = 1;
    pub const rbar_xn_bit: u32 = 1 << 0;

    pub const rlar_limit_mask: u32 = 0xFFFF_FFE0;
    pub const rlar_attr_shift: u5 = 1;
    pub const rlar_en_bit: u32 = 1 << 0;
};

/// Canonical MAIR0 attribute slots for RP2350:
/// - Slot 0 (`0xFF`): Normal memory, Write-Back RW-allocate (Flash/SRAM).
/// - Slot 1 (`0x44`): Normal memory, Inner/Outer Non-Cacheable (DMA buffers).
/// - Slot 2 (`0x00`): Device-nGnRnE (RP2350 peripherals & SIO).
pub const AttrIndex = enum(u3) {
    normal_wb = 0,
    normal_nc = 1,
    device_ngnrne = 2,
};

pub const mair0_rp2350: u32 = (0x00 << 16) | (0x44 << 8) | 0xFF;

pub const Shareability = enum(u2) {
    non_shareable = 0b00,
    outer_shareable = 0b10,
    inner_shareable = 0b11,
};

/// PMSAv8 AP[2:1] encodings.
pub const AccessPerm = enum(u2) {
    kernel_rw_user_none = 0b00,
    kernel_rw_user_rw = 0b01,
    kernel_ro_user_none = 0b10,
    kernel_ro_user_ro = 0b11,
};

pub const Region = struct {
    base: u32,
    size: u32,
    ap: AccessPerm,
    executable: bool,
    shareable: Shareability = .non_shareable,
    attr: AttrIndex,
};

pub const EncodedRegion = extern struct {
    rbar: u32 = 0,
    rlar: u32 = 0,
};

pub const MpuError = error{
    TooManyRegions,
    ZeroSize,
    UnalignedBase,
    UnalignedSize,
    AddressOverflow,
    WriteExecuteViolation,
    OverlappingRegions,
};

/// Validate a single PMSAv8 region (alignment, bounds, and strict W^X).
pub fn validateRegion(r: Region) MpuError!void {
    if (r.size == 0) return MpuError.ZeroSize;
    if ((r.base & (granularity_bytes - 1)) != 0) return MpuError.UnalignedBase;
    if ((r.size & (granularity_bytes - 1)) != 0) return MpuError.UnalignedSize;
    if (@as(u64, r.base) + @as(u64, r.size) > 0x1_0000_0000) return MpuError.AddressOverflow;

    const writable = r.ap == .kernel_rw_user_none or r.ap == .kernel_rw_user_rw;
    if (writable and r.executable) return MpuError.WriteExecuteViolation;
}

/// Encode a validated region into PMSAv8 `RBAR` and `RLAR` hardware words.
pub fn encodeRegion(r: Region) MpuError!EncodedRegion {
    try validateRegion(r);
    const end_inclusive: u32 = @intCast(@as(u64, r.base) + @as(u64, r.size) - 1);
    const rbar: u32 = (r.base & regs.rbar_base_mask) |
        (@as(u32, @backingInt(r.shareable)) << regs.rbar_sh_shift) |
        (@as(u32, @backingInt(r.ap)) << regs.rbar_ap_shift) |
        (if (r.executable) @as(u32, 0) else regs.rbar_xn_bit);
    const rlar: u32 = (end_inclusive & regs.rlar_limit_mask) |
        (@as(u32, @backingInt(r.attr)) << regs.rlar_attr_shift) |
        regs.rlar_en_bit;
    return .{ .rbar = rbar, .rlar = rlar };
}

fn overlaps(a: Region, b: Region) bool {
    const a_end: u64 = @as(u64, a.base) + @as(u64, a.size);
    const b_end: u64 = @as(u64, b.base) + @as(u64, b.size);
    return @as(u64, a.base) < b_end and @as(u64, b.base) < a_end;
}

/// Validate a complete RP2350 region table (count <= 8, no overlaps, W^X).
pub fn validateTable(regions: []const Region) MpuError!void {
    if (regions.len > hw_region_count) return MpuError.TooManyRegions;
    for (regions, 0..) |r, i| {
        try validateRegion(r);
        for (regions[i + 1 ..]) |other| {
            if (overlaps(r, other)) return MpuError.OverlappingRegions;
        }
    }
}

/// Canonical RP2350 W^X memory map:
/// - Region 0: XIP QSPI Flash (`0x1000_0000`, 4 MiB) -- RO + Executable
/// - Region 1: Main SRAM (`0x2000_0000`, 512 KiB) -- RW + XN
/// - Region 2: Peripherals (`0x4000_0000`, 256 MiB) -- Device-nGnRnE RW + XN
/// - Region 3: SIO (`0xD000_0000`, 64 KiB) -- Device-nGnRnE RW + XN
pub const canonical_rp2350_regions = [_]Region{
    .{
        .base = 0x1000_0000,
        .size = 4 * 1024 * 1024,
        .ap = .kernel_ro_user_ro,
        .executable = true,
        .attr = .normal_wb,
    },
    .{
        .base = 0x2000_0000,
        .size = 512 * 1024,
        .ap = .kernel_rw_user_none,
        .executable = false,
        .shareable = .inner_shareable,
        .attr = .normal_wb,
    },
    .{
        .base = 0x4000_0000,
        .size = 0x1000_0000,
        .ap = .kernel_rw_user_none,
        .executable = false,
        .attr = .device_ngnrne,
    },
    .{
        .base = 0xD000_0000,
        .size = 64 * 1024,
        .ap = .kernel_rw_user_none,
        .executable = false,
        .attr = .device_ngnrne,
    },
};

inline fn mmioWrite(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

/// Program the validated region table into Cortex-M33 PMSAv8 MPU hardware and
/// enable `MPU_CTRL` (`ENABLE | PRIVDEFENA`).
pub fn applyTable(regions: []const Region) MpuError!void {
    try validateTable(regions);
    var encoded: [hw_region_count]EncodedRegion = @splat(.{});
    for (regions, 0..) |r, i| {
        encoded[i] = try encodeRegion(r);
    }

    if (comptime is_cortex_m33) {
        asm volatile ("dsb sy" ::: .{ .memory = true });
        mmioWrite(regs.mpu_ctrl, 0);
        mmioWrite(regs.mpu_mair0, mair0_rp2350);
        mmioWrite(regs.mpu_mair1, 0);

        for (0..hw_region_count) |slot| {
            mmioWrite(regs.mpu_rnr, @intCast(slot));
            mmioWrite(regs.mpu_rbar, encoded[slot].rbar);
            mmioWrite(regs.mpu_rlar, encoded[slot].rlar);
        }
        mmioWrite(regs.mpu_ctrl, regs.ctrl_enable | regs.ctrl_privdefena);
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

test "canonical RP2350 MPU table validates and encodes cleanly" {
    try validateTable(&canonical_rp2350_regions);

    const flash_enc = try encodeRegion(canonical_rp2350_regions[0]);
    try std.testing.expectEqual(@as(u32, 0x1000_0000), flash_enc.rbar & regs.rbar_base_mask);
    try std.testing.expectEqual(@as(u32, 0), flash_enc.rbar & regs.rbar_xn_bit);
    try std.testing.expectEqual(@as(u32, regs.rlar_en_bit), flash_enc.rlar & regs.rlar_en_bit);

    const sram_enc = try encodeRegion(canonical_rp2350_regions[1]);
    try std.testing.expectEqual(regs.rbar_xn_bit, sram_enc.rbar & regs.rbar_xn_bit);
    try std.testing.expectEqual(@as(u32, 0x2007_FFE0), sram_enc.rlar & regs.rlar_limit_mask);
}

test "MPU validation rejects W^X, unaligned, and overlapping regions" {
    const wx = Region{
        .base = 0x2000_0000,
        .size = 4096,
        .ap = .kernel_rw_user_none,
        .executable = true,
        .attr = .normal_wb,
    };
    try std.testing.expectError(MpuError.WriteExecuteViolation, validateRegion(wx));

    const unaligned = Region{
        .base = 0x2000_0004,
        .size = 4096,
        .ap = .kernel_rw_user_none,
        .executable = false,
        .attr = .normal_wb,
    };
    try std.testing.expectError(MpuError.UnalignedBase, validateRegion(unaligned));

    const overlap_tbl = [_]Region{
        .{ .base = 0x2000_0000, .size = 4096, .ap = .kernel_rw_user_none, .executable = false, .attr = .normal_wb },
        .{ .base = 0x2000_0800, .size = 4096, .ap = .kernel_rw_user_none, .executable = false, .attr = .normal_wb },
    };
    try std.testing.expectError(MpuError.OverlappingRegions, validateTable(&overlap_tbl));
}

test "inline mpu overlaps handles adjacent, nested, and high-address boundaries" {
    const a = Region{ .base = 0x2000_0000, .size = 0x1000, .ap = .kernel_rw_user_none, .executable = false, .attr = .normal_wb };
    const adj = Region{ .base = 0x2000_1000, .size = 0x1000, .ap = .kernel_rw_user_none, .executable = false, .attr = .normal_wb };
    const nested = Region{ .base = 0x2000_0400, .size = 0x200, .ap = .kernel_rw_user_none, .executable = false, .attr = .normal_wb };
    const hi_a = Region{ .base = 0xFFFF_F000, .size = 0x1000, .ap = .kernel_rw_user_none, .executable = false, .attr = .device_ngnrne };
    const hi_b = Region{ .base = 0xFFFF_E000, .size = 0x1000, .ap = .kernel_rw_user_none, .executable = false, .attr = .device_ngnrne };
    try std.testing.expect(!overlaps(a, adj));
    try std.testing.expect(!overlaps(adj, a));
    try std.testing.expect(overlaps(a, nested));
    try std.testing.expect(overlaps(nested, a));
    try std.testing.expect(!overlaps(hi_a, hi_b));
}
