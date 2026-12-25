//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Phase 4 tests for `fw_os_security`: Ed25519-signed OTA firmware manifest +
//! streaming SHA-256 verification + fail-closed downgrade/board-ID guards,
//! and XChaCha20-Poly1305 authenticated backup envelope framing.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;
const sec = @import("fw_os_security");

const DeterministicRng = struct {
    state: u64 = 0xCAFE_BABE_1122_3344,
    fail: bool = false,

    fn fill(ctx: *anyopaque, dst: []u8) bool {
        const self: *DeterministicRng = @ptrCast(@alignCast(ctx));
        if (self.fail) return false;
        for (dst) |*b| {
            self.state +%= 0x9E37_79B9_7F4A_7C15;
            var z = self.state;
            z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
            z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
            b.* = @truncate(z ^ (z >> 31));
        }
        return true;
    }

    fn source(self: *DeterministicRng) sec.EntropySource {
        return .{ .ptr = self, .fill = fill };
    }
};

fn makeSeed(seed_byte: u8) [32]u8 {
    var out: [32]u8 = undefined;
    for (&out, 0..) |*b, i| b.* = seed_byte ^ @as(u8, @truncate((i * 29) + 7));
    return out;
}

fn hashBytes(data: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    Sha256.hash(data, &out, .{});
    return out;
}

test "ota_verify streams multi-chunk firmware image, validates Ed25519 manifest, and advances epoch only on match" {
    const signer_seed = makeSeed(0x41);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(101, kp.public_key.toBytes(), sec.DomainMask.all_ota, 1);
    const rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 4);

    // Deterministic synthetic 1024-byte firmware payload streamed across uneven chunks.
    var firmware: [1024]u8 = undefined;
    for (&firmware, 0..) |*b, i| b.* = @truncate((i * 17) ^ 0x5A);

    var manifest: sec.OtaFirmwareManifest = .{
        .target = .cpu0_m85,
        .board_id = 0x5241_3850,
        .min_hardware_rev = 1,
        .max_hardware_rev = 5,
        .version = .{ .major = 1, .minor = 4, .patch = 0 },
        .security_epoch = 5,
        .image_size = firmware.len,
        .image_sha256 = hashBytes(&firmware),
    };
    try manifest.sign(signer_seed, 101);

    // Wire round-trip of the 136-byte signed manifest.
    var wire: [sec.OtaFirmwareManifest.wire_bytes]u8 = undefined;
    const raw = try manifest.serialize(&wire);
    const parsed = try sec.OtaFirmwareManifest.deserialize(raw);

    const policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0x5241_3850,
        .hardware_rev = 3,
        .current_version = .{ .major = 1, .minor = 3, .patch = 9 },
    };

    var stream = try sec.OtaStreamVerifier.begin(parsed, policy, &ring, &rev, &epochs);
    try stream.update(firmware[0..137]);
    try stream.update(firmware[137..512]);
    try stream.update(firmware[512..999]);
    try stream.update(firmware[999..1024]);

    const receipt = try stream.finishAndAdvanceEpoch(&epochs);
    try std.testing.expectEqual(sec.OtaImageTarget.cpu0_m85, receipt.target);
    try std.testing.expectEqual(@as(u32, 5), receipt.security_epoch);
    try std.testing.expectEqual(@as(u32, 1024), receipt.image_size);
    try std.testing.expectEqual(@as(u32, 5), try epochs.get(sec.EpochSlot.ota_cpu0_floor));

    // Double-finalize or post-finalize update rejected.
    try std.testing.expectError(error.AlreadyFinalized, stream.finish());
    try std.testing.expectError(error.AlreadyFinalized, stream.update("x"));
}

