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
/// (`RA8FW-527`).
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

test "MPUv8 MAIR/RBAR/RLAR encoding and PMSAv8 rule enforcement" {
    // Verify default MAIR bytes.
    try std.testing.expectEqual(@as(u8, 0xFF), @as(u8, @truncate(mpu.default_mair.mair0)));
    try std.testing.expectEqual(@as(u8, 0x44), @as(u8, @truncate(mpu.default_mair.mair0 >> 8)));
    try std.testing.expectEqual(@as(u8, 0x00), @as(u8, @truncate(mpu.default_mair.mair0 >> 16)));

    // Valid RO executable code region.
    const code_r = mpu.Region{
        .base = 0x3210_0000,
        .size = 0x1000,
        .priv = .ro,
        .unpriv = .ro,
        .executable = true,
        .shareable = .non_shareable,
        .attr_idx = 0,
    };
    const enc = try mpu.encodeRegion(code_r);
    try std.testing.expect(enc.isEnabled());
    try std.testing.expectEqual(@as(u32, 0x3210_0000), enc.baseAddr());
    try std.testing.expectEqual(@as(u32, 0x3210_0FFF), enc.limitInclusive());
    // AP=11 (priv RO, unpriv RO) at bits [2:1] -> 0x6, XN=0.
    try std.testing.expectEqual(@as(u32, 0x3210_0006), enc.rbar);
    // LIMIT=0x3210_0FE0 | AttrIdx=0 | EN=1.
    try std.testing.expectEqual(@as(u32, 0x3210_0FE1), enc.rlar);

    // Reject W^X (RW + executable).
    try std.testing.expectError(mpu.ValidationError.WriteExecuteViolation, mpu.validateRegion(.{
        .base = 0x3210_0000,
        .size = 0x1000,
        .priv = .rw,
        .unpriv = .rw,
        .executable = true,
    }));

    // Reject unencodable permission pairs (priv RO + unpriv RW, or priv NONE).
    try std.testing.expectError(mpu.ValidationError.UnencodablePerms, mpu.validateRegion(.{
        .base = 0x3210_0000,
        .size = 0x1000,
        .priv = .ro,
        .unpriv = .rw,
    }));
    try std.testing.expectError(mpu.ValidationError.UnencodablePerms, mpu.validateRegion(.{
        .base = 0x3210_0000,
        .size = 0x1000,
        .priv = .none,
        .unpriv = .none,
    }));

    // Reject misalignment, empty, and 32-bit wrap.
    try std.testing.expectError(mpu.ValidationError.UnalignedBase, mpu.validateRegion(.{
        .base = 0x3210_0010,
        .size = 0x100,
    }));
    try std.testing.expectError(mpu.ValidationError.UnalignedSize, mpu.validateRegion(.{
        .base = 0x3210_0000,
        .size = 48,
    }));
    try std.testing.expectError(mpu.ValidationError.AddressWrap, mpu.validateRegion(.{
        .base = 0xFFFF_FF00,
        .size = 0x200,
    }));
}

test "MPUv8 region set rejects overlaps and EK-RA8D2 shared SRAM collisions" {
    const reserved = [_]mpu.ReservedRange{
        .{ .base = mpu.ek_ra8d2_shared_sram_base, .end_exclusive = mpu.ek_ra8d2_shared_sram_end },
    };

    // Adjacent non-overlapping regions pass.
    const ok_set = [_]mpu.Region{
        .{ .base = 0x3210_0000, .size = 0x1000, .priv = .ro, .unpriv = .ro, .executable = true },
        .{ .base = 0x3210_1000, .size = 0x1000, .priv = .rw, .unpriv = .rw, .executable = false },
    };
    try mpu.validateRegionSet(&ok_set, 8, &reserved);

    // 32-byte overlap fails.
    const overlap_set = [_]mpu.Region{
        .{ .base = 0x3210_0000, .size = 0x1020, .priv = .ro, .unpriv = .ro, .executable = true },
        .{ .base = 0x3210_1000, .size = 0x1000, .priv = .rw, .unpriv = .rw, .executable = false },
    };
    try std.testing.expectError(
        mpu.ValidationError.OverlappingRegions,
        mpu.validateRegionSet(&overlap_set, 8, &reserved),
    );

    // Overlap with board shared SRAM (0x2210_0000..0x221A_0000) rejected.
    const shared_hit = [_]mpu.Region{
        .{ .base = 0x2218_0000, .size = 0x1000, .priv = .rw, .unpriv = .rw },
    };
    try std.testing.expectError(
        mpu.ValidationError.OverlapsReserved,
        mpu.validateRegionSet(&shared_hit, 8, &reserved),
    );
}

