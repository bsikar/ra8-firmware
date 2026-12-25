//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Phase 3 tests for `fw_os_security`: per-unit device identity, Ed25519
//! attestation challenge/response, irreversible factory-provisioning FSM,
//! and fail-closed SPKI SHA-256 TLS certificate pinning with rotation.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const sec = @import("fw_os_security");

fn makeHash(seed: u8) [32]u8 {
    var out: [32]u8 = undefined;
    for (&out, 0..) |*b, i| b.* = seed ^ @as(u8, @truncate((i * 37) + 11));
    return out;
}

test "device_identity irreversible provisioning FSM and TrustZone non-exportable key isolation" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = .{ 0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F };
    var dev = sec.DeviceIdentity.init(uid);

    try std.testing.expectEqual(sec.ProvisioningState.unprovisioned, dev.state);
    try std.testing.expect(!dev.isProvisioned());
    try std.testing.expect(!dev.isProductionLocked());

    // FSM transition table strictly forward-only.
    try std.testing.expect(sec.DeviceIdentity.canTransition(.unprovisioned, .provisioned));
    try std.testing.expect(sec.DeviceIdentity.canTransition(.provisioned, .production_locked));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.unprovisioned, .production_locked));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.provisioned, .unprovisioned));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.production_locked, .provisioned));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.production_locked, .unprovisioned));

    const dev_seed = makeHash(0x33);
    // Non-secure callers cannot provision or lock the device.
    try std.testing.expectError(
        error.AccessDenied,
        dev.provision(&ks, .non_secure, dev_seed, 3, 202601, "RA8E-000042"),
    );
    // Cannot lock before provisioning.
    try std.testing.expectError(error.NotProvisioned, dev.lockProduction(.secure));

    // Provision in secure world.
    const handle = try dev.provision(&ks, .secure, dev_seed, 3, 202601, "RA8E-000042");
    try std.testing.expectEqual(sec.ProvisioningState.provisioned, dev.state);
    try std.testing.expect(dev.isProvisioned());
    try std.testing.expectEqualStrings("RA8E-000042", dev.info.serialSlice());

    // Private key MUST NOT be exportable from either secure or non-secure world.
    var leak_buf: [64]u8 = undefined;
    try std.testing.expectError(error.NonExportable, ks.exportKey(.secure, handle, &leak_buf));
    try std.testing.expectError(error.AccessDenied, ks.exportKey(.non_secure, handle, &leak_buf));

    // Re-provisioning is refused.
    try std.testing.expectError(
        error.AlreadyProvisioned,
        dev.provision(&ks, .secure, makeHash(0x44), 3, 202601, "RA8E-000099"),
    );

    // Bind factory CA certificate while in `.provisioned`.
    const factory_seed = makeHash(0x88);
    const factory_kp = try Ed25519.KeyPair.generateDeterministic(factory_seed);
    const factory_pub = factory_kp.public_key.toBytes();
    const cert_sig = try sec.device_identity.signFactoryCert(factory_seed, &dev.info);

    // Bad cert signature rejected before mutating state.
    var bad_sig = cert_sig;
    bad_sig[0] ^= 0x01;
    try std.testing.expectError(
        error.SignatureInvalid,
        dev.installFactoryCertificate(.secure, factory_pub, bad_sig),
    );
    try std.testing.expect(!dev.info.has_factory_cert);

    // Valid cert signature accepted.
    try dev.installFactoryCertificate(.secure, factory_pub, cert_sig);
    try std.testing.expect(dev.info.has_factory_cert);
    try std.testing.expect(dev.info.verifyFactoryCert(factory_pub));

    // Lock production irreversibly.
    try std.testing.expectError(error.AccessDenied, dev.lockProduction(.non_secure));
    try dev.lockProduction(.secure);
    try std.testing.expectEqual(sec.ProvisioningState.production_locked, dev.state);
    try std.testing.expect(dev.isProductionLocked());

    // Further provisioning, cert edits, or re-locking are permanently blocked.
    try std.testing.expectError(error.ProductionLocked, dev.lockProduction(.secure));
    try std.testing.expectError(
        error.ProductionLocked,
        dev.installFactoryCertificate(.secure, factory_pub, cert_sig),
    );
    try std.testing.expectError(
        error.ProductionLocked,
        dev.provision(&ks, .secure, makeHash(0x55), 4, 202602, "RA8E-BAD"),
    );
}