test "ota_verify enforces fail-closed board-ID, hardware-rev, SemVer downgrade, and epoch anti-rollback guards" {
    const signer_seed = makeSeed(0x52);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(201, kp.public_key.toBytes(), sec.DomainMask.all_ota, 2);
    const rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 10);

    const img = "RA8P1_FIRMWARE_IMAGE_PAYLOAD";
    const base_policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0xAA01,
        .hardware_rev = 3,
        .current_version = .{ .major = 2, .minor = 1, .patch = 0 },
        .max_image_bytes = 64,
    };

    // 1. Board ID mismatch.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA02,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.BoardIdMismatch,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 2. Hardware revision out of range.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .min_hardware_rev = 4,
            .max_hardware_rev = 6,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.HardwareRevMismatch,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 3. SemVer downgrade (strictly older and equal when allow_same_version=false).
    {
        var m_old: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 0, .patch = 9 },
            .security_epoch = 11,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m_old.sign(signer_seed, 201);
        try std.testing.expectError(
            error.VersionDowngrade,
            sec.OtaStreamVerifier.begin(m_old, base_policy, &ring, &rev, &epochs),
        );

        var m_same = m_old;
        m_same.version = base_policy.current_version;
        try m_same.sign(signer_seed, 201);
        try std.testing.expectError(
            error.VersionDowngrade,
            sec.OtaStreamVerifier.begin(m_same, base_policy, &ring, &rev, &epochs),
        );
    }

    // 4. Anti-rollback security epoch regression.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 9,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.EpochRollback,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 5. Image size exceeds partition ceiling.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = 65,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.ImageTooLarge,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }
}

test "ota_verify rejects tampered stream, truncated stream, overflow, cross-core replay, and revoked key/digest" {
    const signer_seed = makeSeed(0x63);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(301, kp.public_key.toBytes(), sec.DomainMask.ota_cpu0, 1);
    var rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 1);

    const img = "CLEAN_CPU0_FIRMWARE_BYTES_0123456789";
    var m: sec.OtaFirmwareManifest = .{
        .target = .cpu0_m85,
        .board_id = 0xBB01,
        .version = .{ .major = 1, .minor = 1, .patch = 0 },
        .security_epoch = 2,
        .image_size = img.len,
        .image_sha256 = hashBytes(img),
    };
    try m.sign(signer_seed, 301);

    const policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0xBB01,
        .hardware_rev = 1,
        .current_version = .{ .major = 1, .minor = 0, .patch = 0 },
    };

    // 1. Single-bit flip in streamed firmware fails digest check and does NOT advance epoch.
    {
        var bad_img = img.*;
        bad_img[10] ^= 0x01;
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(&bad_img);
        try std.testing.expectError(error.DigestMismatch, stream.finishAndAdvanceEpoch(&epochs));
        try std.testing.expectEqual(@as(u32, 1), try epochs.get(sec.EpochSlot.ota_cpu0_floor));
    }

    // 2. Truncated stream fails with SizeMismatch.
    {
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(img[0 .. img.len - 1]);
        try std.testing.expectError(error.SizeMismatch, stream.finish());
    }

    // 3. Overflowing stream fails immediately in update().
    {
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(img);
        try std.testing.expectError(error.ImageOverflow, stream.update("X"));
    }

    // 4. Cross-core target replay (CPU0 manifest retagged as CPU1) fails domain/signature check.
    {
        var m_cpu1 = m;
        m_cpu1.target = .cpu1_m33;
        try std.testing.expectError(
            error.DomainNotAllowed,
            sec.OtaStreamVerifier.begin(m_cpu1, policy, &ring, &rev, &epochs),
        );
    }

    // 5. Revoked artifact digest or revoked key is refused.
    {
        try rev.revokeDigest(m.image_sha256);
        try std.testing.expectError(
            error.ArtifactRevoked,
            sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs),
        );
        try rev.revokeKey(301);
        try std.testing.expectError(
            error.KeyRevoked,
            sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs),
        );
    }
}

test "ota_verify manifest deserialization rejects CRC corruption and bad magic" {
    const signer_seed = makeSeed(0x74);
    var m: sec.OtaFirmwareManifest = .{
        .board_id = 0xCC01,
        .version = .{ .major = 1, .minor = 0, .patch = 1 },
        .security_epoch = 1,
        .image_size = 16,
        .image_sha256 = hashBytes("0123456789ABCDEF"),
    };
    try m.sign(signer_seed, 401);

    var wire: [sec.OtaFirmwareManifest.wire_bytes]u8 = undefined;
    _ = try m.serialize(&wire);

    var bad_crc = wire;
    bad_crc[40] ^= 0x04;
    try std.testing.expectError(error.CorruptData, sec.OtaFirmwareManifest.deserialize(&bad_crc));

    var bad_magic = wire;
    bad_magic[0] = 'X';
    try std.testing.expectError(error.CorruptData, sec.OtaFirmwareManifest.deserialize(&bad_magic));
}

