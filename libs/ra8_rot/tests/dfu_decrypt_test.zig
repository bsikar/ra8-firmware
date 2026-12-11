//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure unit and cryptographic interop tests for the DFU decrypt-on-copy
//! engine: 148-byte `R8EN` envelope parsing, golden ECIES-P256 + AES-128-CTR
//! interop vector matching `scripts/secrets/test_dfu_image_encrypt.py`, wrong
//! key fail-fast before AES-CTR, tampered envelope / ciphertext detection,
//! multi-block CTR counter increments, overlap guards, and memory zeroization.

const std = @import("std");
const dec = @import("dfu_decrypt");

fn hexToBytes(comptime N: usize, comptime hex: []const u8) [N]u8 {
    comptime {
        if (hex.len != N * 2) @compileError("hex string length mismatch");
    }
    var out: [N]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, hex) catch unreachable;
    return out;
}

// Golden interop vector pinned identically in scripts/secrets/test_dfu_image_encrypt.py.
const golden_d_dev = hexToBytes(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
const golden_q_e = hexToBytes(
    65,
    "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
        "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299",
);
const golden_shared_z = hexToBytes(32, "3c9dc8ac863f54a9d2bdd3caef588ee9b485f22d9e59ebf95b6e7b40ba4e2e7b");
const golden_k_enc = hexToBytes(16, "16bf772ce4647324d1c2aed3ba91c5be");
const golden_k_mac = hexToBytes(32, "50a26ef2a2a0ca6e7cdcf6396cbc3a66464aa67f04c483793794479999295fab");
const golden_k_img = hexToBytes(16, "00112233445566778899aabbccddeeff");
const golden_nonce_iv = hexToBytes(16, "a0a1a2a3a4a5a6a7a8a9aaab00000000");
const golden_wrapped_key = hexToBytes(16, "a6208134896b18293178fe3b635df400");
const golden_mac_tag = hexToBytes(32, "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8");
const golden_envelope_raw = hexToBytes(
    148,
    "4e453852010000000100000040000000" ++
        "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
        "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299" ++
        "000000" ++
        "a0a1a2a3a4a5a6a7a8a9aaab00000000" ++
        "a6208134896b18293178fe3b635df400" ++
        "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8",
);
const golden_plaintext = hexToBytes(
    64,
    "05101b26313c47525d68737e89949faab5c0cbd6e1ecf7020d18232e39444f5a" ++
        "65707b86919ca7b2bdc8d3dee9f4ff0a15202b36414c57626d78838e99a4afba",
);
const golden_ciphertext = hexToBytes(
    64,
    "9df8ea74231a7f6e3c3a6258a0012502f7ce43571593a842eb71789501689724" ++
        "667cfe711ef37062b6a41bc17e97c9b4c41361c74fb80453325ea7b13718b234",
);

fn goldenEnvelope() dec.Envelope {
    var env: dec.Envelope = undefined;
    @memcpy(std.mem.asBytes(&env), &golden_envelope_raw);
    return env;
}

test "golden ECIES-P256 + HKDF-SHA256 + HMAC-SHA256 + AES-128-CTR vector matches bit-for-bit" {
    const env = goldenEnvelope();
    try std.testing.expectEqual(dec.EnvelopeVerdict.ok, dec.validateEnvelope(&env, 64));
    try std.testing.expectEqualSlices(u8, &golden_q_e, &env.ephem_pubkey);
    try std.testing.expectEqualSlices(u8, &golden_nonce_iv, &env.nonce_iv);
    try std.testing.expectEqualSlices(u8, &golden_wrapped_key, &env.wrapped_key);
    try std.testing.expectEqualSlices(u8, &golden_mac_tag, &env.mac_tag);

    // Step-by-step intermediate parity with scripts/secrets/test_dfu_image_encrypt.py.
    var z: [32]u8 = undefined;
    try std.testing.expectEqual(
        dec.HostCrypto.EcdhStatus.ok,
        dec.HostCrypto.ecdhP256(&golden_d_dev, &golden_q_e, &z),
    );
    try std.testing.expectEqualSlices(u8, &golden_shared_z, &z);

    var okm: [48]u8 = undefined;
    try std.testing.expect(dec.deriveEciesKeys(dec.HostCrypto.sha256, &z, &okm));
    try std.testing.expectEqualSlices(u8, &golden_k_enc, okm[0..16]);
    try std.testing.expectEqualSlices(u8, &golden_k_mac, okm[16..48]);

    var mac: [32]u8 = undefined;
    try std.testing.expect(dec.hmacSha256(
        dec.HostCrypto.sha256,
        okm[16..48],
        golden_envelope_raw[0..dec.Size.envelope_mac_span],
        &mac,
    ));
    try std.testing.expectEqualSlices(u8, &golden_mac_tag, &mac);

    var k_img: [16]u8 = undefined;
    const zero_iv: [16]u8 = @splat(0);
    try std.testing.expect(dec.HostCrypto.aes128Ctr(okm[0..16], &zero_iv, &golden_wrapped_key, &k_img));
    try std.testing.expectEqualSlices(u8, &golden_k_img, &k_img);

    // Full decryptBody pipeline recovery.
    var plaintext: [64]u8 = @splat(0xCC);
    try dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &plaintext);
    try std.testing.expectEqualSlices(u8, &golden_plaintext, &plaintext);
}