test "device_identity Ed25519 attestation challenge/response verifies genuine device, firmware hash, and epoch" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = .{ 0xAA, 0xBB, 0xCC, 0xDD, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 };
    var dev = sec.DeviceIdentity.init(uid);

    const dev_seed = makeHash(0x21);
    const factory_seed = makeHash(0x71);
    const factory_pub = (try Ed25519.KeyPair.generateDeterministic(factory_seed)).public_key.toBytes();

    // Unprovisioned device cannot attest.
    const challenge: sec.AttestationChallenge = .{ .nonce = makeHash(0xA1), .requested_at_epoch_s = 1_760_000_000 };
    const fw_hash = makeHash(0xF0);
    try std.testing.expectError(
        error.NotProvisioned,
        dev.attest(&ks, .non_secure, challenge, fw_hash, 5, 0, 12_345),
    );

    _ = try dev.provision(&ks, .secure, dev_seed, 2, 202603, "RA8E-100001");
    const cert_sig = try sec.device_identity.signFactoryCert(factory_seed, &dev.info);
    try dev.installFactoryCertificate(.secure, factory_pub, cert_sig);
    try dev.lockProduction(.secure);

    // Zero challenge nonce is rejected.
    try std.testing.expectError(
        error.InvalidChallenge,
        dev.attest(&ks, .non_secure, .{ .nonce = @splat(0) }, fw_hash, 5, 0, 12_345),
    );

    // Non-secure caller triggers NSC Ed25519 attestation without ever seeing private key bytes.
    const report = try dev.attest(&ks, .non_secure, challenge, fw_hash, 5, 1, 98_765);
    try std.testing.expectEqual(@as(u32, 1), dev.attestation_count);

    // Full verification including factory CA certificate chain.
    try report.verifyWithFactoryCert(&dev.info, factory_pub, challenge.nonce, fw_hash, 5, true);
    const zero_digest: [32]u8 = @splat(0);
    try std.testing.expect(!std.mem.eql(u8, &dev.info.deviceIdDigest(), &zero_digest));

    // Adversarial checks: wrong challenge, tampered firmware hash, stale epoch, tampered signature, wrong CA.
    try std.testing.expectError(
        error.ChallengeMismatch,
        report.verify(makeHash(0xA2), dev.info.device_pubkey, fw_hash, 5, true),
    );
    try std.testing.expectError(
        error.FirmwareHashMismatch,
        report.verify(challenge.nonce, dev.info.device_pubkey, makeHash(0xF1), 5, true),
    );
    try std.testing.expectError(
        error.EpochTooOld,
        report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 6, true),
    );
    var tampered = report;
    tampered.security_epoch = 99;
    try std.testing.expectError(
        error.SignatureInvalid,
        tampered.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 5, true),
    );
    const wrong_ca_pub = (try Ed25519.KeyPair.generateDeterministic(makeHash(0x99))).public_key.toBytes();
    try std.testing.expectError(
        error.SignatureInvalid,
        report.verifyWithFactoryCert(&dev.info, wrong_ca_pub, challenge.nonce, fw_hash, 5, true),
    );
}

test "device_identity public serialization enforces CRC-32 and blocks provisioning state downgrade" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = @splat(0x4E);
    var dev = sec.DeviceIdentity.init(uid);
    const handle = try dev.provision(&ks, .secure, makeHash(0x12), 1, 202604, "RA8E-PERSIST-1");

    var prov_blob: [sec.DeviceIdentity.serialized_bytes]u8 = undefined;
    const prov_bytes = try dev.serializePublic(&prov_blob);

    try dev.lockProduction(.secure);
    var lock_blob: [sec.DeviceIdentity.serialized_bytes]u8 = undefined;
    const lock_bytes = try dev.serializePublic(&lock_blob);

    // Fresh instance restores production_locked cleanly.
    var restored = sec.DeviceIdentity.init(uid);
    try restored.loadPublicMonotonic(lock_bytes, handle);
    try std.testing.expect(restored.isProductionLocked());
    try std.testing.expectEqualStrings("RA8E-PERSIST-1", restored.info.serialSlice());

    // Downgrading production_locked back to provisioned via older NVM blob is refused.
    try std.testing.expectError(
        error.InvalidStateTransition,
        restored.loadPublicMonotonic(prov_bytes, handle),
    );

    // Corrupted CRC rejected.
    var bad_blob = lock_blob;
    bad_blob[50] ^= 0x80;
    var fresh = sec.DeviceIdentity.init(uid);
    try std.testing.expectError(error.CorruptData, fresh.loadPublicMonotonic(&bad_blob, handle));
}

