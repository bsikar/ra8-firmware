//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M MPU descriptor validation and register encoding, with no hardware
//! access of its own. Everything here is a pure function of a caller-owned
//! region descriptor, so every branch (including the MC/DC pairs the C suite
//! pins down) is reachable from a host test without an MPU in sight.
//!
//! Field positions follow the Arm Cortex-M85 TRM "MPU register summary"; the
//! `ra8_mpu_regs` constants are mirrored here rather than imported so the
//! encoders stay independent of the MMIO layer.

const std = @import("std");

// Access permission levels, matching `ra8_mpu_perm`. These stay raw `u8`
// rather than a Zig enum: the values arrive from C inside a caller-built
// descriptor, so an out-of-range byte is input to reject, not a value a
// tagged type may hold.
pub const perm_none: u8 = 0;
pub const perm_ro: u8 = 1;
pub const perm_rw: u8 = 2;

// Shareability domain, matching `ra8_mpu_share`.
const share_non: u8 = 0;
pub const share_outer: u8 = 2;
const share_inner: u8 = 3;

/// Smallest region the architecture encodes.
const min_region_size: u32 = 32;

// Encoded Armv8-M MPU AP[1:0] values.
const ap_priv_rw_unpriv_none: u8 = 0;
const ap_priv_rw_unpriv_rw: u8 = 1;
const ap_priv_ro_unpriv_none: u8 = 2;
const ap_priv_ro_unpriv_ro: u8 = 3;
const ap_invalid: u8 = 0xFF;

// MPU_CTRL bits.
pub const ctrl_enable: u32 = 1 << 0;
pub const ctrl_hfnmiena: u32 = 1 << 1;
pub const ctrl_privdefena: u32 = 1 << 2;

// MPU_TYPE.DREGION field.
pub const type_dregion_shift: u5 = 8;
pub const type_dregion_mask: u32 = 0x0000FF00;

// MPU_RBAR fields: BASE[31:5] | SH[4:3] | AP[2:1] | XN[0].
pub const rbar_xn_mask: u32 = 0x00000001;
pub const rbar_ap_shift: u5 = 1;
pub const rbar_ap_mask: u32 = 0x00000006;
pub const rbar_sh_shift: u5 = 3;
pub const rbar_sh_mask: u32 = 0x00000018;
pub const rbar_base_mask: u32 = 0xFFFFFFE0;

// MPU_RLAR fields: LIMIT[31:5] | AttrIndx[3:1] | EN[0].
pub const rlar_en_mask: u32 = 0x00000001;
pub const rlar_attridx_shift: u5 = 1;
pub const rlar_attridx_mask: u32 = 0x0000000E;
pub const rlar_limit_mask: u32 = 0xFFFFFFE0;

/// One MPU region descriptor, caller-owned.
pub const Region = extern struct {
    base: usize,
    size: u32,
    priv: u8,
    unpriv: u8,
    executable: bool,
    shareable: u8,
    attr_idx: u8,
};

/// Whole-MPU static configuration, caller-owned.
pub const Config = extern struct {
    regions: ?[*]const Region,
    region_count: u8,
    mair0: u32,
    mair1: u32,
    privdefena: bool,
    hfnmiena: bool,
};

// The two caller-owned layouts are the C ABI. Assert them in pointer-width
// multiples so the same file holds on the 64-bit host and the 32-bit target.
comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@offsetOf(Region, "base") == 0);
    std.debug.assert(@offsetOf(Region, "size") == ptr);
    std.debug.assert(@offsetOf(Region, "priv") == ptr + 4);
    std.debug.assert(@offsetOf(Region, "unpriv") == ptr + 5);
    std.debug.assert(@offsetOf(Region, "executable") == ptr + 6);
    std.debug.assert(@offsetOf(Region, "shareable") == ptr + 7);
    std.debug.assert(@offsetOf(Region, "attr_idx") == ptr + 8);
    std.debug.assert(@sizeOf(Region) == std.mem.alignForward(usize, ptr + 9, ptr));

    std.debug.assert(@offsetOf(Config, "regions") == 0);
    std.debug.assert(@offsetOf(Config, "region_count") == ptr);
    std.debug.assert(@offsetOf(Config, "mair0") == ptr + 4);
    std.debug.assert(@offsetOf(Config, "mair1") == ptr + 8);
    std.debug.assert(@offsetOf(Config, "privdefena") == ptr + 12);
    std.debug.assert(@offsetOf(Config, "hfnmiena") == ptr + 13);
}

