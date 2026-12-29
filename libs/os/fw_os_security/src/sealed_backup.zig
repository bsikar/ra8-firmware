//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap authenticated XChaCha20-Poly1305 AEAD envelope framing for
//! encrypted user backups (e.g. `fw_os_sync` `'FBK1'` backup bundles,
//! `RA8FW-1977`).
//!
//! Security invariants:
//! - Every byte of the 60-byte envelope header (`magic`, `format_version`,
//!   `key_slot`, `flags`, `key_generation`, `backup_epoch`, `created_unix_s`,
//!   `device_id_prefix`, `payload_len`, `nonce`) plus an optional caller
//!   `context_label` is bound into Poly1305 AAD.
//! - 24-byte XChaCha20 nonces combine `backup_epoch` `[0..4]`, `created_unix_s`
//!   `[4..12]`, and 12 bytes of fresh CSPRNG salt `[12..24]` via `EntropySource`.
//! - `sealWithKeyStore` / `unsealWithKeyStore` operate through opaque TrustZone
//!   `KeyHandle`s (`KeyPurpose.aead`) without ever exporting raw key material.
//! - Every failed authentication scrubs `plaintext_out` with `std.crypto.secureZero`.

const std = @import("std");
const XChaCha20Poly1305 = std.crypto.aead.chacha_poly.XChaCha20Poly1305;
const keystore = @import("keystore.zig");
const encrypted_store = @import("encrypted_store.zig");

pub const envelope_magic: [4]u8 = .{ 'R', 'A', '8', 'B' };
pub const envelope_version: u16 = 1;
pub const header_bytes: usize = 60;
pub const tag_bytes: usize = XChaCha20Poly1305.tag_length;
pub const overhead_bytes: usize = header_bytes + tag_bytes; // 76 bytes
pub const max_context_label_len: usize = 32;

pub const EnvelopeFlags = struct {
    pub const none: u8 = 0;
    pub const compressed: u8 = 1 << 0;
    pub const device_bound: u8 = 1 << 1;
};

pub const SealedBackupError = error{
    BufferTooSmall,
    InvalidContext,
    EntropyFailed,
    CorruptEnvelope,
    DeviceMismatch,
    EpochRollback,
    AccessDenied,
    AuthenticationFailed,
};

/// Unencrypted but Poly1305-authenticated envelope metadata header.
pub const BackupEnvelopeHeader = struct {
    format_version: u16 = envelope_version,
    key_slot: u8 = 0,
    flags: u8 = EnvelopeFlags.none,
    key_generation: u16 = 0,
    backup_epoch: u32 = 0,
    created_unix_s: u64 = 0,
    device_id_prefix: [8]u8 = @splat(0),
    payload_len: u32 = 0,
    nonce: [XChaCha20Poly1305.nonce_length]u8 = @splat(0),
};

/// Parameters supplied when sealing a backup payload.
pub const SealOptions = struct {
    flags: u8 = EnvelopeFlags.none,
    backup_epoch: u32 = 1,
    created_unix_s: u64 = 0,
    device_id_prefix: [8]u8 = @splat(0),
    context_label: []const u8 = "RA8-BACKUP-V1",
};

/// Verification policy enforced when unsealing a backup envelope.
pub const UnsealPolicy = struct {
    min_backup_epoch: u32 = 0,
    expected_device_id_prefix: ?[8]u8 = null,
    context_label: []const u8 = "RA8-BACKUP-V1",
};

/// Result returned on successful authenticated decryption.
pub const UnsealResult = struct {
    header: BackupEnvelopeHeader,
    plaintext: []const u8,
};

/// Returns the exact total envelope size in bytes for a given `plaintext_len`.
pub fn sealedSize(plaintext_len: usize) usize {
    return overhead_bytes + plaintext_len;
}