test "tls_pinning validates primary/backup pins, expiry, clock guard, and fail-closed policy for OPDS/KOSync/OTA" {
    var table = sec.TlsPinTable.init();
    const now: u64 = 1_760_000_000;
    const exp: u64 = now + (90 * 86400);

    const opds_primary = sec.tls_pinning.computeSpkiSha256("DER-SPKI-OPDS-PRIMARY-2026");
    const opds_backup = sec.tls_pinning.computeSpkiSha256("DER-SPKI-OPDS-BACKUP-2026");
    const kosync_primary = sec.tls_pinning.computeSpkiSha256("DER-SPKI-KOSYNC-PRIMARY-2026");
    const ota_primary = sec.tls_pinning.computeSpkiSha256("DER-SPKI-OTA-PRIMARY-2026");

    // Critical services MUST fail closed: report_only is refused.
    try std.testing.expectError(
        error.PolicyMustBeFailClosed,
        table.upsert(.opds, "opds.books.example", opds_primary, opds_backup, now - 60, exp, 1, .report_only),
    );
    try std.testing.expectError(
        error.PolicyMustBeFailClosed,
        table.upsert(.kosync, "sync.books.example", kosync_primary, null, now - 60, exp, 1, .report_only),
    );
    try std.testing.expectError(
        error.PolicyMustBeFailClosed,
        table.upsert(.ota, "ota.ra8.example", ota_primary, null, now - 60, exp, 1, .report_only),
    );

    // Insert valid fail-closed pins (host normalization handles mixed case).
    try table.upsert(.opds, "OPDS.Books.Example", opds_primary, opds_backup, now - 60, exp, 1, .fail_closed);
    try table.upsert(.kosync, "sync.books.example", kosync_primary, null, now - 60, exp, 1, .fail_closed);
    try table.upsert(.ota, "ota.ra8.example", ota_primary, null, now - 60, exp, 1, .fail_closed);

    // Primary match succeeds with rotation_recommended == false (90 days left).
    const r1 = try table.validatePeerSpki(.opds, "opds.books.example", opds_primary, now);
    try std.testing.expectEqual(sec.PinMatchKind.matched_primary, r1.matched);
    try std.testing.expect(!r1.rotation_recommended);

    // Intermediate cert chain matching backup pin succeeds and flags rotation_recommended.
    const leaf_unknown = sec.tls_pinning.computeSpkiSha256("DER-SPKI-LEAF-NEW");
    const chain = [_][32]u8{ leaf_unknown, opds_backup };
    const r2 = try table.validatePeerChain(.opds, "opds.books.example", &chain, now);
    try std.testing.expectEqual(sec.PinMatchKind.matched_backup, r2.matched);
    try std.testing.expect(r2.rotation_recommended);
    try std.testing.expectEqual(@as(u32, 1), table.backup_hit_count);

    // Expiring soon (< 14 days left) flags rotation_recommended even on primary match.
    const r3 = try table.validatePeerSpki(.ota, "ota.ra8.example", ota_primary, exp - (7 * 86400));
    try std.testing.expect(r3.rotation_recommended);

    // Unset RTC clock (`now == 0`) fails closed.
    try std.testing.expectError(
        error.ClockUnset,
        table.validatePeerSpki(.ota, "ota.ra8.example", ota_primary, 0),
    );

    // Expired pin fails closed.
    try std.testing.expectError(
        error.PinExpired,
        table.validatePeerSpki(.ota, "ota.ra8.example", ota_primary, exp),
    );

    // Pin not yet valid fails closed.
    try std.testing.expectError(
        error.PinNotYetValid,
        table.validatePeerSpki(.ota, "ota.ra8.example", ota_primary, now - 120),
    );

    // Wrong SPKI fails closed.
    try std.testing.expectError(
        error.PinMismatch,
        table.validatePeerSpki(.kosync, "sync.books.example", makeHash(0xDE), now),
    );

    // Unpinned host or cross-service host fails closed.
    try std.testing.expectError(
        error.HostNotPinned,
        table.validatePeerSpki(.ota, "unpinned.example", ota_primary, now),
    );
    try std.testing.expectError(
        error.HostNotPinned,
        table.validatePeerSpki(.ota, "opds.books.example", opds_primary, now),
    );
}