/// Why a descriptor was rejected. Every arm maps to `invalid_arg`
/// at the ABI; the split exists so unit tests can name
/// which rule fired.
const RegionFault = enum {
    ok,
    bad_size,
    misaligned,
    unencodable_perms,
    bad_shareable,
    bad_attr_idx,
    overflow,
};

/// True when `value` is a positive power of two.
pub fn isPow2(value: u32) bool {
    return (value != 0) and ((value & (value -% 1)) == 0);
}

/// Map a (priv, unpriv) permission pair onto the Armv8-M AP code.
///
/// The AP table cannot express "priv RO + unpriv RW", so that pair (and any
/// byte outside the three declared levels) returns `ap_invalid`.
pub fn encodeAp(priv: u8, unpriv: u8) u8 {
    if (priv == perm_rw and unpriv == perm_none) return ap_priv_rw_unpriv_none;
    if (priv == perm_rw and unpriv == perm_rw) return ap_priv_rw_unpriv_rw;
    if (priv == perm_ro and unpriv == perm_none) return ap_priv_ro_unpriv_none;
    if (priv == perm_ro and unpriv == perm_ro) return ap_priv_ro_unpriv_ro;
    return ap_invalid;
}

/// Validate one descriptor in rule order: size, then base alignment,
/// then permission encodability.
pub fn checkRegion(r: *const Region) RegionFault {
    if (!isPow2(r.size) or r.size < min_region_size) return .bad_size;
    if ((r.base & (@as(usize, r.size) -% 1)) != 0) return .misaligned;
    const end = std.math.add(u64, @as(u64, r.base), @as(u64, r.size)) catch return .overflow;
    if (end > (@as(u64, 1) << 32)) return .overflow;
    if (encodeAp(r.priv, r.unpriv) == ap_invalid) return .unencodable_perms;
    if (r.shareable == 1 or r.shareable > share_inner) return .bad_shareable;
    if (r.attr_idx >= 8) return .bad_attr_idx;
    return .ok;
}

/// Return true when two non-empty 32-bit regions overlap in address space.
pub fn regionsOverlap(a: *const Region, b: *const Region) bool {
    if (a.size == 0 or b.size == 0) return false;
    const a_start: u128 = a.base;
    const a_end: u128 = a_start + @as(u128, a.size);
    const b_start: u128 = b.base;
    const b_end: u128 = b_start + @as(u128, b.size);
    return a_start < b_end and b_start < a_end;
}

/// Build the MPU_RBAR word for a descriptor.
pub fn buildRbar(r: *const Region) u32 {
    const base: u32 = @as(u32, @truncate(r.base)) & rbar_base_mask;
    const ap: u32 = (@as(u32, encodeAp(r.priv, r.unpriv)) << rbar_ap_shift) & rbar_ap_mask;
    const sh: u32 = (@as(u32, r.shareable) << rbar_sh_shift) & rbar_sh_mask;
    const xn: u32 = if (r.executable) 0 else rbar_xn_mask;
    return base | sh | ap | xn;
}

/// Build the MPU_RLAR word for a descriptor.
///
/// The limit is inclusive (`base + size - 1`) and truncated to 32 bits before
/// masking (explicit 32-bit wrap on 64-bit host builds).
pub fn buildRlar(r: *const Region) u32 {
    const inclusive: u32 = @truncate(r.base +% @as(usize, r.size) -% 1);
    const limit: u32 = inclusive & rlar_limit_mask;
    const idx: u32 = (@as(u32, r.attr_idx) << rlar_attridx_shift) & rlar_attridx_mask;
    return limit | idx | rlar_en_mask;
}

/// Build the MPU_CTRL word a configure request asks for.
pub fn buildCtrl(cfg: *const Config) u32 {
    var ctrl: u32 = ctrl_enable;
    if (cfg.privdefena) ctrl |= ctrl_privdefena;
    if (cfg.hfnmiena) ctrl |= ctrl_hfnmiena;
    return ctrl;
}

/// Decode the implemented region count out of an MPU_TYPE word.
pub fn dregionOf(type_word: u32) u8 {
    return @truncate((type_word & type_dregion_mask) >> type_dregion_shift);
}

// Canonical boot memory-attribute map

/// Regions in the canonical boot map.
pub const boot_region_count: u8 = 5;