test "wrong device key fails fast on HMAC without invoking AES-CTR or writing plaintext" {
    const CountingCrypto = struct {
        var aes_calls: u32 = 0;

        pub fn ecdhP256(
            priv_scalar: *const [32]u8,
            peer_pubkey: *const [65]u8,
            out_shared: *[32]u8,
        ) dec.HostCrypto.EcdhStatus {
            return dec.HostCrypto.ecdhP256(priv_scalar, peer_pubkey, out_shared);
        }

        pub fn aes128Ctr(key: *const [16]u8, iv: *const [16]u8, input: []const u8, output: []u8) bool {
            aes_calls += 1;
            return dec.HostCrypto.aes128Ctr(key, iv, input, output);
        }

        pub fn sha256(data: []const u8, out: *[32]u8) bool {
            return dec.HostCrypto.sha256(data, out);
        }
    };

    CountingCrypto.aes_calls = 0;
    const env = goldenEnvelope();
    var wrong_key = golden_d_dev;
    wrong_key[31] ^= 0x01;

    var out: [64]u8 = @splat(0xA5);
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(CountingCrypto, &golden_ciphertext, &env, &wrong_key, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), CountingCrypto.aes_calls);
    try std.testing.expect(dec.allEqualByte(&out, 0xA5));
}

test "envelope structural validation rejects bad magic, version, flags, body_len, prefix, reserved, and counter" {
    const good = goldenEnvelope();
    try std.testing.expectEqual(dec.EnvelopeVerdict.ok, dec.validateEnvelope(&good, 64));

    var bad = good;
    bad.magic ^= 1;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.version = 2;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.flags = 0;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.flags = dec.Format.flag_ecies_aes128_ctr | 0x02;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.body_len = 32;
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&bad, 64));
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&good, 0));
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&good, dec.Format.body_max + 1));

    bad = good;
    bad.ephem_pubkey[0] = 0x02;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.reserved[1] = 0xFF;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.nonce_iv[15] = 0x01;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));
}

test "off-curve ephemeral pubkey and tampered envelope metadata fail closed" {
    var env = goldenEnvelope();
    var out: [64]u8 = @splat(0x55);

    // Off-curve point (valid 0x04 prefix, flipped Y LSB).
    env.ephem_pubkey[64] ^= 0x01;
    try std.testing.expectError(
        error.InvalidPeerPoint,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered wrapped_key fails HMAC check.
    env = goldenEnvelope();
    env.wrapped_key[0] ^= 0x80;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered mac_tag fails HMAC check.
    env = goldenEnvelope();
    env.mac_tag[31] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered nonce fails HMAC check.
    env = goldenEnvelope();
    env.nonce_iv[0] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Invalid device scalar (0 or >= n) fails before ECDH.
    env = goldenEnvelope();
    const zero_scalar: [32]u8 = @splat(0);
    try std.testing.expectError(
        error.InvalidScalar,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &zero_scalar, &out),
    );
    try std.testing.expectError(
        error.InvalidScalar,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &dec.p256_order_be, &out),
    );
}

test "AES-CTR multi-block and non-16-byte-multiple round-trip and counter carry" {
    var pt: [533]u8 = undefined;
    for (&pt, 0..) |*b, i| b.* = @truncate(i *% 37 +% 11);

    var ct: [533]u8 = undefined;
    var recovered: [533]u8 = undefined;

    // Exercise carry across low counter byte (0xFF -> 0x00, next byte +1).
    const iv = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 0, 0, 0xFE };
    try std.testing.expect(dec.HostCrypto.aes128Ctr(&golden_k_img, &iv, &pt, &ct));
    try std.testing.expect(!std.mem.eql(u8, &pt, &ct));
    try std.testing.expect(dec.HostCrypto.aes128Ctr(&golden_k_img, &iv, &ct, &recovered));
    try std.testing.expectEqualSlices(u8, &pt, &recovered);
}

test "classifyMagic, slotFitsEncrypted, rangesOverlap, and zeroizeBytes" {
    try std.testing.expectEqual(dec.ImageKind.plaintext, dec.classifyMagic(dec.Format.rot_magic));
    try std.testing.expectEqual(dec.ImageKind.encrypted, dec.classifyMagic(dec.Format.envelope_magic));
    try std.testing.expectEqual(dec.ImageKind.unknown, dec.classifyMagic(0xDEAD_BEEF));

    const max_enc_body = dec.Format.slot_img_max - dec.Size.envelope_bytes - dec.Size.rot_trailer_bytes;
    try std.testing.expect(!dec.slotFitsEncrypted(0));
    try std.testing.expect(dec.slotFitsEncrypted(32));
    try std.testing.expect(dec.slotFitsEncrypted(max_enc_body));
    try std.testing.expect(!dec.slotFitsEncrypted(max_enc_body + 1));

    try std.testing.expect(!dec.rangesOverlap(0x1000, 64, 0x1040, 64));
    try std.testing.expect(!dec.rangesOverlap(0x1040, 64, 0x1000, 64));
    try std.testing.expect(dec.rangesOverlap(0x1000, 64, 0x103F, 64));
    try std.testing.expect(dec.rangesOverlap(0x1000, 64, 0x1000, 64));

    var scratch: [32]u8 = @splat(0xEE);
    dec.zeroizeBytes(&scratch);
    try std.testing.expect(dec.allEqualByte(&scratch, 0x00));
}