test "tls_pinning supports zero-downtime backup-to-primary pin rotation and rejects epoch rollback" {
    var table = sec.TlsPinTable.init();
    const t0: u64 = 1_760_000_000;
    const pin_v1 = sec.tls_pinning.computeSpkiSha256("OTA-SPKI-V1");
    const pin_v2 = sec.tls_pinning.computeSpkiSha256("OTA-SPKI-V2");
    const pin_v3 = sec.tls_pinning.computeSpkiSha256("OTA-SPKI-V3");

    try table.upsert(.ota, "ota.ra8.example", pin_v1, pin_v2, t0, t0 + (60 * 86400), 1, .fail_closed);

    // Epoch rollback during rotation or upsert is refused.
    try std.testing.expectError(
        error.EpochRollback,
        table.rotatePins(.ota, "ota.ra8.example", pin_v3, t0 + 100, t0 + (120 * 86400), 1),
    );
    try std.testing.expectError(
        error.InvalidPin,
        table.rotatePins(.ota, "ota.ra8.example", pin_v2, t0 + 100, t0 + (120 * 86400), 2),
    );

    // Rotate: pin_v2 becomes primary, pin_v3 becomes new backup, epoch -> 2.
    try table.rotatePins(.ota, "ota.ra8.example", pin_v3, t0 + 100, t0 + (120 * 86400), 2);

    // Old pin_v1 is now rejected!
    try std.testing.expectError(
        error.PinMismatch,
        table.validatePeerSpki(.ota, "ota.ra8.example", pin_v1, t0 + 200),
    );
    // Promoted pin_v2 matches as primary; new pin_v3 matches as backup.
    const p_res = try table.validatePeerSpki(.ota, "ota.ra8.example", pin_v2, t0 + 200);
    try std.testing.expectEqual(sec.PinMatchKind.matched_primary, p_res.matched);
    try std.testing.expectEqual(@as(u32, 2), p_res.pin_epoch);

    const b_res = try table.validatePeerSpki(.ota, "ota.ra8.example", pin_v3, t0 + 200);
    try std.testing.expectEqual(sec.PinMatchKind.matched_backup, b_res.matched);
}

test "tls_pinning CRC-32 serialization round-trips and rejects corruption and invalid pins" {
    var table = sec.TlsPinTable.init();
    const now: u64 = 1_760_000_000;
    const p1 = makeHash(0x11);
    const p2 = makeHash(0x22);

    // Reject invalid inputs (empty host, bad host chars, zero digest, duplicate primary/backup).
    try std.testing.expectError(error.InvalidHost, table.upsert(.opds, "", p1, p2, now, now + 1000, 1, .fail_closed));
    try std.testing.expectError(error.InvalidHost, table.upsert(.opds, ".bad.example", p1, p2, now, now + 1000, 1, .fail_closed));
    try std.testing.expectError(error.InvalidPin, table.upsert(.opds, "ok.example", @splat(0), p2, now, now + 1000, 1, .fail_closed));
    try std.testing.expectError(error.InvalidPin, table.upsert(.opds, "ok.example", p1, p1, now, now + 1000, 1, .fail_closed));

    try table.upsert(.opds, "opds.example", p1, p2, now, now + 86400, 3, .fail_closed);
    try table.upsert(.custom, "metrics.example", p2, null, now, now + 86400, 1, .report_only);

    var buf: [sec.TlsPinTable.max_serialized_bytes]u8 = undefined;
    const blob = try table.serialize(&buf);

    var restored = try sec.TlsPinTable.deserialize(blob);
    try std.testing.expectEqual(@as(usize, 2), restored.count());
    const r = try restored.validatePeerSpki(.opds, "opds.example", p1, now + 10);
    try std.testing.expectEqual(@as(u32, 3), r.pin_epoch);

    // Single-bit corruption trips CRC-32.
    var bad_buf: [sec.TlsPinTable.max_serialized_bytes]u8 = undefined;
    @memcpy(bad_buf[0..blob.len], blob);
    bad_buf[12] ^= 0x02;
    try std.testing.expectError(error.CorruptData, sec.TlsPinTable.deserialize(bad_buf[0..blob.len]));
}

test "tls_pinning custom report_only increments violation counter while still rejecting mismatch" {
    var table = sec.TlsPinTable.init();
    const now: u64 = 1_760_000_000;
    try table.upsert(.custom, "custom.example", makeHash(0x41), null, now, now + 86400, 1, .report_only);

    try std.testing.expectError(
        error.PinMismatch,
        table.validatePeerSpki(.custom, "custom.example", makeHash(0x42), now + 5),
    );
    try std.testing.expectEqual(@as(u32, 1), table.report_only_violations);
    try std.testing.expectEqual(@as(u32, 1), table.reject_count);
    try std.testing.expect(table.remove(.custom, "CUSTOM.EXAMPLE"));
    try std.testing.expectEqual(@as(usize, 0), table.count());
}

test "device_identity rejects non-production-locked report when require_production_locked is true" {
    var ks = sec.KeyStore.init();
    var dev = sec.DeviceIdentity.init(@splat(0x7A));
    _ = try dev.provision(&ks, .secure, makeHash(0x61), 1, 202605, "RA8E-UNL-1");

    const challenge: sec.AttestationChallenge = .{ .nonce = makeHash(0x62) };
    const fw_hash = makeHash(0x63);
    const report = try dev.attest(&ks, .non_secure, challenge, fw_hash, 2, 0, 500);

    // Passes when production lock is not required, fails when required.
    try report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 2, false);
    try std.testing.expectError(
        error.NotProductionLocked,
        report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 2, true),
    );
}
