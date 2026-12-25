//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M TrustZone Security Extension (NS/S) SAU boundary descriptor and
//! CMSE-equivalent pointer-range validator (`RA8FW-1620`).
//!
//! Aligns with `libs/security/ra8_tz_secure_boot/src/internal/sau.zig` and `partition.zig`
//! while remaining completely standalone and host-testable.

const std = @import("std");
const mpu = @import("mpu.zig");

/// SAU architectural granule: 32 bytes.
pub const sau_granule: u32 = 32;

/// Maximum SAU regions modelled statically.
pub const max_sau_regions: usize = 8;

/// Armv8-M SAU MMIO register addresses (Secure PPB).
pub const regs = struct {
    pub const sau_ctrl: usize = 0xE000_EDD0;
    pub const sau_type: usize = 0xE000_EDD4;
    pub const sau_rnr: usize = 0xE000_EDD8;
    pub const sau_rbar: usize = 0xE000_EDDC;
    pub const sau_rlar: usize = 0xE000_EDE0;

    pub const ctrl_enable: u32 = 1 << 0;
    pub const ctrl_allns: u32 = 1 << 1;

    pub const rbar_baddr_mask: u32 = 0xFFFF_FFE0;
    pub const rlar_laddr_mask: u32 = 0xFFFF_FFE0;
    pub const rlar_nsc_mask: u32 = 1 << 1;
    pub const rlar_enable_mask: u32 = 1 << 0;
};

/// Security attribution of a SAU region.
pub const SauAttr = enum(u8) {
    /// Non-Secure callable/accessible memory.
    ns = 0,
    /// Non-Secure Callable (SG veneer gateway only).
    nsc = 1,
};

/// One SAU window descriptor.
pub const SauRegion = struct {
    base: u32,
    size: u32,
    attr: SauAttr,
};

/// Encoded hardware `SAU_RBAR`/`SAU_RLAR` pair.
pub const EncodedSauRegion = extern struct {
    rbar: u32 = 0,
    rlar: u32 = 0,
};

pub const TzError = error{
    EmptyRegion,
    UnalignedBase,
    UnalignedSize,
    AddressWrap,
    TooManyRegions,
    OverlappingRegions,
    CrossesSecurityBoundary,
    NotNonSecureMemory,
    NotNscTarget,
    ZeroLengthBuffer,
};

/// Validate a single SAU region against Armv8-M architectural rules.
pub fn validateSauRegion(r: SauRegion) TzError!void {
    if (r.size == 0) return TzError.EmptyRegion;
    if ((r.base % sau_granule) != 0) return TzError.UnalignedBase;
    if ((r.size % sau_granule) != 0) return TzError.UnalignedSize;
    const end_u64: u64 = @as(u64, r.base) + @as(u64, r.size);
    if (end_u64 > (@as(u64, 1) << 32)) return TzError.AddressWrap;
}

/// Encode a validated SAU region into `SAU_RBAR` and `SAU_RLAR`.
pub fn encodeSauRegion(r: SauRegion) TzError!EncodedSauRegion {
    try validateSauRegion(r);
    const inclusive_end: u32 = @intCast(@as(u64, r.base) + @as(u64, r.size) - 1);
    const nsc_bit: u32 = if (r.attr == .nsc) regs.rlar_nsc_mask else 0;
    return .{
        .rbar = r.base & regs.rbar_baddr_mask,
        .rlar = (inclusive_end & regs.rlar_laddr_mask) | nsc_bit | regs.rlar_enable_mask,
    };
}

/// Security classification of an address range under a `TzBoundary`.
pub const RangeAttribution = enum(u8) {
    secure = 0,
    non_secure = 1,
    non_secure_callable = 2,
    mixed = 3,
};