/// Parses and structurally validates a sealed envelope header without decrypting.
pub fn inspectHeader(envelope: []const u8) SealedBackupError!BackupEnvelopeHeader {
    if (envelope.len < overhead_bytes) return error.CorruptEnvelope;
    if (!std.mem.eql(u8, envelope[0..4], &envelope_magic)) return error.CorruptEnvelope;
    const fmt_ver = std.mem.readInt(u16, envelope[4..6], .little);
    if (fmt_ver != envelope_version) return error.CorruptEnvelope;
    if (std.mem.readInt(u16, envelope[10..12], .little) != 0) return error.CorruptEnvelope;

    const payload_len = std.mem.readInt(u32, envelope[32..36], .little);
    if (@as(u64, overhead_bytes) + @as(u64, payload_len) != envelope.len) {
        return error.CorruptEnvelope;
    }

    var hdr: BackupEnvelopeHeader = .{
        .format_version = fmt_ver,
        .key_slot = envelope[6],
        .flags = envelope[7],
        .key_generation = std.mem.readInt(u16, envelope[8..10], .little),
        .backup_epoch = std.mem.readInt(u32, envelope[12..16], .little),
        .created_unix_s = std.mem.readInt(u64, envelope[16..24], .little),
        .payload_len = payload_len,
    };
    @memcpy(&hdr.device_id_prefix, envelope[24..32]);
    @memcpy(&hdr.nonce, envelope[36..60]);
    return hdr;
}

/// Seals `plaintext` into an authenticated XChaCha20-Poly1305 envelope using an
/// opaque TrustZone `KeyStore` `KeyPurpose.aead` handle (never exports key).
pub fn sealWithKeyStore(
    ks: *keystore.KeyStore,
    caller: keystore.CallerContext,
    key_handle: keystore.KeyHandle,
    entropy: encrypted_store.EntropySource,
    opts: SealOptions,
    plaintext: []const u8,
    out: []u8,
) SealedBackupError![]const u8 {
    if (opts.context_label.len > max_context_label_len) return error.InvalidContext;
    if (plaintext.len > std.math.maxInt(u32) - overhead_bytes) return error.BufferTooSmall;
    const total = sealedSize(plaintext.len);
    if (out.len < total) return error.BufferTooSmall;

    const nonce = try makeNonce(opts.backup_epoch, opts.created_unix_s, entropy);
    const hdr: BackupEnvelopeHeader = .{
        .format_version = envelope_version,
        .key_slot = key_handle.slot,
        .flags = opts.flags,
        .key_generation = key_handle.generation,
        .backup_epoch = opts.backup_epoch,
        .created_unix_s = opts.created_unix_s,
        .device_id_prefix = opts.device_id_prefix,
        .payload_len = @intCast(plaintext.len),
        .nonce = nonce,
    };

    encodeHeader(out[0..header_bytes], &hdr);
    var aad_buf: [header_bytes + 1 + max_context_label_len]u8 = undefined;
    const aad = buildAad(&aad_buf, out[0..header_bytes], opts.context_label);

    var tag: [tag_bytes]u8 = undefined;
    ks.aeadEncryptXChaCha20(
        caller,
        key_handle,
        nonce,
        aad,
        plaintext,
        out[header_bytes .. header_bytes + plaintext.len],
        &tag,
    ) catch |err| switch (err) {
        error.AccessDenied, error.PurposeNotAllowed, error.InvalidHandle => {
            std.crypto.secureZero(u8, out[0..total]);
            return error.AccessDenied;
        },
        else => {
            std.crypto.secureZero(u8, out[0..total]);
            return error.AuthenticationFailed;
        },
    };
    @memcpy(out[header_bytes + plaintext.len ..][0..tag_bytes], &tag);
    return out[0..total];
}