/// Boot MAIR0: AttrIdx 0 = Normal WB/WA, 1 = Normal non-cacheable, 2 = Device.
pub const boot_mair0: u32 = 0x000444FF;
/// Boot MAIR1: unused, no boot region uses AttrIdx >= 4.
pub const boot_mair1: u32 = 0x00000000;

// Region bases and sizes for the boot map. Region 4 (the shared M85<->M33
// bank) is 640 KiB, deliberately not a power of two: the size-checked public
// setter rejects it, while the base+limit RBAR/RLAR pair encodes it exactly.
pub const boot_base_mram: usize = 0x02000000;
pub const boot_base_sram: usize = 0x22000000;
pub const boot_base_sdram: usize = 0x68000000;
pub const boot_base_peri: usize = 0x40000000;
pub const boot_base_shram: usize = 0x22100000;

pub const boot_size_mram: u32 = 0x00100000;
pub const boot_size_sram: u32 = 0x00100000;
pub const boot_size_sdram: u32 = 0x04000000;
pub const boot_size_peri: u32 = 0x08000000;
pub const boot_size_shram: u32 = 0x000A0000;

/// The canonical 5-region boot memory-attribute map.
///
/// `const`, so it lands in `.rodata` and stays readable from `SystemInit()`
/// before the `.data` copy runs, which is the property the boot caller needs.
pub const boot_regions = [boot_region_count]Region{
    // 0: MRAM code, RO + executable, Normal inner/outer WB/WA cacheable.
    .{
        .base = boot_base_mram,
        .size = boot_size_mram,
        .priv = perm_ro,
        .unpriv = perm_ro,
        .executable = true,
        .shareable = share_non,
        .attr_idx = 0,
    },
    // 1: M85-private SRAM0+1, priv RW / unpriv none, XN, Normal WB/WA cacheable.
    .{
        .base = boot_base_sram,
        .size = boot_size_sram,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 0,
    },
    // 2: External SDRAM, RW/XN, Normal WB/WA cacheable.
    .{
        .base = boot_base_sdram,
        .size = boot_size_sdram,
        .priv = perm_rw,
        .unpriv = perm_rw,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 0,
    },
    // 3: Peripheral window, priv RW / unpriv none, XN, Device-nGnRE (AttrIdx 2).
    .{
        .base = boot_base_peri,
        .size = boot_size_peri,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 2,
    },
    // 4: Shared M85<->M33 SRAM2+3 (640 KiB), RW/XN, Normal non-cacheable
    // (AttrIdx 1) so the mailbox and CPU1 RAM stay coherent with the D-cache.
    .{
        .base = boot_base_shram,
        .size = boot_size_shram,
        .priv = perm_rw,
        .unpriv = perm_rw,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 1,
    },
};

// The boot map must be 5 regions, every base 32-byte aligned and every size a
// non-zero 32-byte multiple: the Armv8-M RBAR/RLAR granularity. Region 4 is
// intentionally 640 KiB (not a power of two).
comptime {
    std.debug.assert(boot_regions.len == boot_region_count);
    const quantum: usize = min_region_size;
    for (boot_regions) |r| {
        std.debug.assert((r.base & (quantum - 1)) == 0);
        std.debug.assert(r.size >= min_region_size);
        std.debug.assert((r.size & (min_region_size - 1)) == 0);
    }
    std.debug.assert(!isPow2(boot_size_shram));
}

/// Target MCU / core profile selector for multi-MCU boot MPU maps (`RA8FW-2683`).
pub const BootProfile = enum(u8) {
    ra8d2,
    ra8p1,
    ra8e1,
    ra4t1,
    cpu1_m33,
};

pub const boot_regions_ra8d2 = boot_regions;
pub const boot_regions_ra8p1 = boot_regions;

/// RA8E1 single-core Cortex-M85 boot map (no SDRAM, no CPU1, no SRAM0 at 0x2200_0000):
/// 1 MiB Code Flash, 512 KiB SRAM1 at 0x2206_0000, 16 KiB DTCM, and 8 MiB peripheral MMIO.
pub const boot_regions_ra8e1 = [4]Region{
    .{
        .base = 0x0200_0000,
        .size = 0x0010_0000,
        .priv = perm_ro,
        .unpriv = perm_ro,
        .executable = true,
        .shareable = share_non,
        .attr_idx = 0,
    },
    .{
        .base = 0x2206_0000,
        .size = 0x0008_0000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 0,
    },
    .{
        .base = 0x2000_0000,
        .size = 0x0000_4000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 1,
    },
    .{
        .base = 0x4000_0000,
        .size = 0x0080_0000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 2,
    },
};