/// TrustZone Secure / Non-Secure boundary descriptor used by the RTOS to
/// enforce that NS threads, NS modules, and NSC syscalls never cross into
/// Secure memory.
pub const TzBoundary = struct {
    regions: [max_sau_regions]SauRegion = @splat(.{ .base = 0, .size = 0, .attr = .ns }),
    region_count: usize = 0,
    /// Default-deny posture: `false` keeps all unmapped memory Secure.
    all_ns: bool = false,
    /// Optional IDAU bit-28 Secure/NS alias enforcement (true on Renesas RA8).
    enforce_ra8_idau_bit28: bool = true,

    /// Construct and validate a `TzBoundary` from SAU region descriptors.
    pub fn init(
        regions_in: []const SauRegion,
        hw_sau_regions: usize,
        all_ns: bool,
        enforce_ra8_idau_bit28: bool,
    ) TzError!TzBoundary {
        if (regions_in.len > hw_sau_regions or regions_in.len > max_sau_regions) {
            return TzError.TooManyRegions;
        }
        for (regions_in, 0..) |r, i| {
            try validateSauRegion(r);
            for (regions_in[i + 1 ..]) |other| {
                if (mpu.rangesOverlap(r.base, r.size, other.base, other.size)) {
                    return TzError.OverlappingRegions;
                }
            }
        }
        var b = TzBoundary{
            .region_count = regions_in.len,
            .all_ns = all_ns,
            .enforce_ra8_idau_bit28 = enforce_ra8_idau_bit28,
        };
        @memcpy(b.regions[0..regions_in.len], regions_in);
        return b;
    }

    /// Canonical EK-RA8D2 five-region secure-boot SAU partition matching
    /// `libs/security/ra8_tz_secure_boot/src/internal/sau.zig`.
    /// Validated at comptime so a misconfigured table fails compilation
    /// instead of trapping at runtime.
    pub fn ekRa8d2Canonical() TzBoundary {
        return comptime blk: {
            const canonical = [_]SauRegion{
                .{ .base = 0x1000_0000, .size = 0x0010_0000, .attr = .nsc },
                .{ .base = 0x1208_0000, .size = 0x0008_0000, .attr = .ns },
                .{ .base = 0x1200_0000, .size = 0x0001_0000, .attr = .nsc },
                .{ .base = 0x3210_0000, .size = 0x0010_0000, .attr = .ns },
                .{ .base = 0x5000_0000, .size = 0x1000_0000, .attr = .ns },
            };
            break :blk init(&canonical, 8, false, true) catch |err|
                @compileError("ekRa8d2Canonical SAU table invalid: " ++ @errorName(err));
        };
    }

    /// Classify a `[base, base + len)` range against the configured SAU windows.
    /// Rejects any range that wraps, straddles a region boundary, or mixes
    /// Secure/NS/NSC worlds.
    pub fn classifyRange(self: *const TzBoundary, base: u32, len: u32) TzError!RangeAttribution {
        if (len == 0) return TzError.ZeroLengthBuffer;
        const end_u64: u64 = @as(u64, base) + @as(u64, len);
        if (end_u64 > (@as(u64, 1) << 32)) return TzError.AddressWrap;

        if (self.all_ns) return .non_secure;

        var matched_attr: ?SauAttr = null;
        var overlapped_any = false;
        var fully_contained = false;

        if (self.region_count > max_sau_regions) return TzError.TooManyRegions;
        for (self.regions[0..self.region_count]) |r| {
            if (mpu.rangesOverlap(base, len, r.base, r.size)) {
                overlapped_any = true;
                const r_end: u64 = @as(u64, r.base) + @as(u64, r.size);
                if (@as(u64, base) >= @as(u64, r.base) and end_u64 <= r_end) {
                    fully_contained = true;
                    matched_attr = r.attr;
                } else {
                    return .mixed;
                }
            }
        }

        if (!overlapped_any) return .secure;
        if (!fully_contained) return .mixed;

        const attr = matched_attr orelse return .mixed;
        if (attr == .ns and self.enforce_ra8_idau_bit28) {
            // On RA8 IDAU, bit-28-clear flash/SRAM/periph aliases (< 0x6000_0000)
            // stay Secure even if a caller misprograms SAU. Check both endpoints
            // and 256MiB IDAU block transitions so an NS buffer cannot straddle
            // into a Secure alias window.
            const bit28: u32 = 1 << 28;
            const last: u32 = @intCast(end_u64 - 1);
            const base_secure_alias = (base & bit28) == 0 and base < 0x6000_0000;
            const last_secure_alias = (last & bit28) == 0 and last < 0x6000_0000;
            if (base_secure_alias and last_secure_alias) {
                return if ((base >> 28) == (last >> 28)) .secure else .mixed;
            }
            if (base_secure_alias or last_secure_alias) {
                return .mixed;
            }
            if (base < 0x6000_0000 and (base >> 28) != (last >> 28)) {
                return .mixed;
            }
        }
        return switch (attr) {
            .ns => .non_secure,
            .nsc => .non_secure_callable,
        };
    }

    /// CMSE-equivalent check (`cmse_check_address_range` for NS caller):
    /// succeeds iff `[base, base + len)` lies 100% inside Non-Secure memory
    /// (never Secure, never NSC, never straddling a boundary).
    pub fn validateNsBuffer(self: *const TzBoundary, base: u32, len: u32) TzError!void {
        const attr = try self.classifyRange(base, len);
        return switch (attr) {
            .non_secure => {},
            .mixed => TzError.CrossesSecurityBoundary,
            .secure, .non_secure_callable => TzError.NotNonSecureMemory,
        };
    }

    /// Validate that an NSC veneer entry target falls inside an `.nsc` region
    /// and is 4-byte aligned (Thumb-2 `SG` instruction alignment).
    pub fn validateNscEntry(self: *const TzBoundary, target_addr: u32) TzError!void {
        const aligned = target_addr & ~@as(u32, 1);
        if ((aligned & 0x3) != 0) return TzError.NotNscTarget;
        const attr = try self.classifyRange(aligned, 4);
        if (attr != .non_secure_callable) return TzError.NotNscTarget;
    }

    /// Encode all active SAU regions into hardware `SAU_RBAR`/`SAU_RLAR` pairs.
    pub fn encodeAll(self: *const TzBoundary, out: *[max_sau_regions]EncodedSauRegion) TzError!usize {
        if (self.region_count > max_sau_regions) return TzError.TooManyRegions;
        for (self.regions[0..self.region_count], 0..) |r, i| {
            out[i] = try encodeSauRegion(r);
        }
        return self.region_count;
    }
};

