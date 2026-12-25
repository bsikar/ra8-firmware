//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_security.fwapp_verify`: Ed25519 + SHA-256
//! verification, domain separation against cross-type replay, key-ring
//! rotation/retirement, revocation lists, anti-rollback floors, adversarial
//! malformed-signature rejection, and `fw_os` structural verifier bindings.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const sec = @import("fw_os_security");
const fv = sec.fwapp_verify;

fn makeKeyPair(seed_byte: u8) Ed25519.KeyPair {
    const seed: [32]u8 = @splat(seed_byte);
    return Ed25519.KeyPair.generateDeterministic(seed) catch unreachable;
}

test "Ed25519 + SHA-256 verification and strict cross-domain replay rejection" {
    const kp1 = makeKeyPair(0x11);
    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp1.public_key.toBytes(), fv.DomainMask.all, 1);

    var rev = fv.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, &epochs);

    const hdr = "FWAPP_HDR_V1";
    const payload = "ARMV8M_CODE_AND_RODATA_PAYLOAD";
    const digest = fv.sha256Bytes(payload);

    // Valid .fwapp signature succeeds
    const fwapp_sig = try fv.signArtifact(.fwapp_bundle, 10, 2, hdr, digest, kp1);
    const receipt = try verifier.verifyFwapp(1, 10, 2, hdr, payload, fwapp_sig);
    try std.testing.expectEqual(fv.SigningDomain.fwapp_bundle, receipt.domain);
    try std.testing.expectEqual(@as(u32, 2), receipt.security_epoch);

    // Cross-type replay: presenting the exact .fwapp signature as ota_cpu0 MUST fail!
    try std.testing.expectError(
        error.SignatureInvalid,
        verifier.verifyOtaImage(.ota_cpu0, 1, 10, 2, hdr, digest, fwapp_sig),
    );

    // Valid ota_cpu0 signature cannot replay as ota_cpu1!
    const cpu0_sig = try fv.signArtifact(.ota_cpu0, 10, 2, hdr, digest, kp1);
    _ = try verifier.verifyOtaImage(.ota_cpu0, 1, 10, 2, hdr, digest, cpu0_sig);
    try std.testing.expectError(
        error.SignatureInvalid,
        verifier.verifyOtaImage(.ota_cpu1, 1, 10, 2, hdr, digest, cpu0_sig),
    );
}

test "key-ring rotation, revocation list, and anti-rollback epoch enforcement" {
    const kp1 = makeKeyPair(0x21);
    const kp2 = makeKeyPair(0x22);

    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp1.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    var rev = fv.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, &epochs);

    const hdr = "HDR";
    const payload = "PAYLOAD_V2";
    const digest = fv.sha256Bytes(payload);
    const sig1 = try fv.signArtifact(.fwapp_bundle, 1, 3, hdr, digest, kp1);

    // Verify epoch 3 and commit anti-rollback floor -> epoch 2 now rejected!
    const rcpt = try verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1);
    try verifier.commitVerifiedEpoch(rcpt);
    const old_sig = try fv.signArtifact(.fwapp_bundle, 1, 2, hdr, digest, kp1);
    try std.testing.expectError(error.RollbackVersion, verifier.verifyFwapp(1, 1, 2, hdr, payload, old_sig));

    // Rotate primary to key 2 keeping key 1 active for overlap
    try ring.rotatePrimary(2, kp2.public_key.toBytes(), fv.DomainMask.fwapp, 3, false);
    const sig2 = try fv.signArtifact(.fwapp_bundle, 2, 4, hdr, digest, kp2);
    _ = try verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1);
    _ = try verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2);

    // Retiring key 1 rejects sig1 with KeyRetired while key 2 stays valid
    try std.testing.expect(ring.retireKey(1));
    try std.testing.expectError(error.KeyRetired, verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1));
    _ = try verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2);

    // Revoking key 2 rejects sig2 with KeyRevoked
    try rev.revokeKey(2);
    try std.testing.expectError(error.KeyRevoked, verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2));

    // Revoking artifact digest rejects even a newly added active key 3
    const kp3 = makeKeyPair(0x23);
    try ring.addKey(3, kp3.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    const sig3 = try fv.signArtifact(.fwapp_bundle, 3, 5, hdr, digest, kp3);
    try rev.revokeDigest(digest);
    try std.testing.expectError(error.ArtifactRevoked, verifier.verifyFwapp(3, 3, 5, hdr, payload, sig3));
}