test "TrustZone NS/S canonical SAU boundary rejects Secure/NSC/straddling buffers" {
    const boundary = tz.TzBoundary.ekRa8d2Canonical();

    var encoded: [tz.max_sau_regions]tz.EncodedSauRegion = undefined;
    const count = try boundary.encodeAll(&encoded);
    try std.testing.expectEqual(@as(usize, 5), count);
    // Region 0 is code_nsc: 0x1000_0000 size 0x10_0000 -> NSC bit (bit 1) + EN (bit 0) set.
    try std.testing.expectEqual(@as(u32, 0x1000_0000), encoded[0].rbar);
    try std.testing.expectEqual(@as(u32, 0x100F_FFE3), encoded[0].rlar);

    // Pure NS upper SRAM & NS MRAM pass.
    try boundary.validateNsBuffer(0x3210_0000, 0x4000);
    try boundary.validateNsBuffer(0x1208_0000, 0x1000);
    try boundary.validateNsBuffer(0x5001_0000, 0x100);

    // Secure SRAM (bit 28 clear, unmapped) rejected.
    try std.testing.expectError(tz.TzError.NotNonSecureMemory, boundary.validateNsBuffer(0x2200_0000, 0x100));

    // NSC veneer window is NOT an NS data buffer.
    try std.testing.expectError(tz.TzError.NotNonSecureMemory, boundary.validateNsBuffer(0x1000_0000, 0x100));

    // Buffer straddling end of NS SRAM into unmapped Secure space rejected.
    try std.testing.expectError(tz.TzError.CrossesSecurityBoundary, boundary.validateNsBuffer(0x321F_F000, 0x2000));

    // NSC veneer target validation.
    try boundary.validateNscEntry(0x1000_0041); // Thumb bit set, 4-byte aligned in code_nsc
    try std.testing.expectError(tz.TzError.NotNscTarget, boundary.validateNscEntry(0x1000_0042));
    try std.testing.expectError(tz.TzError.NotNscTarget, boundary.validateNscEntry(0x3210_0001));
}

test "capability grant isolation prevents W^X, Secure escape, and confused-deputy syscalls" {
    const boundary = tz.TzBoundary.ekRa8d2Canonical();
    const caps = grant.Capabilities{
        .sys_thread = true,
        .sys_queue = true,
        .mem_grant = true,
        .dma_coherent = false,
    };

    var table = try TestGrantTable.init(
        0,
        caps,
        0x3210_0000,
        0x1000, // code RX
        0x3210_1000,
        0x1000, // data RW-XN
        0x3210_2000,
        0x1000, // stack RW-XN
        &TestGrantTable.default_reserved,
        &boundary,
    );
    try std.testing.expectEqual(@as(u32, 3), table.encoded_count);

    // Add valid RO shared buffer in NS SRAM.
    const ro_grant = try table.addGrant(.{
        .base = 0x3211_0000,
        .size = 0x1000,
        .access = .read_only,
        .mem_class = .normal_cacheable,
    }, &TestGrantTable.default_reserved, &boundary);
    try std.testing.expectEqual(@as(u32, 4), table.encoded_count);

    // Reject DMA non-cacheable grant without dma_coherent capability.
    try std.testing.expectError(grant.GrantError.CapabilityDenied, table.addGrant(.{
        .base = 0x3212_0000,
        .size = 0x1000,
        .access = .read_write,
        .mem_class = .normal_non_cacheable,
    }, &TestGrantTable.default_reserved, &boundary));

    // Reject grant pointing into Secure RAM (0x2200_0000).
    try std.testing.expectError(grant.GrantError.CrossesTrustZoneBoundary, table.addGrant(.{
        .base = 0x2200_0000,
        .size = 0x1000,
        .access = .read_write,
    }, &TestGrantTable.default_reserved, &boundary));

    // Reject grant overlapping module's own data region.
    try std.testing.expectError(grant.GrantError.OverlapsExistingRegion, table.addGrant(.{
        .base = 0x3210_1800,
        .size = 0x1000,
        .access = .read_write,
    }, &TestGrantTable.default_reserved, &boundary));

    // Syscall authorization + confused-deputy checks:
    // Reading from RO grant succeeds; writing to RO grant fails!
    try table.authorizeSyscall(.queue_send, 0x3211_0100, 64, false);
    try std.testing.expectError(
        grant.GrantError.PointerNotWritable,
        table.authorizeSyscall(.queue_recv, 0x3211_0100, 64, true),
    );
    // Writing into module's own data succeeds.
    try table.authorizeSyscall(.queue_recv, 0x3210_1000, 128, true);
    // Confused-deputy pointer to kernel memory rejected.
    try std.testing.expectError(
        grant.GrantError.PointerOutOfBounds,
        table.authorizeSyscall(.queue_recv, 0x2200_0000, 32, true),
    );
    // Missing capability (`sys_timer` not granted) rejected.
    try std.testing.expectError(
        grant.GrantError.CapabilityDenied,
        table.authorizeSyscall(.timer_start, 0, 0, false),
    );

    // Revoking RO grant removes access immediately.
    try table.revokeGrant(ro_grant, &TestGrantTable.default_reserved);
    try std.testing.expectEqual(@as(u32, 3), table.encoded_count);
    try std.testing.expectError(
        grant.GrantError.PointerOutOfBounds,
        table.authorizeSyscall(.queue_send, 0x3211_0100, 64, false),
    );
}

