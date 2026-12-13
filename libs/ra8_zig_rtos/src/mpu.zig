//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M PMSAv8 MPU (`MAIR0`/`MAIR1`, `RBAR`, `RLAR`, `MPU_CTRL`)
//! validator, register encoder, and board-map snapshot/restore (`RA8FW-1620`).
//!
//! Pure register encoding and validation run identically on host unit tests
//! and on Cortex-M85 / Cortex-M33 silicon.

const std = @import("std");

/// PMSAv8 architectural granule: base and size must be multiples of 32 bytes.
pub const granule_bytes: u32 = 32;

/// Maximum hardware MPU regions supported by this encoder (M33: 8, M85: 8/16).
pub const max_hw_regions: usize = 16;

/// EK-RA8D2 M85<->M33 shared SRAM + CPU1 private SRAM window
/// (`port/threadx/src/cortex_m85_modules/shared_grant.zig`, RA8FW-527).
pub const ek_ra8d2_shared_sram_base: u32 = 0x2210_0000;
pub const ek_ra8d2_shared_sram_end: u32 = 0x221A_0000;

/// Cortex-M85 / Cortex-M33 MPU MMIO register addresses.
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

    pub const rbar_xn_mask: u32 = 0x0000_0001;
    pub const rbar_ap_shift: u5 = 1;
    pub const rbar_ap_mask: u32 = 0x0000_0006;
    pub const rbar_sh_shift: u5 = 3;
    pub const rbar_sh_mask: u32 = 0x0000_0018;
    pub const rbar_base_mask: u32 = 0xFFFF_FFE0;

    pub const rlar_en_mask: u32 = 0x0000_0001;
    pub const rlar_attridx_shift: u5 = 1;
    pub const rlar_attridx_mask: u32 = 0x0000_000E;
    pub const rlar_limit_mask: u32 = 0xFFFF_FFE0;
};

/// Standard Armv8-M MAIR memory attribute byte encodings.
pub const MairAttr = enum(u8) {
    /// Device-nGnRnE (strongly ordered MMIO peripherals).
    device_ngnrne = 0x00,
    /// Device-nGnRE.
    device_ngnre = 0x04,
    /// Normal memory, outer & inner non-cacheable (DMA / dual-core shared SRAM).
    normal_non_cacheable = 0x44,
    /// Normal memory, outer & inner write-through, read-allocate.
    normal_wt_ra = 0xAA,
    /// Normal memory, outer & inner write-back, read-allocate, write-allocate.
    normal_wb_rawa = 0xFF,
};

/// Canonical 8-slot MAIR attribute table matching RA8 firmware defaults.
pub const MairIndex = enum(u3) {
    normal_wb = 0,
    normal_nc = 1,
    device_ngnrne = 2,
    normal_wt = 3,
    device_ngnre = 4,
};

/// Build `MAIR0` and `MAIR1` words from an 8-byte attribute table.
pub fn encodeMair(attrs: [8]u8) struct { mair0: u32, mair1: u32 } {
    const mair0: u32 =
        @as(u32, attrs[0]) |
        (@as(u32, attrs[1]) << 8) |
        (@as(u32, attrs[2]) << 16) |
        (@as(u32, attrs[3]) << 24);
    const mair1: u32 =
        @as(u32, attrs[4]) |
        (@as(u32, attrs[5]) << 8) |
        (@as(u32, attrs[6]) << 16) |
        (@as(u32, attrs[7]) << 24);
    return .{ .mair0 = mair0, .mair1 = mair1 };
}

/// Default RA8 MAIR0/MAIR1 pair covering WB SRAM/MRAM, NC shared/DMA, and Device MMIO.
pub const default_mair = encodeMair(.{
    @backingInt(MairAttr.normal_wb_rawa),
    @backingInt(MairAttr.normal_non_cacheable),
    @backingInt(MairAttr.device_ngnrne),
    @backingInt(MairAttr.normal_wt_ra),
    @backingInt(MairAttr.device_ngnre),
    @backingInt(MairAttr.normal_non_cacheable),
    @backingInt(MairAttr.normal_non_cacheable),
    @backingInt(MairAttr.device_ngnrne),
});

/// Access permission level for privileged or unprivileged mode.
pub const Perm = enum(u8) {
    none = 0,
    ro = 1,
    rw = 2,
};

/// Armv8-M shareability domain (`RBAR.SH[4:3]`).
pub const Shareability = enum(u2) {
    non_shareable = 0,
    outer_shareable = 2,
    inner_shareable = 3,
};

/// High-level PMSAv8 region descriptor.
pub const Region = struct {
    base: u32,
    size: u32,
    priv: Perm = .rw,
    unpriv: Perm = .none,
    executable: bool = false,
    shareable: Shareability = .non_shareable,
    attr_idx: u3 = 0,
    /// Enforce strict W^X (writable and executable simultaneously forbidden).
    allow_wx: bool = false,
};

/// Half-open reserved address range `[base, end_exclusive)` that modules must
/// never overlap (e.g. dual-core shared SRAM or kernel private RAM).
pub const ReservedRange = struct {
    base: u32,
    end_exclusive: u32,
};

/// Hardware-ready `RBAR`/`RLAR` pair written directly to `MPU_RBAR`/`MPU_RLAR`
/// during a `PendSV` module context switch.
pub const EncodedRegion = extern struct {
    rbar: u32 = 0,
    rlar: u32 = 0,

    pub fn isEnabled(self: EncodedRegion) bool {
        return (self.rlar & regs.rlar_en_mask) != 0;
    }

    pub fn baseAddr(self: EncodedRegion) u32 {
        return self.rbar & regs.rbar_base_mask;
    }

    /// Inclusive limit address (`(RLAR & 0xFFFFFFE0) | 0x1F`).
    pub fn limitInclusive(self: EncodedRegion) u32 {
        return (self.rlar & regs.rlar_limit_mask) | 0x1F;
    }
};