test "adversarial malformed signatures, bit-flips, and domain restrictions are rejected" {
    const kp = makeKeyPair(0x33);
    var ring = fv.KeyRing.init();
    // Key 7 is ONLY authorized for fwapp_bundle (NOT ota_cpu0)
    try ring.addKey(7, kp.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    var rev = fv.RevocationList.init();
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, null);

    const hdr = "ADV_HDR";
    const payload = "ADV_PAYLOAD";
    const digest = fv.sha256Bytes(payload);
    const valid_sig = try fv.signArtifact(.fwapp_bundle, 1, 1, hdr, digest, kp);

    // 1. All-zero signature -> MalformedSignature
    const zero_sig: [64]u8 = @splat(0);
    try std.testing.expectError(error.MalformedSignature, verifier.verifyFwapp(7, 1, 1, hdr, payload, zero_sig));

    // 2. All-0xFF non-canonical scalar/point signature -> SignatureInvalid
    const ff_sig: [64]u8 = @splat(0xFF);
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, payload, ff_sig));

    // 3. Single-bit flip in signature -> SignatureInvalid
    var flipped_sig = valid_sig;
    flipped_sig[31] ^= 0x01;
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, payload, flipped_sig));

    // 4. Single-bit flip in payload -> SignatureInvalid
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, "ADV_PAYLOAE", valid_sig));

    // 5. Unknown key ID -> UnknownKey
    try std.testing.expectError(error.UnknownKey, verifier.verifyFwapp(99, 1, 1, hdr, payload, valid_sig));

    // 6. Key restricted to fwapp cannot sign ota_cpu0 -> DomainNotAllowed
    const ota_sig = try fv.signArtifact(.ota_cpu0, 1, 1, hdr, digest, kp);
    try std.testing.expectError(error.DomainNotAllowed, verifier.verifyOtaImage(.ota_cpu0, 7, 1, 1, hdr, digest, ota_sig));
}

test "FwappVerifierBinding and OtaVerifierBinding adapt cleanly to fw_os vtables" {
    const ExternalFwappVerifier = struct {
        ptr: *anyopaque,
        verify: *const fn (*anyopaque, []const u8, []const u8, *const [64]u8) bool,
    };
    const ExternalOtaHeader = struct {
        version: sec.SemVer = .{},
        security_epoch: u32 = 1,
        image_size: u32 = 0,
        expected_sha256: [32]u8 = @splat(0),
        signature: [64]u8 = @splat(0),
    };
    const ExternalOtaVerifier = struct {
        ptr: *anyopaque,
        verify: *const fn (*anyopaque, *const [32]u8, *const [64]u8, *const ExternalOtaHeader) bool,
    };

    const kp = makeKeyPair(0x55);
    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp.public_key.toBytes(), fv.DomainMask.all, 1);
    var rev = fv.RevocationList.init();
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, null);

    // Test fw_os.fwapp.SignatureVerifier binding
    const hdr = "FWAPP_168B_HDR";
    const pay = "CODE_BYTES";
    const fwapp_sig = try fv.signArtifact(.fwapp_bundle, 1, 2, hdr, fv.sha256Bytes(pay), kp);
    const fb: fv.FwappVerifierBinding = .{ .verifier = &verifier, .key_id = 1, .version = 1, .security_epoch = 2 };
    const ext_fw = fb.bind(ExternalFwappVerifier);
    try std.testing.expect(ext_fw.verify(ext_fw.ptr, hdr, pay, &fwapp_sig));
    try std.testing.expect(!ext_fw.verify(ext_fw.ptr, hdr, "BAD_BYTES!", &fwapp_sig));

    // Test fw_os.OtaSignatureVerifier binding
    const ota_hdr: ExternalOtaHeader = .{
        .version = .{ .major = 2, .minor = 1, .patch = 3 },
        .security_epoch = 4,
        .image_size = 131_072,
    };
    const ota_digest = fv.sha256Bytes("OTA_IMAGE_PAYLOAD");
    var ota_hdr_bytes: [12]u8 = undefined;
    std.mem.writeInt(u32, ota_hdr_bytes[0..4], ota_hdr.version.toPackedU32(), .little);
    std.mem.writeInt(u32, ota_hdr_bytes[4..8], ota_hdr.security_epoch, .little);
    std.mem.writeInt(u32, ota_hdr_bytes[8..12], ota_hdr.image_size, .little);
    const ota_sig = try fv.signArtifact(.ota_cpu0, ota_hdr.version.toPackedU32(), 4, &ota_hdr_bytes, ota_digest, kp);

    const ob: fv.OtaVerifierBinding = .{ .verifier = &verifier, .domain = .ota_cpu0, .key_id = 1 };
    const ext_ota = ob.bind(ExternalOtaVerifier);
    try std.testing.expect(ext_ota.verify(ext_ota.ptr, &ota_digest, &ota_sig, &ota_hdr));
}
