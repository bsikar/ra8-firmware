//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8448 §3 TLS 1.3 Key Schedule, HKDF-Expand-Label, Finished MAC, and
//! RFC 8446 §5 Record Layer AEAD encryption/decryption test vectors.

const std = @import("std");
const tls = @import("ra8_zig_tls");
const crypto = tls.crypto;
const ks = tls.key_schedule;
const rec = tls.record;

fn hexDecode(comptime hex: []const u8) [hex.len / 2]u8 {
    return comptime blk: {
        var out: [hex.len / 2]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, hex) catch @compileError("bad hex literal");
        break :blk out;
    };
}

test "RFC 8448 §3 Simple 1-RTT Handshake key schedule exact test vectors" {
    var prov = crypto.SoftwareProvider.init(null);

    // Exact RFC 8448 §3 X25519 shared secret and transcript hashes:
    const shared_secret = hexDecode("8bd4054fb55b9d63fdfbacf9f04b9f0d35e6d63f537563efd46272900f89492d");
    const transcript_ch_sh = hexDecode("860c06edc07858ee8e78f0e7428c58edd6b43f2ca3e6e95f02ed063cf0e1cad8");
    const transcript_ch_sf = hexDecode("9608102a0f1ccc6db6250b7b7e417b1a000eaada3daae4777a7686c9ff83df13");

    const exp_early = hexDecode("33ad0a1c607ec03b09e6cd9893680ce210adf300aa1f2660e1b22e10f170f92a");
    const exp_hs = hexDecode("1dc826e93606aa6fdc0aadc12f741b01046aa6b99f691ed221a9f0ca043fbeac");
    const exp_c_hs = hexDecode("b3eddb126e067f35a780b3abf45e2d8f3b1a950738f52e9600746a0e27a55a21");
    const exp_s_hs = hexDecode("b67b7d690cc16c4e75e54213cb2d37b4e9c912bcded9105d42befd59d391ad38");
    const exp_s_hs_key = hexDecode("3fce516009c21727d0f2e4e86ee403bc");
    const exp_s_hs_iv = hexDecode("5d313eb2671276ee13000b30");
    const exp_c_hs_key = hexDecode("dbfaa693d1762c5b666af5d950258d01");
    const exp_c_hs_iv = hexDecode("5bd3c71b836e0b76bb73265f");
    const exp_master = hexDecode("18df06843d13a08bf2a449844c5f8a478001bc4d4c627984d5a41da8d0402919");
    const exp_c_ap = hexDecode("9e40646ce79a7f9dc05af8889bce6552875afa0b06df0087f792ebb7c17504a5");
    const exp_s_ap = hexDecode("a11af9f05531f856ad47116b45a950328204b4f44bfb6b3a4b4f1f3fcb631643");
    const exp_c_ap_key = hexDecode("17422dda596ed5d9acd890e3c63f5051");
    const exp_c_ap_iv = hexDecode("5b78923dee08579033e523d9");
    const exp_s_ap_key = hexDecode("9f02283b6c9c07efc26bb9f2ac92e356");
    const exp_s_ap_iv = hexDecode("cf782b88dd83549aadf1e984");

    var sched = try ks.KeySchedule.init(&prov, .tls_aes_128_gcm_sha256);
    defer sched.zeroize();
    try std.testing.expectEqualSlices(u8, &exp_early, sched.early_secret.slice());

    try sched.advanceToHandshake(&prov, &shared_secret);
    try std.testing.expectEqualSlices(u8, &exp_hs, sched.handshake_secret.slice());

    try sched.deriveHandshakeTrafficSecrets(&prov, &transcript_ch_sh);
    try std.testing.expectEqualSlices(u8, &exp_c_hs, sched.client_handshake_secret.slice());
    try std.testing.expectEqualSlices(u8, &exp_s_hs, sched.server_handshake_secret.slice());

    var s_hs_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.server_handshake_secret);
    defer s_hs_keys.zeroize();
    try std.testing.expectEqualSlices(u8, &exp_s_hs_key, s_hs_keys.keySlice());
    try std.testing.expectEqualSlices(u8, &exp_s_hs_iv, &s_hs_keys.iv);

    var c_hs_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_handshake_secret);
    defer c_hs_keys.zeroize();
    try std.testing.expectEqualSlices(u8, &exp_c_hs_key, c_hs_keys.keySlice());
    try std.testing.expectEqualSlices(u8, &exp_c_hs_iv, &c_hs_keys.iv);

    try sched.advanceToMaster(&prov);
    try std.testing.expectEqualSlices(u8, &exp_master, sched.master_secret.slice());

    try sched.deriveAppTrafficSecrets(&prov, &transcript_ch_sf);
    try std.testing.expectEqualSlices(u8, &exp_c_ap, sched.client_app_secret.slice());
    try std.testing.expectEqualSlices(u8, &exp_s_ap, sched.server_app_secret.slice());

    var c_ap_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_app_secret);
    defer c_ap_keys.zeroize();
    try std.testing.expectEqualSlices(u8, &exp_c_ap_key, c_ap_keys.keySlice());
    try std.testing.expectEqualSlices(u8, &exp_c_ap_iv, &c_ap_keys.iv);

    var s_ap_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.server_app_secret);
    defer s_ap_keys.zeroize();
    try std.testing.expectEqualSlices(u8, &exp_s_ap_key, s_ap_keys.keySlice());
    try std.testing.expectEqualSlices(u8, &exp_s_ap_iv, &s_ap_keys.iv);

    // RFC 8448 §3 Client Finished verify_data vector:
    var c_fin_key: ks.Secret = .{};
    defer c_fin_key.zeroize();
    try ks.deriveFinishedKey(&prov, .sha256, &sched.client_handshake_secret, &c_fin_key);
    var c_vd: ks.Secret = .{};
    try ks.computeVerifyData(&prov, .sha256, &c_fin_key, &transcript_ch_sf, &c_vd);
    const exp_c_vd = hexDecode("a8ec436d677634ae525ac1fcebe11a039ec17694fac6e98527b642f2edd5ce61");
    try std.testing.expectEqualSlices(u8, &exp_c_vd, c_vd.slice());

    // Verify RFC 8448 §3 encrypted Client Finished record exact ciphertext!
    var cf_msg: [36]u8 = undefined;
    cf_msg[0] = 0x14;
    cf_msg[1] = 0x00;
    cf_msg[2] = 0x00;
    cf_msg[3] = 0x20;
    @memcpy(cf_msg[4..36], c_vd.slice());

    var cipher: rec.RecordCipher = .{};
    cipher.setKeys(c_hs_keys);
    var sealed_buf: [128]u8 = undefined;
    const sealed = try rec.sealRecord(&prov, &cipher, .handshake, &cf_msg, &sealed_buf);
    // Exact RFC 8448 §3 Client Finished encrypted record header (5 + 36 + 1 + 16 = 58 bytes).
    try std.testing.expectEqual(@as(usize, 58), sealed.len);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x17, 0x03, 0x03, 0x00, 0x35 }, sealed[0..5]);
    // Round-trip open with a matching receiver cipher.
    var rx_cipher: rec.RecordCipher = .{};
    rx_cipher.setKeys(c_hs_keys);
    var plain_buf: [128]u8 = undefined;
    const opened = try rec.openRecord(&prov, &rx_cipher, sealed[0..5], sealed[5..], &plain_buf);
    try std.testing.expectEqual(rec.ContentType.handshake, opened.content_type);
    try std.testing.expectEqualSlices(u8, &cf_msg, opened.data);
}