fn buildTestModuleImage(buf: []u8, requested_caps: grant.Capabilities) []const u8 {
    // 2 relocs (8 bytes) + 32 bytes code + 16 bytes data.
    const reloc_count: u32 = 2;
    const code_size: u32 = 32;
    const data_size: u32 = 16;
    const bss_size: u32 = 64;

    const hdr_len = @sizeOf(loader.ModuleHeader);
    const reloc_off = hdr_len;
    const code_off = reloc_off + reloc_count * 4;
    const data_off = code_off + code_size;
    const total_len = data_off + data_size;

    @memset(buf[0..total_len], 0);
    // Reloc 0: offset 0 in .data -> points to code_base + 0x10.
    std.mem.writeInt(u32, buf[reloc_off..][0..4], 0, .little);
    // Reloc 1: offset 4 in .data -> points to data_base + 0x08.
    std.mem.writeInt(u32, buf[reloc_off + 4 ..][0..4], 4, .little);

    // Code payload marker.
    buf[code_off + 0] = 0x70;
    buf[code_off + 1] = 0x47; // BX LR

    // .data initial relative words before relocation.
    std.mem.writeInt(u32, buf[data_off + 0 ..][0..4], 0x0000_0010, .little); // code ref +0x10
    std.mem.writeInt(u32, buf[data_off + 4 ..][0..4], 0x8000_0008, .little); // data ref +0x08
    std.mem.writeInt(u32, buf[data_off + 8 ..][0..4], 0xDEAD_BEEF, .little);

    const payload_crc = loader.crc32(buf[hdr_len..total_len]);
    const hdr = loader.ModuleHeader{
        .code_size = code_size,
        .data_size = data_size,
        .bss_size = bss_size,
        .entry_offset = 0,
        .stack_size = 256,
        .reloc_count = reloc_count,
        .requested_caps = @bitCast(requested_caps),
        .priority = 12,
        .payload_crc32 = payload_crc,
    };
    @memcpy(buf[0..hdr_len], std.mem.asBytes(&hdr));
    return buf[0..total_len];
}

