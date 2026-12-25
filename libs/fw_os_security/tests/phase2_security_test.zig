//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Phase 2 tests for `fw_os_security`: XChaCha20-Poly1305 encrypted credential
//! store (AEAD tamper refusal, monotonic nonces, NVM serialization, secure
//! scrubbing) and SHA-256 hash-chained security audit log (ring wraparound and
//! tamper detection).

const std = @import("std");
const sec = @import("fw_os_security");

const DeterministicRng = struct {
    state: u64 = 0xA5A5_1234_5678_9ABC,
    fail: bool = false,

    fn fill(ctx: *anyopaque, dst: []u8) bool {
        const self: *DeterministicRng = @ptrCast(@alignCast(ctx));
        if (self.fail) return false;
        for (dst) |*b| {
            // SplitMix64 step for deterministic host test salt generation.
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

fn setupAeadKey(ks: *sec.KeyStore, domain: sec.SecurityDomain, seed_byte: u8) !sec.KeyHandle {
    var raw: [32]u8 = @splat(seed_byte);
    for (&raw, 0..) |*b, i| b.* ^= @truncate(i * 13);
    return ks.importKey(
        .secure,
        domain,
        sec.KeyPurpose.aead,
        false,
        &raw,
    );
}

test "encrypted_store round-trips Wi-Fi PSK, KOSync token, and OPDS credentials via NSC key handle" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x42);
    var rng = DeterministicRng{};

    var store = sec.EncryptedSecretStore.init();
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:home", "S3cur3-WiFi-Passphrase!");
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "kosync:token", "kosync_bearer_9f8e7d6c5b4a");
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "opds:calibre", "reader:opds-secret-token-77");

    try std.testing.expectEqual(@as(usize, 3), store.count());
    try std.testing.expect(store.contains("wifi:home"));
    try std.testing.expect(!store.contains("wifi:missing"));

    // Verify plaintext does not appear anywhere in the encrypted slots.
    for (store.entries) |e| {
        if (!e.occupied) continue;
        try std.testing.expect(std.mem.indexOf(u8, &e.ciphertext, "S3cur3-WiFi") == null);
        try std.testing.expect(std.mem.indexOf(u8, &e.ciphertext, "kosync_bearer") == null);
    }

    var out: [sec.encrypted_store.max_secret_len]u8 = undefined;
    try std.testing.expectEqualStrings(
        "S3cur3-WiFi-Passphrase!",
        try store.get(&ks, .non_secure, key_handle, "wifi:home", &out),
    );
    try std.testing.expectEqualStrings(
        "kosync_bearer_9f8e7d6c5b4a",
        try store.get(&ks, .non_secure, key_handle, "kosync:token", &out),
    );
    try std.testing.expectEqualStrings(
        "reader:opds-secret-token-77",
        try store.get(&ks, .non_secure, key_handle, "opds:calibre", &out),
    );

    // Secure-only AEAD key must block Non-Secure callers.
    const secure_only = try setupAeadKey(&ks, .secure_only, 0x99);
    try std.testing.expectError(
        error.AccessDenied,
        store.put(&ks, .non_secure, secure_only, 1, rng.source(), "secure:only", "nope"),
    );
}