/// RA4T1 single-core Cortex-M33 boot map (256 KiB Code Flash at 0x0000_0000,
/// 40 KiB SRAM0 at 0x2000_0000, and 8 MiB peripheral window covering FLBIU FACI).
pub const boot_regions_ra4t1 = [3]Region{
    .{
        .base = 0x0000_0000,
        .size = 0x0004_0000,
        .priv = perm_ro,
        .unpriv = perm_ro,
        .executable = true,
        .shareable = share_non,
        .attr_idx = 0,
    },
    .{
        .base = 0x2000_0000,
        .size = 0x0000_A000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 1,
    },
    .{
        .base = 0x4000_0000,
        .size = 0x0080_0000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 2,
    },
};

/// RA8D2/RA8P1 CPU1 Cortex-M33 boot map: 64 KiB CTCM, 256 KiB CPU1 Code MRAM,
/// 64 KiB STCM, 640 KiB shared + CPU1 SRAM (Normal non-cacheable for coherence
/// with M85 D-cache and M33 C-Cache/S-Cache), and 128 MiB peripheral MMIO.
pub const boot_regions_cpu1_m33 = [5]Region{
    .{
        .base = 0x0000_0000,
        .size = 0x0001_0000,
        .priv = perm_rw,
        .unpriv = perm_rw,
        .executable = true,
        .shareable = share_non,
        .attr_idx = 1,
    },
    .{
        .base = 0x020C_0000,
        .size = 0x0004_0000,
        .priv = perm_ro,
        .unpriv = perm_ro,
        .executable = true,
        .shareable = share_non,
        .attr_idx = 0,
    },
    .{
        .base = 0x2000_0000,
        .size = 0x0001_0000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 1,
    },
    .{
        .base = 0x2210_0000,
        .size = 0x000A_0000,
        .priv = perm_rw,
        .unpriv = perm_rw,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 1,
    },
    .{
        .base = 0x4000_0000,
        .size = 0x0800_0000,
        .priv = perm_rw,
        .unpriv = perm_none,
        .executable = false,
        .shareable = share_non,
        .attr_idx = 2,
    },
};

/// Return the canonical `.rodata` boot MPU region table for `profile`.
pub fn bootRegionsFor(profile: BootProfile) []const Region {
    return switch (profile) {
        .ra8d2 => &boot_regions_ra8d2,
        .ra8p1 => &boot_regions_ra8p1,
        .ra8e1 => &boot_regions_ra8e1,
        .ra4t1 => &boot_regions_ra4t1,
        .cpu1_m33 => &boot_regions_cpu1_m33,
    };
}

comptime {
    const quantum: usize = min_region_size;
    for ([_]BootProfile{ .ra8d2, .ra8p1, .ra8e1, .ra4t1, .cpu1_m33 }) |profile| {
        const table = bootRegionsFor(profile);
        std.debug.assert(table.len > 0 and table.len <= 8);
        for (table, 0..) |r, i| {
            std.debug.assert((r.base & (quantum - 1)) == 0);
            std.debug.assert(r.size >= min_region_size);
            std.debug.assert((r.size & (min_region_size - 1)) == 0);
            std.debug.assert(r.attr_idx < 4);
            for (table[i + 1 ..]) |other| {
                std.debug.assert(!regionsOverlap(&r, &other));
            }
        }
    }
}

const implementation = @This();

fn region(base: usize, size: u32, priv: u8, unpriv: u8) Region {
    return .{
        .base = base,
        .size = size,
        .priv = priv,
        .unpriv = unpriv,
        .executable = true,
        .shareable = implementation.share_non,
        .attr_idx = 0,
    };
}

test "isPow2 rejects zero" {
    try std.testing.expect(!implementation.isPow2(0));
}

test "isPow2 rejects a non-power-of-two" {
    try std.testing.expect(!implementation.isPow2(3));
    try std.testing.expect(!implementation.isPow2(0x1500));
    try std.testing.expect(!implementation.isPow2(0x000A0000));
}

test "isPow2 accepts powers of two across the range" {
    var bit: u5 = 0;
    while (bit < 31) : (bit += 1) {
        try std.testing.expect(implementation.isPow2(@as(u32, 1) << bit));
    }
    try std.testing.expect(implementation.isPow2(0x80000000));
}