test "sealed_backup seals and unseals FBK1 backup payload via non-exportable TrustZone KeyStore handle" {
    var ks = sec.KeyStore.init();
    const raw_key = makeSeed(0x91);
    const key_handle = try ks.importKey(.secure, .nsc_callable, sec.KeyPurpose.aead, false, &raw_key);
    var rng = DeterministicRng{};

    const backup_payload = "FBK1\x01\x00bookmarks=42;highlights=19;eq=warm-hd600;prefs=dark";
    const dev_prefix: [8]u8 = .{ 0xDE, 0xAD, 0xBE, 0xEF, 0x12, 0x34, 0x56, 0x78 };

    var env_buf: [256]u8 = undefined;
    const envelope = try sec.sealed_backup.sealWithKeyStore(
        &ks,
        .non_secure,
        key_handle,
        rng.source(),
        .{
            .flags = sec.EnvelopeFlags.device_bound,
            .backup_epoch = 12,
            .created_unix_s = 1_760_000_500,
            .device_id_prefix = dev_prefix,
            .context_label = "FBK1-USER-BACKUP",
        },
        backup_payload,
        &env_buf,
    );
    try std.testing.expectEqual(sec.sealed_backup.sealedSize(backup_payload.len), envelope.len);

    // Plaintext must not appear in the sealed envelope.
    try std.testing.expect(std.mem.indexOf(u8, envelope, "bookmarks=42") == null);

    // Header inspection works without decrypting.
    const hdr = try sec.sealed_backup.inspectHeader(envelope);
    try std.testing.expectEqual(@as(u32, 12), hdr.backup_epoch);
    try std.testing.expectEqual(@as(u64, 1_760_000_500), hdr.created_unix_s);
    try std.testing.expectEqual(@as(u32, backup_payload.len), hdr.payload_len);

    var pt_buf: [128]u8 = undefined;
    const res = try sec.sealed_backup.unsealWithKeyStore(
        &ks,
        .non_secure,
        key_handle,
        .{
            .min_backup_epoch = 12,
            .expected_device_id_prefix = dev_prefix,
            .context_label = "FBK1-USER-BACKUP",
        },
        envelope,
        &pt_buf,
    );
    try std.testing.expectEqualStrings(backup_payload, res.plaintext);
    try std.testing.expectEqual(@as(u32, 12), res.header.backup_epoch);
}