test "encrypted_store rejects flipped bits in ciphertext, tag, nonce, and AAD fields with zeroed output" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x51);
    var rng = DeterministicRng{};

    var base = sec.EncryptedSecretStore.init();
    try base.put(&ks, .non_secure, key_handle, 7, rng.source(), "wifi:corp", "TopSecretCorporatePSK_2026");

    var out: [sec.encrypted_store.max_secret_len]u8 = @splat(0xEE);

    // 1. Flip 1 bit in ciphertext.
    {
        var s = base;
        s.entries[0].ciphertext[3] ^= 0x01;
        @memset(&out, 0xCC);
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
        try std.testing.expectEqual(@as(u32, 1), s.auth_failures);
        for (out[0.."TopSecretCorporatePSK_2026".len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 2. Flip 1 bit in Poly1305 tag.
    {
        var s = base;
        s.entries[0].tag[15] ^= 0x80;
        @memset(&out, 0xCC);
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
        for (out[0.."TopSecretCorporatePSK_2026".len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 3. Flip 1 bit in 24-byte nonce.
    {
        var s = base;
        s.entries[0].nonce[12] ^= 0x10;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 4. Tamper AAD: key_epoch modified.
    {
        var s = base;
        s.entries[0].key_epoch = 8;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 5. Tamper AAD: entry transplanted to a different slot index.
    {
        var s = base;
        s.entries[1] = s.entries[0];
        s.entries[1].slot_index = 1;
        s.entries[0].zeroize();
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 6. Tamper AAD: entry renamed in place.
    {
        var s = base;
        s.entries[0].name[0] = 'x';
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "xifi:corp", &out),
        );
    }

    // 7. Wrong key handle & revoked key handle.
    {
        const wrong_key = try setupAeadKey(&ks, .nsc_callable, 0x77);
        var s = base;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, wrong_key, "wifi:corp", &out),
        );
        try ks.revoke(.secure, key_handle);
        try std.testing.expectError(
            error.AccessDenied,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }
}

test "encrypted_store enforces strict nonce monotonicity, NVM CRC, rollback refusal, and secure zeroize" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x63);
    var rng = DeterministicRng{};

    var store = sec.EncryptedSecretStore.init();
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:main", "pass-v1");
    const n1 = store.entries[0].nonce;
    const c1 = std.mem.readInt(u64, n1[0..8], .little);

    // Overwrite same credential name: nonce counter strictly increments and salt changes.
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:main", "pass-v2-rotated");
    const n2 = store.entries[0].nonce;
    const c2 = std.mem.readInt(u64, n2[0..8], .little);
    try std.testing.expectEqual(@as(u64, 1), c1);
    try std.testing.expectEqual(@as(u64, 2), c2);
    try std.testing.expect(!std.mem.eql(u8, &n1, &n2));

    // Serialize snapshot at nonce_counter = 2.
    var snap_v2: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    const bytes_v2 = try store.serialize(&snap_v2);

    // Advance store to nonce_counter = 3.
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "opds:key", "opds-v3");
    var snap_v3: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    const bytes_v3 = try store.serialize(&snap_v3);

    // Reloading v3 into a fresh store succeeds.
    var restored = sec.EncryptedSecretStore.init();
    try restored.deserializeMonotonic(bytes_v3);
    try std.testing.expectEqual(@as(u64, 3), restored.nonce_counter);
    var out: [sec.encrypted_store.max_secret_len]u8 = undefined;
    try std.testing.expectEqualStrings(
        "pass-v2-rotated",
        try restored.get(&ks, .non_secure, key_handle, "wifi:main", &out),
    );
    try std.testing.expectEqualStrings(
        "opds-v3",
        try restored.get(&ks, .non_secure, key_handle, "opds:key", &out),
    );

    // Replaying older v2 snapshot into restored store (at nonce_counter=3) is refused.
    try std.testing.expectError(error.RollbackAttempt, restored.deserializeMonotonic(bytes_v2));

    // Flipping a bit in serialized blob trips CRC-32 check.
    var corrupt_buf: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    @memcpy(corrupt_buf[0..bytes_v3.len], bytes_v3);
    corrupt_buf[20] ^= 0x04;
    var fresh = sec.EncryptedSecretStore.init();
    try std.testing.expectError(error.CorruptData, fresh.deserializeMonotonic(corrupt_buf[0..bytes_v3.len]));

    // Entropy failure prevents weak-nonce encryption.
    rng.fail = true;
    try std.testing.expectError(
        error.EntropyFailed,
        restored.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:bad", "secret"),
    );

    // Delete & zeroizeAll scrub all sensitive slot buffers.
    try std.testing.expect(restored.delete("wifi:main"));
    try std.testing.expect(!restored.delete("wifi:main"));
    for (restored.entries[0].ciphertext) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].nonce) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].tag) |b| try std.testing.expectEqual(@as(u8, 0), b);

    restored.zeroizeAll();
    try std.testing.expectEqual(@as(usize, 0), restored.count());
    for (restored.entries) |e| {
        try std.testing.expect(!e.occupied);
        for (e.ciphertext) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "audit_log records security lifecycle events and passes verifyChain" {
    var log = sec.SecurityAuditLog.init();
    try std.testing.expect(log.verifyChain().valid);
    try std.testing.expectEqual(@as(usize, 0), log.len());

    _ = log.append(100, .boot_verified, .info, 0, 1);
    _ = log.append(250, .fwapp_rejected, .warning, 0x42, 0x03);
    _ = log.append(400, .anti_rollback_trip, .critical, 0x01, 0x09);
    _ = log.append(550, .ota_committed, .info, 0x02, 0x00);
    _ = log.append(700, .ota_rolled_back, .warning, 0x02, 0x04);
    _ = log.append(850, .key_revoked, .warning, 0x11, 0x01);
    _ = log.append(950, .secret_tamper_detected, .critical, 0x05, 0x01);
    _ = log.append(1100, .factory_reset, .critical, 0x00, 0x00);

    try std.testing.expectEqual(@as(usize, 8), log.len());
    try std.testing.expectEqual(@as(u64, 8), log.totalLogged());

    const res = log.verifyChain();
    try std.testing.expect(res.valid);
    try std.testing.expectEqual(@as(usize, 8), res.entries_checked);
    try std.testing.expectEqual(@as(?u32, null), res.first_bad_seq);

    // copyRecent returns entries newest-first.
    var recent: [3]sec.AuditEntry = undefined;
    const n = log.copyRecent(&recent);
    try std.testing.expectEqual(@as(usize, 3), n);
    try std.testing.expectEqual(@as(u32, 8), recent[0].seq);
    try std.testing.expectEqual(sec.AuditEventKind.factory_reset, recent[0].kind);
    try std.testing.expectEqual(@as(u32, 7), recent[1].seq);
    try std.testing.expectEqual(@as(u32, 6), recent[2].seq);
}

test "audit_log preserves SHA-256 chain continuity across ring wraparound" {
    var log = sec.SecurityAuditLog.init();
    const total: usize = 100;
    for (0..total) |i| {
        const kind: sec.AuditEventKind = switch (i % 4) {
            0 => .boot_verified,
            1 => .fwapp_verified,
            2 => .ota_staged,
            else => .key_imported,
        };
        _ = log.append(@as(u64, i) * 10, kind, .info, @intCast(i), @intCast(i * 3));
    }

    try std.testing.expectEqual(@as(usize, 64), log.len());
    try std.testing.expectEqual(@as(u64, 36), log.dropped_entries);
    try std.testing.expectEqual(@as(u64, 100), log.totalLogged());

    // Oldest retained entry is seq 37, newest is seq 100.
    try std.testing.expectEqual(@as(u32, 37), log.get(0).?.seq);
    try std.testing.expectEqual(@as(u32, 100), log.get(63).?.seq);

    const res = log.verifyChain();
    try std.testing.expect(res.valid);
    try std.testing.expectEqual(@as(usize, 64), res.entries_checked);
    try std.testing.expectEqual(@as(?u32, null), res.first_bad_seq);
}

test "audit_log detects tampering in payload, link hash, sequence, and tail anchor" {
    var base = sec.AuditLog(8).init();
    for (0..12) |i| {
        _ = base.append(@as(u64, i + 1) * 50, .fwapp_rejected, .warning, @intCast(i), 0x10);
    }
    // Retained sequences: 5..12.
    try std.testing.expect(base.verifyChain().valid);

    // 1. Tamper payload field in middle entry (seq 8 -> retained index 3).
    {
        var log = base;
        const idx = (log.head + 3) % 8;
        log.ring[idx].detail_code ^= 0x01;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 8), v.first_bad_seq);
    }

    // 2. Tamper prev_hash in entry seq 9 (retained index 4).
    {
        var log = base;
        const idx = (log.head + 4) % 8;
        log.ring[idx].prev_hash[0] ^= 0xFF;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 9), v.first_bad_seq);
    }

    // 3. Re-hash a tampered middle entry (seq 7) without updating successor (seq 8):
    // chain break is caught at seq 8.
    {
        var log = base;
        const idx = (log.head + 2) % 8;
        log.ring[idx].severity = .info;
        log.ring[idx].entry_hash = sec.audit_log.computeEntryHash(&log.ring[idx]);
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 8), v.first_bad_seq);
    }

    // 4. Tamper tail anchor `last_hash`.
    {
        var log = base;
        log.last_hash[31] ^= 0x01;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 12), v.first_bad_seq);
    }

    // 5. Tamper oldest retained entry's sequence number (seq 5 -> 4).
    {
        var log = base;
        log.ring[log.head].seq = 4;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 4), v.first_bad_seq);
    }
}

