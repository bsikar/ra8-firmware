//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

fn makeValidManifest(payload: []const u8) os.FwappManifest {
    var m = os.FwappManifest{
        .code_offset = os.fwapp.MANIFEST_SIZE,
        .code_size = 4096,
        .rodata_offset = os.fwapp.MANIFEST_SIZE + 4096,
        .rodata_size = 1024,
        .ram_size = 65536,
        .stack_size = 8192,
        .entry_offset = 64,
        .requested_caps = .{ .display = true, .input = true, .storage_app_dir = true },
        .payload_crc32 = std.hash.Crc32.hash(payload),
    };
    m.setAppId("chess.fwapp");
    m.setTitle("Chess");
    m.signature[0] = 0xAB;
    m.signature[63] = 0xCD;
    return m;
}

test "fwapp manifest encode, parse, CRC-32 verification, and corruption rejection" {
    var payload: [5120]u8 = @splat(0x5A);
    const m = makeValidManifest(&payload);

    var hdr: [os.fwapp.MANIFEST_SIZE]u8 = undefined;
    const n = try os.fwapp.encodeManifest(&m, &hdr);
    try testing.expectEqual(os.fwapp.MANIFEST_SIZE, n);

    const parsed = try os.fwapp.parseManifest(&hdr);
    try testing.expectEqualStrings("chess.fwapp", parsed.appId());
    try testing.expectEqualStrings("Chess", parsed.title());
    try testing.expectEqual(@as(u32, 4096), parsed.code_size);
    try testing.expectEqual(@as(u32, 1024), parsed.rodata_size);
    try testing.expectEqual(@as(u32, 65536), parsed.ram_size);
    try testing.expect(parsed.hasNonZeroSignature());

    // Header CRC tamper rejected.
    var bad_hdr = hdr;
    bad_hdr[25] ^= 0x01;
    try testing.expectError(os.FwappError.HeaderCrcMismatch, os.fwapp.parseManifest(&bad_hdr));

    // Bad magic & truncated header rejected.
    var bad_magic = hdr;
    bad_magic[0] = 0;
    try testing.expectError(os.FwappError.BadMagic, os.fwapp.parseManifest(&bad_magic));
    try testing.expectError(os.FwappError.TruncatedHeader, os.fwapp.parseManifest(hdr[0..64]));

    // Payload CRC & length verification + pluggable signature verifier.
    const MockSig = struct {
        accept: bool = true,
        fn verify(raw: *anyopaque, _: []const u8, _: []const u8, sig: *const [64]u8) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            return self.accept and sig[0] == 0xAB and sig[63] == 0xCD;
        }
    };
    var sig_ok = MockSig{ .accept = true };
    const verified = try os.fwapp.verifyImage(
        &parsed,
        &hdr,
        &payload,
        .{ .ptr = @ptrCast(&sig_ok), .verify = MockSig.verify },
        true,
    );
    try testing.expect(verified);

    // Reject missing verifier when signature required.
    try testing.expectError(
        os.FwappError.SignatureRequired,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, null, true),
    );

    // Reject bad signature.
    var sig_bad = MockSig{ .accept = false };
    try testing.expectError(
        os.FwappError.SignatureInvalid,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, .{ .ptr = @ptrCast(&sig_bad), .verify = MockSig.verify }, true),
    );

    // Reject payload tamper.
    payload[100] ^= 0xFF;
    try testing.expectError(
        os.FwappError.PayloadCrcMismatch,
        os.fwapp.verifyImage(&parsed, &hdr, &payload, null, false),
    );
}

test "fwapp CapabilityPolicy enforces signature, RAM/code budgets, and capability mask" {
    var payload: [5120]u8 = @splat(0x11);
    var m = makeValidManifest(&payload);
    const policy = os.CapabilityPolicy{
        .allowed_mask = .{ .display = true, .input = true, .storage_app_dir = true },
        .require_signature = true,
        .max_ram_kb = 128,
        .max_code_kb = 64,
    };

    const granted = try policy.evaluate(&m, true);
    try testing.expect(granted.display and granted.input and granted.storage_app_dir);
    try testing.expect(!granted.network);

    // Unsigned rejected when require_signature = true.
    try testing.expectError(os.FwappError.SignatureRequired, policy.evaluate(&m, false));

    // Requesting unallowed network capability denied.
    m.requested_caps.network = true;
    try testing.expectError(os.FwappError.CapabilityDenied, policy.evaluate(&m, true));
    m.requested_caps.network = false;

    // Exceeding RAM budget denied.
    m.ram_size = 256 * 1024;
    try testing.expectError(os.FwappError.RamBudgetExceeded, policy.evaluate(&m, true));
}