/// Authenticates and decrypts a sealed backup envelope using an opaque
/// `KeyStore` `KeyPurpose.aead` handle. Scrubs `plaintext_out` on any failure.
pub fn unsealWithKeyStore(
    ks: *keystore.KeyStore,
    caller: keystore.CallerContext,
    key_handle: keystore.KeyHandle,
    policy: UnsealPolicy,
    envelope: []const u8,
    plaintext_out: []u8,
) SealedBackupError!UnsealResult {
    if (policy.context_label.len > max_context_label_len) return error.InvalidContext;
    const hdr = try inspectHeader(envelope);
    try checkPolicy(&hdr, policy);

    const plen: usize = hdr.payload_len;
    if (plaintext_out.len < plen) return error.BufferTooSmall;

    var aad_buf: [header_bytes + 1 + max_context_label_len]u8 = undefined;
    const aad = buildAad(&aad_buf, envelope[0..header_bytes], policy.context_label);

    var tag: [tag_bytes]u8 = undefined;
    @memcpy(&tag, envelope[header_bytes + plen ..][0..tag_bytes]);

    ks.aeadDecryptXChaCha20(
        caller,
        key_handle,
        hdr.nonce,
        aad,
        envelope[header_bytes .. header_bytes + plen],
        tag,
        plaintext_out[0..plen],
    ) catch |err| switch (err) {
        error.AccessDenied, error.PurposeNotAllowed, error.InvalidHandle => {
            std.crypto.secureZero(u8, plaintext_out[0..plen]);
            return error.AccessDenied;
        },
        else => {
            std.crypto.secureZero(u8, plaintext_out[0..plen]);
            return error.AuthenticationFailed;
        },
    };

    return .{
        .header = hdr,
        .plaintext = plaintext_out[0..plen],
    };
}

/// Seals `plaintext` using a caller-supplied 32-byte key (e.g. passphrase-derived
/// portable backup key).
pub fn sealWithRawKey(
    key: [XChaCha20Poly1305.key_length]u8,
    entropy: encrypted_store.EntropySource,
    opts: SealOptions,
    plaintext: []const u8,
    out: []u8,
) SealedBackupError![]const u8 {
    if (opts.context_label.len > max_context_label_len) return error.InvalidContext;
    if (plaintext.len > std.math.maxInt(u32) - overhead_bytes) return error.BufferTooSmall;
    const total = sealedSize(plaintext.len);
    if (out.len < total) return error.BufferTooSmall;

    const nonce = try makeNonce(opts.backup_epoch, opts.created_unix_s, entropy);
    const hdr: BackupEnvelopeHeader = .{
        .format_version = envelope_version,
        .key_slot = 0xFF,
        .flags = opts.flags,
        .key_generation = 0,
        .backup_epoch = opts.backup_epoch,
        .created_unix_s = opts.created_unix_s,
        .device_id_prefix = opts.device_id_prefix,
        .payload_len = @intCast(plaintext.len),
        .nonce = nonce,
    };

    encodeHeader(out[0..header_bytes], &hdr);
    var aad_buf: [header_bytes + 1 + max_context_label_len]u8 = undefined;
    const aad = buildAad(&aad_buf, out[0..header_bytes], opts.context_label);

    var key_copy = key;
    defer std.crypto.secureZero(u8, &key_copy);
    var tag: [tag_bytes]u8 = undefined;
    XChaCha20Poly1305.encrypt(
        out[header_bytes .. header_bytes + plaintext.len],
        &tag,
        plaintext,
        aad,
        nonce,
        key_copy,
    );
    @memcpy(out[header_bytes + plaintext.len ..][0..tag_bytes], &tag);
    return out[0..total];
}

/// Authenticates and decrypts an envelope sealed with `sealWithRawKey`.
/// Scrubs `plaintext_out` on authentication failure.
pub fn unsealWithRawKey(
    key: [XChaCha20Poly1305.key_length]u8,
    policy: UnsealPolicy,
    envelope: []const u8,
    plaintext_out: []u8,
) SealedBackupError!UnsealResult {
    if (policy.context_label.len > max_context_label_len) return error.InvalidContext;
    const hdr = try inspectHeader(envelope);
    try checkPolicy(&hdr, policy);

    const plen: usize = hdr.payload_len;
    if (plaintext_out.len < plen) return error.BufferTooSmall;

    var aad_buf: [header_bytes + 1 + max_context_label_len]u8 = undefined;
    const aad = buildAad(&aad_buf, envelope[0..header_bytes], policy.context_label);

    var tag: [tag_bytes]u8 = undefined;
    @memcpy(&tag, envelope[header_bytes + plen ..][0..tag_bytes]);

    var key_copy = key;
    defer std.crypto.secureZero(u8, &key_copy);
    XChaCha20Poly1305.decrypt(
        plaintext_out[0..plen],
        envelope[header_bytes .. header_bytes + plen],
        tag,
        aad,
        hdr.nonce,
        key_copy,
    ) catch {
        std.crypto.secureZero(u8, plaintext_out[0..plen]);
        return error.AuthenticationFailed;
    };

    return .{
        .header = hdr,
        .plaintext = plaintext_out[0..plen],
    };
}