test "encrypted_store enforces capacity, name, secret length, and output buffer bounds" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x22);
    var rng = DeterministicRng{};
    var store = sec.EncryptedSecretStore.init();

    // Invalid name (empty or > max_name_len).
    try std.testing.expectError(
        error.InvalidName,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "", "v"),
    );
    var long_name: [sec.encrypted_store.max_name_len + 1]u8 = @splat('a');
    try std.testing.expectError(
        error.InvalidName,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), &long_name, "v"),
    );

    // Oversized secret.
    var big_secret: [sec.encrypted_store.max_secret_len + 1]u8 = @splat('z');
    try std.testing.expectError(
        error.SecretTooLarge,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "big", &big_secret),
    );

    // Fill all slots then verify StoreFull.
    var name_buf: [16]u8 = undefined;
    for (0..sec.encrypted_store.max_secret_entries) |i| {
        const name = std.fmt.bufPrint(&name_buf, "cred:{d}", .{i}) catch unreachable;
        try store.put(&ks, .non_secure, key_handle, 1, rng.source(), name, "secret-value");
    }
    try std.testing.expectError(
        error.StoreFull,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "cred:overflow", "x"),
    );

    // Output buffer too small and missing entry lookup.
    var tiny: [4]u8 = undefined;
    try std.testing.expectError(
        error.BufferTooSmall,
        store.get(&ks, .non_secure, key_handle, "cred:0", &tiny),
    );
    try std.testing.expectError(
        error.NotFound,
        store.get(&ks, .non_secure, key_handle, "cred:absent", &tiny),
    );
}

test "audit_log detects empty-log tail hash corruption and genesis prev_hash tamper" {
    var empty = sec.SecurityAuditLog.init();
    empty.last_hash[0] = 0xAA;
    const ev = empty.verifyChain();
    try std.testing.expect(!ev.valid);
    try std.testing.expectEqual(@as(usize, 0), ev.entries_checked);
    try std.testing.expectEqual(@as(?u32, 0), ev.first_bad_seq);

    var one = sec.SecurityAuditLog.init();
    _ = one.append(10, .boot_verified, .info, 0, 0);
    one.ring[0].prev_hash[3] ^= 0x01;
    one.ring[0].entry_hash = sec.audit_log.computeEntryHash(&one.ring[0]);
    one.last_hash = one.ring[0].entry_hash;
    const ov = one.verifyChain();
    try std.testing.expect(!ov.valid);
    try std.testing.expectEqual(@as(?u32, 1), ov.first_bad_seq);
}
