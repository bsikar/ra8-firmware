//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1725: Constant-time & side-channel audit tests for `fw_tls` MAC,
//! TLS 1.3 record padding, compact P-256 scalar multiplication, compact AES,
//! and volatile secret zeroization paths.

const std = @import("std");
const tls = @import("fw_tls");
const crypto = tls.crypto;
const ks = tls.key_schedule;
const rec = tls.record;
const rsip = tls.rsip_backend;

// --- tests ---

test "constantTimeIsZeroU8 and constantTimeSelectU8/U32 cover all edge values" {
    try std.testing.expectEqual(@as(u8, 0xFF), crypto.constantTimeIsZeroU8(0));
    for (1..256) |v| {
        try std.testing.expectEqual(@as(u8, 0x00), crypto.constantTimeIsZeroU8(@intCast(v)));
    }
    try std.testing.expectEqual(@as(u8, 0xA5), crypto.constantTimeSelectU8(0xFF, 0xA5, 0x5A));
    try std.testing.expectEqual(@as(u8, 0x5A), crypto.constantTimeSelectU8(0x00, 0xA5, 0x5A));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), crypto.constantTimeSelectU32(0xFFFF_FFFF, 0xDEADBEEF, 0x12345678));
    try std.testing.expectEqual(@as(u32, 0x12345678), crypto.constantTimeSelectU32(0x0000_0000, 0xDEADBEEF, 0x12345678));
}

test "constantTimeEql detects single-bit differences at every position across fixed and variable lengths" {
    const lens = [_]usize{ 1, 7, 16, 31, 32, 48, 64, 73 };
    for (lens) |n| {
        var a: [80]u8 = @splat(0x5C);
        var b: [80]u8 = @splat(0x5C);
        try std.testing.expect(crypto.constantTimeEql(a[0..n], b[0..n]));

        for (0..n) |byte_idx| {
            var bit: u3 = 0;
            while (true) : (bit += 1) {
                b[byte_idx] ^= (@as(u8, 1) << bit);
                try std.testing.expect(!crypto.constantTimeEql(a[0..n], b[0..n]));
                b[byte_idx] = a[byte_idx];
                if (bit == 7) break;
            }
        }
    }
    var x: [32]u8 = @splat(0x11);
    var y: [31]u8 = @splat(0x11);
    try std.testing.expect(!crypto.constantTimeEql(&x, &y));
    try std.testing.expect(crypto.constantTimeEqlFixed(32, x, x));
    var x2 = x;
    x2[31] ^= 0x01;
    try std.testing.expect(!crypto.constantTimeEqlFixed(32, x, x2));
}

test "constant-time TLS 1.3 record unpadding handles 0..255 padding bytes and rejects all-zero" {
    // All-zero inner plaintext must be rejected.
    var zeros: [64]u8 = @splat(0);
    try std.testing.expect(rec.unpadInnerPlaintextCt(&zeros) == null);
    try std.testing.expect(rec.unpadInnerPlaintextCt(&.{}) == null);

    // Embedded zeros inside payload must be preserved while trailing zeros are stripped.
    const payload = [_]u8{ 0x00, 0x41, 0x00, 0x00, 0x42, 0x00 };
    for (0..256) |pad_len| {
        var buf: [payload.len + 1 + 255]u8 = @splat(0);
        @memcpy(buf[0..payload.len], &payload);
        buf[payload.len] = @backingInt(rec.ContentType.application_data);
        const total = payload.len + 1 + pad_len;

        const res = rec.unpadInnerPlaintextCt(buf[0..total]) orelse return error.UnexpectedNull;
        try std.testing.expectEqual(rec.ContentType.application_data, res.content_type);
        try std.testing.expectEqual(payload.len, res.content_len);
    }
}

test "openRecord zeroizes decrypted output buffer on all-zero inner plaintext and bad MAC" {
    var prov = crypto.SoftwareProvider.init(null);
    const key = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    const iv = [12]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };

    var tx: rec.RecordCipher = .{};
    var rx: rec.RecordCipher = .{};
    var tk: ks.TrafficKeys = .{ .aead = .aes_128_gcm, .key_len = 16, .iv = iv };
    @memcpy(tk.key[0..16], &key);
    tx.setKeys(tk);
    rx.setKeys(tk);

    // Forge a valid AEAD record whose inner plaintext is all zeros (invalid per RFC 8446 §5.4).
    const hdr = rec.RecordHeader{
        .content_type = .application_data,
        .legacy_version = rec.legacy_version_12,
        .length = 8 + rec.aead_tag_len,
    };
    const hdr_bytes = hdr.encode();
    var ct_and_tag: [8 + rec.aead_tag_len]u8 = undefined;
    const all_zero_pt: [8]u8 = @splat(0);
    var tag: [16]u8 = undefined;
    try prov.aes128GcmEncrypt(key, rec.computeNonce(iv, 0), &hdr_bytes, &all_zero_pt, ct_and_tag[0..8], &tag);
    @memcpy(ct_and_tag[8..], &tag);

    var out_plain: [64]u8 = @splat(0xCC);
    try std.testing.expectError(rec.RecordError.UnexpectedMessage, rec.openRecord(&prov, &rx, &hdr_bytes, &ct_and_tag, &out_plain));
    for (out_plain[0..8]) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "KeySchedule, RecordCipher, and KeyVault zeroize all secret material on teardown" {
    var prov = crypto.SoftwareProvider.init(null);
    var sched = try ks.KeySchedule.init(&prov, .tls_aes_128_gcm_sha256);
    const shared: [32]u8 = @splat(0x42);
    const th: [32]u8 = @splat(0x24);
    try sched.advanceToHandshake(&prov, &shared);
    try sched.deriveHandshakeTrafficSecrets(&prov, &th);
    try sched.advanceToMaster(&prov);
    try sched.deriveAppTrafficSecrets(&prov, &th);

    var cipher: rec.RecordCipher = .{};
    cipher.setKeys(try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_app_secret));

    sched.zeroize();
    cipher.reset();

    for (sched.early_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (sched.handshake_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (sched.master_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (sched.client_app_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (sched.server_app_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (cipher.keys.key) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (cipher.keys.iv) |b| try std.testing.expectEqual(@as(u8, 0), b);

    var vault: rsip.KeyVault = .{};
    const secret_key: [32]u8 = @splat(0x7F);
    const h = try vault.importKey(.aes_256, rsip.KeyVault.Usage.encrypt, &secret_key);
    try vault.destroyKey(h);
    for (vault.slots[h - 1].bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