comptime {
    std.debug.assert(@sizeOf(EncodedRegion) == 8);
    std.debug.assert(@offsetOf(EncodedRegion, "rbar") == 0);
    std.debug.assert(@offsetOf(EncodedRegion, "rlar") == 4);
}

pub const ValidationError = error{
    EmptyRegion,
    UnalignedBase,
    UnalignedSize,
    AddressWrap,
    UnencodablePerms,
    WriteExecuteViolation,
    TooManyRegions,
    OverlappingRegions,
    OverlapsReserved,
};

/// Encode a `(priv, unpriv)` permission pair into the 2-bit Armv8-M AP field.
/// Returns `null` for combinations PMSAv8 cannot encode (such as `priv=ro, unpriv=rw`
/// or `priv=none`).
pub fn encodeAp(priv: Perm, unpriv: Perm) ?u2 {
    return switch (priv) {
        .rw => switch (unpriv) {
            .none => 0b00,
            .rw => 0b01,
            .ro => null,
        },
        .ro => switch (unpriv) {
            .none => 0b10,
            .ro => 0b11,
            .rw => null,
        },
        .none => null,
    };
}

/// Validate a single PMSAv8 region descriptor.
pub fn validateRegion(r: Region) ValidationError!void {
    if (r.size == 0) return ValidationError.EmptyRegion;
    if ((r.base % granule_bytes) != 0) return ValidationError.UnalignedBase;
    if ((r.size % granule_bytes) != 0) return ValidationError.UnalignedSize;

    const end_u64: u64 = @as(u64, r.base) + @as(u64, r.size);
    if (end_u64 > (@as(u64, 1) << 32)) return ValidationError.AddressWrap;

    if (encodeAp(r.priv, r.unpriv) == null) return ValidationError.UnencodablePerms;

    if (!r.allow_wx and r.executable and (r.priv == .rw or r.unpriv == .rw)) {
        return ValidationError.WriteExecuteViolation;
    }
}

/// Encode a validated region into hardware `RBAR` and `RLAR` words.
pub fn encodeRegion(r: Region) ValidationError!EncodedRegion {
    try validateRegion(r);
    const ap = encodeAp(r.priv, r.unpriv).?;
    const base_field: u32 = r.base & regs.rbar_base_mask;
    const sh_field: u32 = @as(u32, @backingInt(r.shareable)) << regs.rbar_sh_shift;
    const ap_field: u32 = @as(u32, ap) << regs.rbar_ap_shift;
    const xn_field: u32 = if (r.executable) 0 else regs.rbar_xn_mask;

    const inclusive_end: u32 = @intCast(@as(u64, r.base) + @as(u64, r.size) - 1);
    const limit_field: u32 = inclusive_end & regs.rlar_limit_mask;
    const attr_field: u32 = @as(u32, r.attr_idx) << regs.rlar_attridx_shift;

    return .{
        .rbar = base_field | sh_field | ap_field | xn_field,
        .rlar = limit_field | attr_field | regs.rlar_en_mask,
    };
}

/// True when two half-open `[a_base, a_base + a_size)` and `[b_base, b_base + b_size)`
/// ranges share at least one byte.
pub fn rangesOverlap(a_base: u32, a_size: u32, b_base: u32, b_size: u32) bool {
    if (a_size == 0 or b_size == 0) return false;
    const a_end: u64 = @as(u64, a_base) + @as(u64, a_size);
    const b_end: u64 = @as(u64, b_base) + @as(u64, b_size);
    return @as(u64, a_base) < b_end and @as(u64, b_base) < a_end;
}

/// Validate a full region table for PMSAv8 safety:
/// 1. Count fits `hw_region_limit`.
/// 2. Every region passes `validateRegion`.
/// 3. No region overlaps any `reserved` window (e.g. EK-RA8D2 shared SRAM).
/// 4. No two regions in the table overlap (PMSAv8 faults on overlap).
pub fn validateRegionSet(
    regions: []const Region,
    hw_region_limit: usize,
    reserved: []const ReservedRange,
) ValidationError!void {
    if (regions.len > hw_region_limit or regions.len > max_hw_regions) {
        return ValidationError.TooManyRegions;
    }

    for (regions, 0..) |r, i| {
        try validateRegion(r);

        for (reserved) |res| {
            if (res.end_exclusive > res.base) {
                const res_size: u32 = res.end_exclusive - res.base;
                if (rangesOverlap(r.base, r.size, res.base, res_size)) {
                    return ValidationError.OverlapsReserved;
                }
            }
        }

        for (regions[i + 1 ..]) |other| {
            if (rangesOverlap(r.base, r.size, other.base, other.size)) {
                return ValidationError.OverlappingRegions;
            }
        }
    }
}

/// Build `MPU_CTRL` word from policy booleans.
pub fn buildCtrl(enable: bool, privdefena: bool, hfnmiena: bool) u32 {
    var ctrl: u32 = 0;
    if (enable) ctrl |= regs.ctrl_enable;
    if (hfnmiena) ctrl |= regs.ctrl_hfnmiena;
    if (privdefena) ctrl |= regs.ctrl_privdefena;
    return ctrl;
}

/// Saved snapshot of the board's kernel MPU map (regions 0..7 + `MPU_CTRL`).
/// Restored whenever `PendSV` switches from an isolated module thread back
/// to a kernel thread, preserving XN/RO and non-cacheable shared SRAM (`RA8FW-481`).
pub const BoardMpuMap = extern struct {
    regions: [8]EncodedRegion = @splat(.{}),
    ctrl: u32 = 0,
    captured: u32 = 0,
};
