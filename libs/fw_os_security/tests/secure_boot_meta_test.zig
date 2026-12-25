//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_security.secure_boot_meta`: dual-copy A/B
//! CRC-32 + Ed25519 signed boot manifests, torn-write & forgery fallback,
//! anti-rollback epoch gating, and trial-boot / CrashRecovery rollback.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const sec = @import("fw_os_security");
const bm = sec.secure_boot_meta;

fn makeKeyPair(seed_byte: u8) Ed25519.KeyPair {
    const seed: [32]u8 = @splat(seed_byte);
    return Ed25519.KeyPair.generateDeterministic(seed) catch unreachable;
}

test "DualBootMetaStore commits alternating signed A/B copies and falls back on torn write or forgery" {
    const kp = makeKeyPair(0x71);
    var ring = sec.KeyRing.init();
    try ring.addKey(1, kp.public_key.toBytes(), sec.DomainMask.boot_manifest, 1);
    var rev = sec.RevocationList.init();
    var verifier = sec.ArtifactVerifier.init(&ring, &rev, null);

    var store = bm.DualBootMetaStore.init();

    // Commit sequence 1 -> copy_a
    var m1: bm.SignedBootManifest = .{
        .ota = .{
            .active_slot = 0,
            .security_epoch = 2,
            .slot_a_ver = .{ .major = 1, .minor = 0, .patch = 0 },
        },
        .cpu0_sha256 = sec.fwapp_verify.sha256Bytes("CPU0_V1"),
        .cpu1_sha256 = sec.fwapp_verify.sha256Bytes("CPU1_V1"),
    };
    const c1 = try store.commitSigned(&m1, 1, kp);
    try std.testing.expectEqual(bm.BootCopy.copy_a, c1);

    // Commit sequence 2 -> copy_b
    var m2 = m1;
    m2.ota.active_slot = 1;
    m2.ota.security_epoch = 3;
    m2.ota.slot_b_ver = .{ .major = 1, .minor = 1, .patch = 0 };
    const c2 = try store.commitSigned(&m2, 1, kp);
    try std.testing.expectEqual(bm.BootCopy.copy_b, c2);

    // Both valid -> selects higher sequence (copy_b, seq=2)
    const loaded = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_b, loaded.selected_copy);
    try std.testing.expect(!loaded.fallback_used);
    try std.testing.expectEqual(@as(u32, 2), loaded.manifest.sequence);
    try std.testing.expectEqual(@as(u8, 1), loaded.manifest.ota.active_slot);

    // Simulate power-loss torn write on newer copy_b -> cleanly falls back to signed copy_a!
    @memset(store.copy_b[80..150], 0xFF);
    const fb = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_a, fb.selected_copy);
    try std.testing.expect(fb.fallback_used);
    try std.testing.expect(fb.copy_a_valid);
    try std.testing.expect(!fb.copy_b_valid);
    try std.testing.expectEqual(@as(u32, 1), fb.manifest.sequence);

    // Simulate attacker forging copy_b with valid CRC-32 but rogue Ed25519 key -> still rejected!
    const rogue_kp = makeKeyPair(0x99);
    var forged = m2;
    forged.sequence = 99;
    try forged.sealAndSign(1, rogue_kp);
    forged.encode(&store.copy_b);
    const after_forgery = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_a, after_forgery.selected_copy);
    try std.testing.expect(after_forgery.fallback_used);

    // Raising min_epoch above copy_a's epoch (2 -> 3) rejects rollback cleanly!
    try std.testing.expectError(error.NoValidBootManifest, store.loadVerified(&verifier, 3));
}

test "auditTrialBoot and confirmActiveSlot align with fw_os OtaManager + CrashRecovery" {
    var m: bm.SignedBootManifest = .{
        .ota = .{
            .active_slot = 1, // Booting trial slot B
            .pending_slot = 1,
            .trial_boot_pending = 1,
            .trial_boot_attempts = 0,
            .max_trial_boots = 2,
            .slot_a_ver = .{ .major = 1, .minor = 0, .patch = 0 },
            .slot_b_ver = .{ .major = 1, .minor = 2, .patch = 0 },
            .min_version = .{ .major = 1, .minor = 0, .patch = 0 },
        },
    };
    m.ota.seal();

    // First normal trial boot increments attempt counter (0 -> 1)
    const r1 = bm.auditTrialBoot(&m, false, 1);
    try std.testing.expect(!r1.rolled_back);
    try std.testing.expect(r1.trial_active);
    try std.testing.expectEqual(bm.OtaSlot.slot_b, r1.active_slot);
    try std.testing.expectEqual(@as(u8, 1), m.ota.trial_boot_attempts);

    // Safe-mode crash during trial boot triggers immediate rollback to slot A!
    const r2 = bm.auditTrialBoot(&m, true, 3);
    try std.testing.expect(r2.rolled_back);
    try std.testing.expect(!r2.trial_active);
    try std.testing.expect(r2.safe_mode_requested);
    try std.testing.expectEqual(bm.OtaSlot.slot_a, r2.active_slot);
    try std.testing.expectEqual(@as(u32, 1), m.ota.rollbacks_performed);
    try std.testing.expect(m.ota.isValid());

    // Confirming a healthy new trial on slot B ratchets min_version -> 1.2.0
    m.ota.active_slot = 1;
    m.ota.trial_boot_pending = 1;
    bm.confirmActiveSlot(&m);
    try std.testing.expectEqual(@as(u8, 0), m.ota.trial_boot_pending);
    try std.testing.expectEqual(@as(u32, 1), m.ota.updates_confirmed);
    try std.testing.expectEqual(bm.SemVer{ .major = 1, .minor = 2, .patch = 0 }, m.ota.min_version);
    try std.testing.expect(m.ota.isValid());

    // Structural OtaBootMeta export preserves exact 52-byte layout
    try std.testing.expectEqual(@as(usize, 52), @sizeOf(bm.OtaBootMeta));
    const copy = m.exportOtaBootMeta(bm.OtaBootMeta);
    try std.testing.expect(copy.isValid());
    try std.testing.expectEqual(m.ota.crc32, copy.crc32);
}