test "encodeAp: priv rw, unpriv none" {
    try std.testing.expectEqual(
        implementation.ap_priv_rw_unpriv_none,
        implementation.encodeAp(implementation.perm_rw, implementation.perm_none),
    );
}

test "encodeAp: priv rw, unpriv rw" {
    try std.testing.expectEqual(
        implementation.ap_priv_rw_unpriv_rw,
        implementation.encodeAp(implementation.perm_rw, implementation.perm_rw),
    );
}

test "encodeAp: priv ro, unpriv none" {
    try std.testing.expectEqual(
        implementation.ap_priv_ro_unpriv_none,
        implementation.encodeAp(implementation.perm_ro, implementation.perm_none),
    );
}

test "encodeAp: priv ro, unpriv ro" {
    try std.testing.expectEqual(
        implementation.ap_priv_ro_unpriv_ro,
        implementation.encodeAp(implementation.perm_ro, implementation.perm_ro),
    );
}

test "encodeAp rejects priv ro with unpriv rw" {
    try std.testing.expectEqual(
        implementation.ap_invalid,
        implementation.encodeAp(implementation.perm_ro, implementation.perm_rw),
    );
}

test "encodeAp rejects priv rw with unpriv ro" {
    try std.testing.expectEqual(
        implementation.ap_invalid,
        implementation.encodeAp(implementation.perm_rw, implementation.perm_ro),
    );
}

test "encodeAp rejects a no-access privileged level" {
    try std.testing.expectEqual(
        implementation.ap_invalid,
        implementation.encodeAp(implementation.perm_none, implementation.perm_none),
    );
}

test "encodeAp rejects a permission byte outside the declared levels" {
    try std.testing.expectEqual(
        implementation.ap_invalid,
        implementation.encodeAp(0xAA, implementation.perm_rw),
    );
}

test "encodeAp sweeps every byte pair and only the four encodable pairs pass" {
    var priv: u16 = 0;
    var encodable: usize = 0;
    while (priv <= 0xFF) : (priv += 1) {
        var unpriv: u16 = 0;
        while (unpriv <= 0xFF) : (unpriv += 1) {
            const code = implementation.encodeAp(@truncate(priv), @truncate(unpriv));
            if (code != implementation.ap_invalid) encodable += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 4), encodable);
}

test "checkRegion accepts the minimum legal region" {
    const r = region(0x20000000, 32, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.ok, implementation.checkRegion(&r));
}

test "checkRegion rejects size zero" {
    const r = region(0x20000000, 0, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.bad_size, implementation.checkRegion(&r));
}

test "checkRegion rejects a non-power-of-two size" {
    const r = region(0x20000000, 3, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.bad_size, implementation.checkRegion(&r));
}

test "checkRegion rejects a power of two below the architectural minimum" {
    const r = region(0x20000000, 16, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.bad_size, implementation.checkRegion(&r));
}

test "checkRegion rejects a base misaligned to the region size" {
    const r = region(0x20000010, 0x1000, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.misaligned, implementation.checkRegion(&r));
}

test "checkRegion rejects an unencodable permission pair" {
    const r = region(0x20000000, 0x1000, implementation.perm_ro, implementation.perm_rw);
    try std.testing.expectEqual(
        implementation.RegionFault.unencodable_perms,
        implementation.checkRegion(&r),
    );
}

test "checkRegion reports the size rule before the alignment rule" {
    // Misaligned AND not a power of two: the C checked size first.
    const r = region(0x20000010, 3, implementation.perm_rw, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.bad_size, implementation.checkRegion(&r));
}

test "checkRegion reports the alignment rule before the permission rule" {
    const r = region(0x20000010, 0x1000, implementation.perm_ro, implementation.perm_rw);
    try std.testing.expectEqual(implementation.RegionFault.misaligned, implementation.checkRegion(&r));
}

test "buildRbar packs base, shareability, AP and XN" {
    var r = region(0x20000000, 0x1000, implementation.perm_rw, implementation.perm_none);
    r.executable = false;
    r.shareable = implementation.share_inner;
    const rbar = implementation.buildRbar(&r);
    try std.testing.expectEqual(@as(u32, 0x20000000), rbar & implementation.rbar_base_mask);
    try std.testing.expectEqual(
        @as(u32, implementation.ap_priv_rw_unpriv_none),
        (rbar & implementation.rbar_ap_mask) >> implementation.rbar_ap_shift,
    );
    try std.testing.expectEqual(
        @as(u32, implementation.share_inner),
        (rbar & implementation.rbar_sh_mask) >> implementation.rbar_sh_shift,
    );
    try std.testing.expectEqual(implementation.rbar_xn_mask, rbar & implementation.rbar_xn_mask);
}