test "relocatable RMOD module loader relocates GOT, enforces CRC/TZ, and gates SVC syscalls" {
    var k = TestKernel.init();
    const boundary = tz.TzBoundary.ekRa8d2Canonical();
    var mgr = TestModuleMgr.init(&k, boundary);

    var img_buf: [256]u8 = undefined;
    const req_caps = grant.Capabilities{
        .sys_thread = true,
        .sys_queue = true,
        .mem_grant = true,
        .tz_nsc_call = true,
    };
    const img = buildTestModuleImage(&img_buf, req_caps);

    // Corrupted CRC rejected.
    var bad_buf: [256]u8 = undefined;
    @memcpy(bad_buf[0..img.len], img);
    bad_buf[img.len - 1] ^= 0xFF;
    var arena: [1024]u8 align(32) = undefined;
    try std.testing.expectError(
        loader.LoaderError.ChecksumMismatch,
        mgr.loadModule(bad_buf[0..img.len], &arena, 0x3214_0000, grant.Capabilities.all_standard, true),
    );

    // Loading into Secure SRAM rejected by TrustZone boundary.
    try std.testing.expectError(
        loader.LoaderError.GrantFailed,
        mgr.loadModule(img, &arena, 0x2200_0000, grant.Capabilities.all_standard, true),
    );

    // Valid load into NS upper SRAM (0x3214_0000).
    const mid = try mgr.loadModule(img, &arena, 0x3214_0000, grant.Capabilities.all_standard, true);
    const mod = &mgr.modules[mid];
    try std.testing.expectEqual(@as(u32, 0x3214_0000), mod.code_base);
    try std.testing.expectEqual(@as(u32, 0x3214_0020), mod.data_base);
    try std.testing.expectEqual(@as(u32, 2), mod.relocs_applied);

    // Verify relocated pointers inside .data (offset 32 in arena).
    const reloc0 = std.mem.readInt(u32, arena[32..36], .little);
    const reloc1 = std.mem.readInt(u32, arena[36..40], .little);
    try std.testing.expectEqual(@as(u32, 0x3214_0010), reloc0);
    try std.testing.expectEqual(@as(u32, 0x3214_0028), reloc1);

    // Entry thread runs unprivileged with compiled PMSAv8 MPU table.
    const tid = mod.entry_thread;
    const tcb = try k.tcbConst(tid);
    try std.testing.expectEqual(rtos.tcb.Privilege.unprivileged, tcb.privilege);
    try std.testing.expectEqual(@as(u32, 3), tcb.arch.mpu_region_count);

    // Start scheduler -> module thread runs.
    try std.testing.expectEqual(tid, try k.start());

    // Authorized SVC syscalls succeed.
    try std.testing.expectEqual(@as(i32, 0), mgr.dispatchSyscall(tid, .queue_recv, 0, mod.data_base, 16).status);
    try std.testing.expectEqual(@as(i32, 0), mgr.dispatchSyscall(tid, .nsc_gateway, 0x1000_0081, 0, 0).status);

    // Unauthorized confused-deputy & non-NSC targets denied.
    try std.testing.expect(mgr.dispatchSyscall(tid, .queue_recv, 0, 0x2200_0000, 16).status < 0);
    try std.testing.expect(mgr.dispatchSyscall(tid, .nsc_gateway, 0x2200_0001, 0, 0).status < 0);
    try std.testing.expectEqual(@as(u64, 2), mgr.denied_syscall_count);

    // Dynamic grant updates TCB MPU count live.
    _ = try mgr.grantMemory(mid, .{ .base = 0x3215_0000, .size = 0x1000, .access = .read_write });
    try std.testing.expectEqual(@as(u32, 4), (try k.tcbConst(tid)).arch.mpu_region_count);

    try mgr.unloadModule(mid);
    try std.testing.expect(!mgr.modules[mid].active);
}

test "TrustZone IDAU bit-28 defense overrides misprogrammed SAU and module slots recycle cleanly" {
    // Even if a misconfigured SAU region marks bit-28-clear 0x2200_0000 as NS,
    // RA8 IDAU enforcement keeps it Secure.
    const misprog = [_]tz.SauRegion{
        .{ .base = 0x2200_0000, .size = 0x10000, .attr = .ns },
    };
    const b_enforced = try tz.TzBoundary.init(&misprog, 8, false, true);
    try std.testing.expectEqual(tz.RangeAttribution.secure, try b_enforced.classifyRange(0x2200_0000, 0x100));
    try std.testing.expectError(tz.TzError.NotNonSecureMemory, b_enforced.validateNsBuffer(0x2200_0000, 0x100));

    // Board MPU map snapshot is idempotent.
    var board_map = mpu.BoardMpuMap{};
    rtos.arch_armv8m.snapshotBoardMpu(&board_map);
    try std.testing.expectEqual(@as(u32, 1), board_map.captured);

    // Module slots recycle after unloadModule.
    var k = TestKernel.init();
    var mgr = TestModuleMgr.init(&k, tz.TzBoundary.ekRa8d2Canonical());
    var img_buf: [256]u8 = undefined;
    const img = buildTestModuleImage(&img_buf, .{ .sys_thread = true });
    var arenas: [4][1024]u8 align(32) = undefined;

    var ids: [4]rtos.config.ModuleId = undefined;
    for (0..4) |i| {
        const base: u32 = 0x3214_0000 + @as(u32, @intCast(i)) * 0x1000;
        ids[i] = try mgr.loadModule(img, &arenas[i], base, grant.Capabilities.all_standard, false);
    }
    var extra_arena: [1024]u8 align(32) = undefined;
    try std.testing.expectError(
        loader.LoaderError.OutOfModuleSlots,
        mgr.loadModule(img, &extra_arena, 0x3215_0000, grant.Capabilities.all_standard, false),
    );
    try mgr.unloadModule(ids[1]);
    const recycled = try mgr.loadModule(img, &extra_arena, 0x3215_0000, grant.Capabilities.all_standard, false);
    try std.testing.expectEqual(ids[1], recycled);
}

const rtos = @import("root.zig");
const mpu = @This();

const tz = rtos.tz;
const grant = rtos.grant;
const loader = rtos.module_loader;

const test_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_mpu_regions = 8,
    .max_grants_per_module = 4,
    .max_modules = 4,
};

const TestKernel = rtos.Kernel(test_cfg);
const TestGrantTable = rtos.ModuleGrantTable(test_cfg);
const TestModuleMgr = rtos.ModuleManager(test_cfg);