fn makeNonce(
    backup_epoch: u32,
    created_unix_s: u64,
    entropy: encrypted_store.EntropySource,
) SealedBackupError![XChaCha20Poly1305.nonce_length]u8 {
    var nonce: [XChaCha20Poly1305.nonce_length]u8 = undefined;
    std.mem.writeInt(u32, nonce[0..4], backup_epoch, .little);
    std.mem.writeInt(u64, nonce[4..12], created_unix_s, .little);
    if (!entropy.fill(entropy.ptr, nonce[12..24])) return error.EntropyFailed;
    return nonce;
}

fn checkPolicy(hdr: *const BackupEnvelopeHeader, policy: UnsealPolicy) SealedBackupError!void {
    if (hdr.backup_epoch < policy.min_backup_epoch) return error.EpochRollback;
    if (policy.expected_device_id_prefix) |expected_prefix| {
        if (!std.crypto.timing_safe.eql([8]u8, hdr.device_id_prefix, expected_prefix)) {
            return error.DeviceMismatch;
        }
    }
}

fn encodeHeader(out: *[header_bytes]u8, hdr: *const BackupEnvelopeHeader) void {
    @memcpy(out[0..4], &envelope_magic);
    std.mem.writeInt(u16, out[4..6], hdr.format_version, .little);
    out[6] = hdr.key_slot;
    out[7] = hdr.flags;
    std.mem.writeInt(u16, out[8..10], hdr.key_generation, .little);
    std.mem.writeInt(u16, out[10..12], 0, .little);
    std.mem.writeInt(u32, out[12..16], hdr.backup_epoch, .little);
    std.mem.writeInt(u64, out[16..24], hdr.created_unix_s, .little);
    @memcpy(out[24..32], &hdr.device_id_prefix);
    std.mem.writeInt(u32, out[32..36], hdr.payload_len, .little);
    @memcpy(out[36..60], &hdr.nonce);
}

fn buildAad(
    buf: *[header_bytes + 1 + max_context_label_len]u8,
    hdr_bytes: *const [header_bytes]u8,
    context_label: []const u8,
) []const u8 {
    @memcpy(buf[0..header_bytes], hdr_bytes);
    buf[header_bytes] = @intCast(context_label.len);
    @memcpy(buf[header_bytes + 1 ..][0..context_label.len], context_label);
    return buf[0 .. header_bytes + 1 + context_label.len];
}

test "sealed_backup rejects corrupt payload_len mismatch and oversized context_label" {
    var bad_env: [overhead_bytes]u8 = @splat(0);
    @memcpy(bad_env[0..4], &envelope_magic);
    std.mem.writeInt(u16, bad_env[4..6], envelope_version, .little);
    std.mem.writeInt(u32, bad_env[32..36], 0xFFFF_FFFF, .little);
    try std.testing.expectError(error.CorruptEnvelope, inspectHeader(&bad_env));

    var seed: u8 = 1;
    const ent = encrypted_store.EntropySource{
        .ptr = &seed,
        .fill = struct {
            fn f(_: *anyopaque, dst: []u8) bool {
                @memset(dst, 0xAB);
                return true;
            }
        }.f,
    };
    const key: [32]u8 = @splat(0x33);
    var out: [128]u8 = undefined;
    const long_ctx: [max_context_label_len + 1]u8 = @splat('A');
    try std.testing.expectError(error.InvalidContext, sealWithRawKey(key, ent, .{ .context_label = &long_ctx }, "hi", &out));
}

const sec = @import("root.zig");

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