test "buildRbar clears XN for an executable region" {
    const r = region(0x20000000, 0x1000, implementation.perm_ro, implementation.perm_ro);
    const rbar = implementation.buildRbar(&r);
    try std.testing.expectEqual(@as(u32, 0), rbar & implementation.rbar_xn_mask);
    try std.testing.expectEqual(
        @as(u32, 3),
        (rbar & implementation.rbar_ap_mask) >> implementation.rbar_ap_shift,
    );
}

test "buildRbar masks the low base bits the architecture reserves" {
    var r = region(0x20000000, 0x1000, implementation.perm_rw, implementation.perm_rw);
    r.base = 0x2000001F;
    try std.testing.expectEqual(
        @as(u32, 0x20000000),
        implementation.buildRbar(&r) & implementation.rbar_base_mask,
    );
}

test "buildRlar packs the inclusive limit, AttrIdx and EN" {
    var r = region(0x20000000, 0x1000, implementation.perm_rw, implementation.perm_rw);
    r.attr_idx = 3;
    const rlar = implementation.buildRlar(&r);
    try std.testing.expectEqual(@as(u32, 0x20000FE0), rlar & implementation.rlar_limit_mask);
    try std.testing.expectEqual(
        @as(u32, 3),
        (rlar & implementation.rlar_attridx_mask) >> implementation.rlar_attridx_shift,
    );
    try std.testing.expectEqual(implementation.rlar_en_mask, rlar & implementation.rlar_en_mask);
}

test "buildRlar encodes the 640 KiB shared bank the size check would reject" {
    const shram = implementation.boot_regions[4];
    try std.testing.expectEqual(@as(u32, 0x22100003), implementation.buildRbar(&shram));
    try std.testing.expectEqual(@as(u32, 0x2219FFE3), implementation.buildRlar(&shram));
    try std.testing.expectEqual(
        @as(u32, 0x2219FFE0),
        implementation.buildRlar(&shram) & implementation.rlar_limit_mask,
    );
}

test "buildCtrl always sets ENABLE" {
    const cfg = Config{
        .regions = null,
        .region_count = 0,
        .mair0 = 0,
        .mair1 = 0,
        .privdefena = false,
        .hfnmiena = false,
    };
    try std.testing.expectEqual(implementation.ctrl_enable, implementation.buildCtrl(&cfg));
}