test "sealed_backup rejects tampered header AAD, ciphertext, tag, nonce, and wrong context with zeroed output" {
    var ks = sec.KeyStore.init();
    const key_handle = try ks.importKey(.secure, .nsc_callable, sec.KeyPurpose.aead, false, &makeSeed(0xA2));
    var rng = DeterministicRng{};

    const payload = "SENSITIVE_READING_HISTORY_AND_NOTES_2026";
    const dev_prefix: [8]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8 };

    var orig_buf: [256]u8 = undefined;
    const orig = try sec.sealed_backup.sealWithKeyStore(
        &ks,
        .non_secure,
        key_handle,
        rng.source(),
        .{
            .flags = sec.EnvelopeFlags.compressed | sec.EnvelopeFlags.device_bound,
            .backup_epoch = 7,
            .created_unix_s = 1_760_100_000,
            .device_id_prefix = dev_prefix,
            .context_label = "SD-EXPORT",
        },
        payload,
        &orig_buf,
    );

    const policy: sec.UnsealPolicy = .{
        .min_backup_epoch = 7,
        .expected_device_id_prefix = dev_prefix,
        .context_label = "SD-EXPORT",
    };

    var out: [128]u8 = undefined;

    // 1. Flip 1 bit in header flags (AAD tamper).
    {
        var copy: [256]u8 = undefined;
        @memcpy(copy[0..orig.len], orig);
        copy[7] ^= 0x01;
        @memset(&out, 0xEE);
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, policy, copy[0..orig.len], &out),
        );
        for (out[0..payload.len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 2. Flip 1 bit in header created_unix_s (AAD tamper).
    {
        var copy: [256]u8 = undefined;
        @memcpy(copy[0..orig.len], orig);
        copy[18] ^= 0x80;
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, policy, copy[0..orig.len], &out),
        );
    }

    // 3. Flip 1 bit in ciphertext.
    {
        var copy: [256]u8 = undefined;
        @memcpy(copy[0..orig.len], orig);
        copy[sec.sealed_backup.header_bytes + 4] ^= 0x02;
        @memset(&out, 0xAA);
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, policy, copy[0..orig.len], &out),
        );
        for (out[0..payload.len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 4. Flip 1 bit in Poly1305 tag.
    {
        var copy: [256]u8 = undefined;
        @memcpy(copy[0..orig.len], orig);
        copy[orig.len - 1] ^= 0x40;
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, policy, copy[0..orig.len], &out),
        );
    }

    // 5. Flip 1 bit in nonce.
    {
        var copy: [256]u8 = undefined;
        @memcpy(copy[0..orig.len], orig);
        copy[45] ^= 0x08;
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, policy, copy[0..orig.len], &out),
        );
    }

    // 6. Wrong context_label (AAD mismatch).
    {
        var wrong_ctx = policy;
        wrong_ctx.context_label = "CLOUD-EXPORT";
        try std.testing.expectError(
            error.AuthenticationFailed,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, wrong_ctx, orig, &out),
        );
    }

    // 7. Policy guards: epoch rollback and device mismatch.
    {
        var higher_epoch = policy;
        higher_epoch.min_backup_epoch = 8;
        try std.testing.expectError(
            error.EpochRollback,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, higher_epoch, orig, &out),
        );

        var other_dev = policy;
        other_dev.expected_device_id_prefix = .{ 9, 9, 9, 9, 9, 9, 9, 9 };
        try std.testing.expectError(
            error.DeviceMismatch,
            sec.sealed_backup.unsealWithKeyStore(&ks, .non_secure, key_handle, other_dev, orig, &out),
        );
    }
}

test "sealed_backup raw-key portable backup round-trip and wrong-key refusal" {
    const key_a = makeSeed(0xB1);
    const key_b = makeSeed(0xB2);
    var rng = DeterministicRng{};

    const payload = "PORTABLE_ENCRYPTED_USER_BACKUP_ARCHIVE";
    var env_buf: [256]u8 = undefined;
    const env = try sec.sealed_backup.sealWithRawKey(
        key_a,
        rng.source(),
        .{ .backup_epoch = 3, .created_unix_s = 1_760_200_000 },
        payload,
        &env_buf,
    );

    var out: [128]u8 = undefined;
    const res = try sec.sealed_backup.unsealWithRawKey(key_a, .{ .min_backup_epoch = 3 }, env, &out);
    try std.testing.expectEqualStrings(payload, res.plaintext);

    @memset(&out, 0xFF);
    try std.testing.expectError(
        error.AuthenticationFailed,
        sec.sealed_backup.unsealWithRawKey(key_b, .{ .min_backup_epoch = 3 }, env, &out),
    );
    for (out[0..payload.len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "sealed_backup handles empty payload, entropy failure, and truncated envelope cleanly" {
    var rng = DeterministicRng{};
    const key = makeSeed(0xC3);

    var env_buf: [128]u8 = undefined;
    const env = try sec.sealed_backup.sealWithRawKey(key, rng.source(), .{}, "", &env_buf);
    try std.testing.expectEqual(sec.sealed_backup.overhead_bytes, env.len);

    var out: [16]u8 = undefined;
    const res = try sec.sealed_backup.unsealWithRawKey(key, .{}, env, &out);
    try std.testing.expectEqual(@as(usize, 0), res.plaintext.len);

    // Truncated envelope rejected.
    try std.testing.expectError(
        error.CorruptEnvelope,
        sec.sealed_backup.unsealWithRawKey(key, .{}, env[0 .. env.len - 1], &out),
    );

    // Entropy failure refuses sealing.
    rng.fail = true;
    try std.testing.expectError(
        error.EntropyFailed,
        sec.sealed_backup.sealWithRawKey(key, rng.source(), .{}, "abc", &env_buf),
    );
}