/// Per-thread TrustZone Secure-context metadata (for NS threads calling NSC veneers).
pub const TzThreadContext = struct {
    secure_context_id: u32 = 0,
    allow_nsc_calls: bool = false,
    ns_psplim: u32 = 0,
    fp_context_ns: bool = true,
};

test "TzBoundary rejects RA8 IDAU bit-28 straddles and corrupted region_count" {
    const regions = [_]SauRegion{
        // Misconfigured wide NS window straddling NS 0x1FFF_FFE0 into Secure 0x2000_0000.
        .{ .base = 0x1FFF_FFE0, .size = 0x0000_0040, .attr = .ns },
        // Misconfigured wide NS window spanning across 0x2000_0000..0x2FFF_FFFF Secure block.
        .{ .base = 0x1000_0000, .size = 0x2000_1000, .attr = .ns },
        // Normal NS SRAM alias (bit 28 set, same 256MiB block).
        .{ .base = 0x3210_0000, .size = 0x0001_0000, .attr = .ns },
    };
    const b1 = try TzBoundary.init(regions[0..1], 8, false, true);
    try std.testing.expectEqual(RangeAttribution.mixed, try b1.classifyRange(0x1FFF_FFE0, 0x40));
    try std.testing.expectError(TzError.CrossesSecurityBoundary, b1.validateNsBuffer(0x1FFF_FFE0, 0x40));

    const b2 = try TzBoundary.init(regions[1..2], 8, false, true);
    try std.testing.expectEqual(RangeAttribution.mixed, try b2.classifyRange(0x1000_0000, 0x2000_1000));

    var b3 = try TzBoundary.init(regions[2..3], 8, false, true);
    try std.testing.expectEqual(RangeAttribution.non_secure, try b3.classifyRange(0x3210_0000, 0x100));
    // Corrupted region_count must return TooManyRegions instead of trapping OOB.
    b3.region_count = max_sau_regions + 5;
    try std.testing.expectError(TzError.TooManyRegions, b3.classifyRange(0x3210_0000, 0x100));
    var encoded: [max_sau_regions]EncodedSauRegion = undefined;
    try std.testing.expectError(TzError.TooManyRegions, b3.encodeAll(&encoded));
}