test "buildCtrl folds in PRIVDEFENA and HFNMIENA" {
    var cfg = Config{
        .regions = null,
        .region_count = 0,
        .mair0 = 0,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
    try std.testing.expectEqual(
        implementation.ctrl_enable | implementation.ctrl_privdefena,
        implementation.buildCtrl(&cfg),
    );
    cfg.hfnmiena = true;
    try std.testing.expectEqual(
        implementation.ctrl_enable | implementation.ctrl_privdefena | implementation.ctrl_hfnmiena,
        implementation.buildCtrl(&cfg),
    );
}

test "dregionOf decodes MPU_TYPE bits 15:8" {
    try std.testing.expectEqual(@as(u8, 16), implementation.dregionOf(16 << 8));
    try std.testing.expectEqual(@as(u8, 8), implementation.dregionOf(8 << 8));
    try std.testing.expectEqual(@as(u8, 0), implementation.dregionOf(0));
    try std.testing.expectEqual(@as(u8, 0xFF), implementation.dregionOf(0xFFFFFFFF));
}

test "boot map holds exactly five regions" {
    try std.testing.expectEqual(
        @as(usize, implementation.boot_region_count),
        implementation.boot_regions.len,
    );
}

test "boot map region 0 is executable read-only MRAM code" {
    const r = implementation.boot_regions[0];
    try std.testing.expectEqual(@as(usize, 0x02000000), r.base);
    try std.testing.expectEqual(@as(u32, 0x00100000), r.size);
    try std.testing.expectEqual(implementation.perm_ro, r.priv);
    try std.testing.expectEqual(implementation.perm_ro, r.unpriv);
    try std.testing.expect(r.executable);
    try std.testing.expectEqual(@as(u8, 0), r.attr_idx);
}

test "boot map region 3 is the Device-nGnRE peripheral window" {
    const r = implementation.boot_regions[3];
    try std.testing.expectEqual(@as(usize, 0x40000000), r.base);
    try std.testing.expectEqual(implementation.perm_rw, r.priv);
    try std.testing.expect(!r.executable);
    try std.testing.expectEqual(@as(u8, 2), r.attr_idx);
}

test "boot map region 4 is the non-power-of-two shared bank" {
    const r = implementation.boot_regions[4];
    try std.testing.expectEqual(@as(usize, 0x22100000), r.base);
    try std.testing.expectEqual(@as(u32, 0x000A0000), r.size);
    try std.testing.expectEqual(@as(u8, 1), r.attr_idx);
    try std.testing.expect(!r.executable);
    try std.testing.expect(!implementation.isPow2(r.size));
    try std.testing.expectEqual(implementation.RegionFault.bad_size, implementation.checkRegion(&r));
}

test "every other boot region passes the descriptor rules" {
    for (implementation.boot_regions[0..4]) |r| {
        try std.testing.expectEqual(implementation.RegionFault.ok, implementation.checkRegion(&r));
    }
}

test "every boot region base and size sits on the 32-byte quantum" {
    for (implementation.boot_regions) |r| {
        try std.testing.expectEqual(@as(usize, 0), r.base & (implementation.min_region_size - 1));
        try std.testing.expectEqual(@as(u32, 0), r.size & (implementation.min_region_size - 1));
        try std.testing.expect(r.size >= implementation.min_region_size);
    }
}

test "boot MAIR words carry the three attribute sets the map uses" {
    try std.testing.expectEqual(@as(u32, 0x000444FF), implementation.boot_mair0);
    try std.testing.expectEqual(@as(u32, 0), implementation.boot_mair1);
    for (implementation.boot_regions) |r| {
        try std.testing.expect(r.attr_idx < 4);
    }
}

test "region layout matches the C ABI in pointer-width multiples" {
    const ptr = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Region, "base"));
    try std.testing.expectEqual(ptr, @offsetOf(Region, "size"));
    try std.testing.expectEqual(ptr + 4, @offsetOf(Region, "priv"));
    try std.testing.expectEqual(ptr + 8, @offsetOf(Region, "attr_idx"));
}

test "config layout matches the C ABI in pointer-width multiples" {
    const ptr = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Config, "regions"));
    try std.testing.expectEqual(ptr, @offsetOf(Config, "region_count"));
    try std.testing.expectEqual(ptr + 4, @offsetOf(Config, "mair0"));
    try std.testing.expectEqual(ptr + 8, @offsetOf(Config, "mair1"));
    try std.testing.expectEqual(ptr + 12, @offsetOf(Config, "privdefena"));
    try std.testing.expectEqual(ptr + 13, @offsetOf(Config, "hfnmiena"));
}

test "checkRegion rejects 32-bit/64-bit address overflow, bad shareability, and bad attr_idx" {
    // Ends exactly at 4 GiB: legal.
    const top_ok = region(0xFFFF_FFE0, 32, implementation.perm_rw, implementation.perm_none);
    try std.testing.expectEqual(implementation.RegionFault.ok, implementation.checkRegion(&top_ok));

    // Past 4 GiB (on 64-bit host usize can hold > 32-bit bases, including near maxInt(u64)).
    if (@sizeOf(usize) > 4) {
        const over_32 = region(0x1_0000_0000, 32, implementation.perm_rw, implementation.perm_none);
        try std.testing.expectEqual(implementation.RegionFault.overflow, implementation.checkRegion(&over_32));

        const near_max = region(std.math.maxInt(usize) & ~@as(usize, 31), 32, implementation.perm_rw, implementation.perm_none);
        try std.testing.expectEqual(implementation.RegionFault.overflow, implementation.checkRegion(&near_max));
    }

    var bad_sh = region(0x2000_0000, 0x1000, implementation.perm_rw, implementation.perm_none);
    bad_sh.shareable = 1;
    try std.testing.expectEqual(implementation.RegionFault.bad_shareable, implementation.checkRegion(&bad_sh));
    bad_sh.shareable = 4;
    try std.testing.expectEqual(implementation.RegionFault.bad_shareable, implementation.checkRegion(&bad_sh));

    var bad_attr = region(0x2000_0000, 0x1000, implementation.perm_rw, implementation.perm_none);
    bad_attr.attr_idx = 8;
    try std.testing.expectEqual(implementation.RegionFault.bad_attr_idx, implementation.checkRegion(&bad_attr));
}