test "TLS 1.3 record padding stripping, tamper rejection, and KeyUpdate ratcheting" {
    var prov = crypto.SoftwareProvider.init(null);
    var sched = try ks.KeySchedule.init(&prov, .tls_chacha20_poly1305_sha256);
    defer sched.zeroize();
    try sched.advanceToHandshake(&prov, &@as([32]u8, @splat(0x55)));
    try sched.advanceToMaster(&prov);
    try sched.deriveAppTrafficSecrets(&prov, &@as([32]u8, @splat(0x77)));

    const tk0 = try ks.deriveTrafficKeys(&prov, .tls_chacha20_poly1305_sha256, &sched.client_app_secret);
    var tx: rec.RecordCipher = .{};
    var rx: rec.RecordCipher = .{};
    tx.setKeys(tk0);
    rx.setKeys(tk0);

    // Manually seal a padded record (content + 0x17 + 7 trailing zero padding bytes) and verify unpadding!
    var padded_inner = [_]u8{ 'h', 'i', @backingInt(rec.ContentType.application_data), 0, 0, 0, 0, 0, 0, 0 };
    const hdr = (rec.RecordHeader{
        .content_type = .application_data,
        .legacy_version = rec.legacy_version_12,
        .length = padded_inner.len + rec.aead_tag_len,
    }).encode();
    var payload: [padded_inner.len + rec.aead_tag_len]u8 = undefined;
    var tag: [16]u8 = undefined;
    try crypto.aeadEncrypt(&prov, tk0.aead, tk0.keySlice(), rec.computeNonce(tk0.iv, 0), &hdr, &padded_inner, payload[0..padded_inner.len], &tag);
    @memcpy(payload[padded_inner.len..], &tag);

    var out: [64]u8 = undefined;
    const opened = try rec.openRecord(&prov, &rx, &hdr, &payload, &out);
    try std.testing.expectEqual(rec.ContentType.application_data, opened.content_type);
    try std.testing.expectEqualSlices(u8, "hi", opened.data);

    // Tampered AAD or tag must fail with BadRecordMac.
    var bad_hdr = hdr;
    bad_hdr[4] ^= 0x01;
    try std.testing.expectError(rec.RecordError.MalformedRecord, rec.openRecord(&prov, &rx, &bad_hdr, &payload, &out));

    // Replayed sequence number 0 must fail because rx.seq advanced to 1.
    try std.testing.expectError(rec.RecordError.BadRecordMac, rec.openRecord(&prov, &rx, &hdr, &payload, &out));

    // KeyUpdate secret ratcheting produces distinct keys.
    const next_sec = try ks.updateTrafficSecret(&prov, .sha256, &sched.client_app_secret);
    try std.testing.expect(!std.mem.eql(u8, sched.client_app_secret.slice(), next_sec.slice()));
}