test "fwapp Cortex-M85 PMSAv8 MPU builder enforces 32B alignment, non-overlap, and strict W^X" {
    var payload: [5120]u8 = @splat(0x22);
    const m = makeValidManifest(&payload);
    const granted = os.FwappCapabilities{ .display = true, .input = true };

    const plan = try os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0000,
        .rodata_base = 0x0204_1000,
        .ram_base = 0x2208_0000,
        .stack_guard_bytes = 64,
        .shared_ipc_base = 0x220C_0000,
        .shared_ipc_size = 4096,
    });
    try os.fwapp.validateMpuPlan(&plan);
    try testing.expectEqual(@as(usize, 5), plan.slice().len);

    // Verify exact Armv8.1-M PMSAv8 RBAR/RLAR invariants per region:
    // Region 0: Code RX (AP=all_ro=0b11, XN=0, PXN=1, EN=1).
    const r_code = plan.slice()[0];
    try testing.expectEqual(os.MpuRegionKind.code_rx, r_code.kind);
    try testing.expectEqual(@as(u32, 0x0204_0000), r_code.rbar() & 0xFFFF_FFE0);
    try testing.expectEqual(@as(u32, 0), r_code.rbar() & 1); // XN = 0
    try testing.expectEqual(@as(u32, 0b11 << 1), r_code.rbar() & 0b110); // AP = all_ro
    try testing.expectEqual(@as(u32, 1 << 4), r_code.rlar() & (1 << 4)); // PXN = 1
    try testing.expectEqual(@as(u32, 1), r_code.rlar() & 1); // EN = 1

    // Region 1: Rodata RO (AP=all_ro, XN=1, PXN=1).
    const r_ro = plan.slice()[1];
    try testing.expectEqual(os.MpuRegionKind.rodata_ro, r_ro.kind);
    try testing.expectEqual(@as(u32, 1), r_ro.rbar() & 1); // XN = 1

    // Region 2: Stack guard (privileged_ro_only, XN=1) and Region 3: RAM RW (all_rw, XN=1).
    const r_guard = plan.slice()[2];
    const r_ram = plan.slice()[3];
    try testing.expectEqual(os.MpuRegionKind.stack_guard, r_guard.kind);
    try testing.expectEqual(@as(u32, 0x2208_0000), r_guard.base);
    try testing.expectEqual(@as(u32, 0x2208_0040), r_ram.base);
    try testing.expectEqual(@as(u32, 65536 - 64), r_ram.size);
    try testing.expectEqual(@as(u32, 1), r_ram.rbar() & 1); // XN = 1 (strict W^X)

    // Unaligned code_base rejected!
    try testing.expectError(os.FwappError.MpuUnaligned, os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0010, // not 32B aligned
        .ram_base = 0x2208_0000,
    }));

    // Overlapping RAM & shared IPC rejected!
    try testing.expectError(os.FwappError.MpuOverlap, os.fwapp.buildMpuPlan(&m, granted, .{
        .code_base = 0x0204_0000,
        .ram_base = 0x2208_0000,
        .shared_ipc_base = 0x2208_1000,
        .shared_ipc_size = 4096,
    }));

    // Direct W^X violation rejected by validateMpuPlan!
    var wx_plan = os.MpuPlan{};
    wx_plan.regions[0] = .{
        .kind = .ram_rw,
        .base = 0x2208_0000,
        .size = 4096,
        .access = .all_rw,
        .xn = false, // RWX violation!
        .pxn = true,
    };
    wx_plan.count = 1;
    try testing.expectError(os.FwappError.MpuWxViolation, os.fwapp.validateMpuPlan(&wx_plan));
}
