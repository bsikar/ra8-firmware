//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic unit tests for PMSAv8 MPU (`MAIR`/`RBAR`/`RLAR`) validation,
//! capability grant isolation, W^X enforcement, confused-deputy syscall guards,
//! TrustZone NS/S SAU boundaries, and the relocatable `RMOD` module loader
//! (`RA8FW-1620`).

const std = @import("std");
const rtos = @import("fw_rtos");

const mpu = rtos.mpu;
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