test "regionsOverlap detects overlaps without overflow and validates boot map pairwise" {
    const a = region(0x2000_0000, 0x1000, implementation.perm_rw, implementation.perm_none);
    const adjacent = region(0x2000_1000, 0x1000, implementation.perm_rw, implementation.perm_none);
    const partial = region(0x2000_0800, 0x1000, implementation.perm_rw, implementation.perm_none);
    const empty = region(0x2000_0000, 0, implementation.perm_rw, implementation.perm_none);

    try std.testing.expect(!implementation.regionsOverlap(&a, &adjacent));
    try std.testing.expect(implementation.regionsOverlap(&a, &partial));
    try std.testing.expect(!implementation.regionsOverlap(&a, &empty));

    if (@sizeOf(usize) > 4) {
        const high_a = region(std.math.maxInt(usize) - 63, 64, implementation.perm_rw, implementation.perm_none);
        const high_b = region(std.math.maxInt(usize) - 31, 64, implementation.perm_rw, implementation.perm_none);
        try std.testing.expect(implementation.regionsOverlap(&high_a, &high_b));
    }

    for (implementation.boot_regions, 0..) |r1, i| {
        for (implementation.boot_regions[i + 1 ..]) |r2| {
            try std.testing.expect(!implementation.regionsOverlap(&r1, &r2));
        }
    }
}

test "bootRegionsFor covers RA8D2, RA8P1, RA8E1, RA4T1, and CPU1 M33 without overlap" {
    const d2 = implementation.bootRegionsFor(.ra8d2);
    const p1 = implementation.bootRegionsFor(.ra8p1);
    const e1 = implementation.bootRegionsFor(.ra8e1);
    const t1 = implementation.bootRegionsFor(.ra4t1);
    const c1 = implementation.bootRegionsFor(.cpu1_m33);

    try std.testing.expectEqual(@as(usize, 5), d2.len);
    try std.testing.expectEqual(@as(usize, 5), p1.len);
    try std.testing.expectEqual(@as(usize, 4), e1.len);
    try std.testing.expectEqual(@as(usize, 3), t1.len);
    try std.testing.expectEqual(@as(usize, 5), c1.len);

    // RA8E1: Code Flash + SRAM1 (0x2206_0000, no 0x2200_0000, no SDRAM) + DTCM + Peri.
    try std.testing.expectEqual(@as(usize, 0x0200_0000), e1[0].base);
    try std.testing.expectEqual(@as(usize, 0x2206_0000), e1[1].base);
    try std.testing.expectEqual(@as(u32, 0x0008_0000), e1[1].size);
    try std.testing.expectEqual(@as(usize, 0x2000_0000), e1[2].base);
    try std.testing.expectEqual(@as(usize, 0x4000_0000), e1[3].base);

    // RA4T1: 256 KiB Code Flash at 0x0 + 40 KiB SRAM at 0x2000_0000 + Peri.
    try std.testing.expectEqual(@as(usize, 0x0000_0000), t1[0].base);
    try std.testing.expectEqual(@as(u32, 0x0004_0000), t1[0].size);
    try std.testing.expectEqual(@as(usize, 0x2000_0000), t1[1].base);
    try std.testing.expectEqual(@as(u32, 0x0000_A000), t1[1].size);
    try std.testing.expectEqual(@as(usize, 0x4000_0000), t1[2].base);

    // CPU1 M33: CTCM + MRAM_CPU1 + STCM + SHRAM + Peri.
    try std.testing.expectEqual(@as(usize, 0x0000_0000), c1[0].base);
    try std.testing.expectEqual(@as(u32, 0x0001_0000), c1[0].size);
    try std.testing.expectEqual(@as(usize, 0x020C_0000), c1[1].base);
    try std.testing.expectEqual(@as(usize, 0x2000_0000), c1[2].base);
    try std.testing.expectEqual(@as(usize, 0x2210_0000), c1[3].base);
    try std.testing.expectEqual(@as(u8, 1), c1[3].attr_idx);
    try std.testing.expectEqual(@as(usize, 0x4000_0000), c1[4].base);
}
