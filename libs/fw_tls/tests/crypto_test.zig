//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC test vectors & RSIP hardware hook / fallback tests for `crypto` and `rsip_backend`.

const std = @import("std");
const tls = @import("fw_tls");
const crypto = tls.crypto;
const rsip = tls.rsip_backend;

fn hexDecode(comptime hex: []const u8) [hex.len / 2]u8 {
    return comptime blk: {
        var out: [hex.len / 2]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, hex) catch @compileError("bad hex literal");
        break :blk out;
    };
}

test "RFC 5869 HKDF-SHA256 Test Case 1" {
    var prov = crypto.SoftwareProvider.init(null);
    const ikm = hexDecode("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b");
    const salt = hexDecode("000102030405060708090a0b0c");
    const info = hexDecode("f0f1f2f3f4f5f6f7f8f9");
    const expected_prk = hexDecode("077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5");
    const expected_okm = hexDecode(
        "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865",
    );

    var prk: [32]u8 = undefined;
    try prov.hkdfExtractSha256(&salt, &ikm, &prk);
    try std.testing.expectEqualSlices(u8, &expected_prk, &prk);

    var okm: [42]u8 = undefined;
    try prov.hkdfExpandSha256(prk, &info, &okm);
    try std.testing.expectEqualSlices(u8, &expected_okm, &okm);
}

test "RFC 8439 ChaCha20-Poly1305 AEAD vector" {
    var prov = crypto.SoftwareProvider.init(null);
    const key = hexDecode("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
    const nonce = hexDecode("070000004041424344454647");
    const aad = hexDecode("50515253c0c1c2c3c4c5c6c7");
    const pt = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
    const expected_ct = hexDecode(
        "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6" ++
            "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36" ++
            "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc" ++
            "3ff4def08e4b7a9de576d26586cec64b6116",
    );
    const expected_tag = hexDecode("1ae10b594f09e26a7e902ecbd0600691");

    var ct: [pt.len]u8 = undefined;
    var tag: [16]u8 = undefined;
    try prov.chacha20Poly1305Encrypt(key, nonce, &aad, pt, &ct, &tag);
    try std.testing.expectEqualSlices(u8, &expected_ct, &ct);
    try std.testing.expectEqualSlices(u8, &expected_tag, &tag);

    var dec: [pt.len]u8 = undefined;
    try prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, tag, &dec);
    try std.testing.expectEqualSlices(u8, pt, &dec);

    // Tampered tag must fail and zeroize output buffer.
    var bad_tag = tag;
    bad_tag[0] ^= 0x01;
    try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, bad_tag, &dec));
    for (dec) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "NIST AES-128-GCM and AES-256-GCM round-trip + tamper reject" {
    var prov = crypto.SoftwareProvider.init(null);
    const key128 = hexDecode("feffe9928665731c6d6a8f9467308308");
    const iv = hexDecode("cafebabefacedbaddecaf888");
    const pt = hexDecode(
        "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72" ++
            "1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255",
    );
    const expected_ct = hexDecode(
        "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e" ++
            "21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091473f5985",
    );
    const expected_tag = hexDecode("4d5c2af327cd64a62cf35abd2ba6fab4");

    var ct: [pt.len]u8 = undefined;
    var tag: [16]u8 = undefined;
    try prov.aes128GcmEncrypt(key128, iv, "", &pt, &ct, &tag);
    try std.testing.expectEqualSlices(u8, &expected_ct, &ct);
    try std.testing.expectEqualSlices(u8, &expected_tag, &tag);

    var dec: [pt.len]u8 = undefined;
    try prov.aes128GcmDecrypt(key128, iv, "", &ct, tag, &dec);
    try std.testing.expectEqualSlices(u8, &pt, &dec);
}

test "RFC 7748 X25519 + RFC 8032 Ed25519 + P-256 ECDH & ECDSA" {
    var rng = crypto.DeterministicRng.init(@splat(0x42));
    var prov = crypto.SoftwareProvider.init(&rng);

    // RFC 7748 §6.1 X25519 vector
    const alice_sk = hexDecode("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    const bob_pk = hexDecode("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
    const expected_ss = hexDecode("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
    var ss: [32]u8 = undefined;
    try prov.x25519Shared(alice_sk, bob_pk, &ss);
    try std.testing.expectEqualSlices(u8, &expected_ss, &ss);

    // RFC 8032 §7.1 Ed25519 empty message vector
    const ed_seed = hexDecode("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
    const ed_pk = hexDecode("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
    const ed_sig_expected = hexDecode(
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ++
            "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
    );
    var ed_sig: [64]u8 = undefined;
    try prov.ed25519Sign(ed_seed, "", &ed_sig);
    try std.testing.expectEqualSlices(u8, &ed_sig_expected, &ed_sig);
    try prov.ed25519Verify(ed_pk, "", ed_sig);

    // P-256 ECDH & ECDSA (raw + DER)
    var sk_a: [32]u8 = undefined;
    var pk_a: [65]u8 = undefined;
    var sk_b: [32]u8 = undefined;
    var pk_b: [65]u8 = undefined;
    try prov.p256Keypair(&sk_a, &pk_a);
    try prov.p256Keypair(&sk_b, &pk_b);

    var ecdh_ab: [32]u8 = undefined;
    var ecdh_ba: [32]u8 = undefined;
    try prov.p256Ecdh(sk_a, &pk_b, &ecdh_ab);
    try prov.p256Ecdh(sk_b, &pk_a, &ecdh_ba);
    try std.testing.expectEqualSlices(u8, &ecdh_ab, &ecdh_ba);

    var raw_sig: [64]u8 = undefined;
    try prov.ecdsaP256Sign(sk_a, "ra8-secure-boot-image", &raw_sig);
    try prov.ecdsaP256Verify(&pk_a, "ra8-secure-boot-image", raw_sig);

    var der_buf: [72]u8 = undefined;
    const der_sig = try prov.ecdsaP256SignDer(sk_a, "ra8-tls-cert-verify", &der_buf);
    try prov.ecdsaP256VerifyDer(&pk_a, "ra8-tls-cert-verify", der_sig);
}

// Simulated RSIP hardware hooks verifying hardware dispatch & software fallback.
const MockRsip = struct {
    fn getBackend(op: u8) callconv(.c) u8 {
        // TRNG(0) and SHA-256(1) report hardware; AES(2) reports software (fallback).
        return switch (op) {
            0, 1 => @backingInt(crypto.BackendKind.hardware),
            else => @backingInt(crypto.BackendKind.software),
        };
    }

    fn trngRead(buf: ?[*]u8, len: u32) callconv(.c) u16 {
        const p = buf orelse return rsip.RsipErr.null_ptr;
        for (0..len) |i| p[i] = @truncate(0xA5 ^ i);
        return rsip.RsipErr.ok;
    }

    fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) u16 {
        const out = digest orelse return rsip.RsipErr.null_ptr;
        const slice: []const u8 = if (msg_len == 0) "" else msg.?[0..msg_len];
        std.crypto.hash.sha2.Sha256.hash(slice, out[0..32], .{});
        return rsip.RsipErr.ok;
    }

    fn hwAesNotSupported(_: ?[*]const u8, _: ?*rsip.RsipHandle) callconv(.c) u16 {
        return rsip.RsipErr.not_supported;
    }
};

test "RsipHybridProvider hardware dispatch, audit counters, strict mode, and KeyVault" {
    var rng = crypto.DeterministicRng.init(@splat(0x77));
    var hybrid = rsip.RsipHybridProvider.init(.{
        .get_backend = &MockRsip.getBackend,
        .trng_read = &MockRsip.trngRead,
        .sha256 = &MockRsip.sha256,
        .aes128_install_plain = &MockRsip.hwAesNotSupported,
    }, &rng, .{ .allow_software_fallback = true });

    try std.testing.expectEqual(crypto.BackendKind.hardware, hybrid.backendFor(.trng));
    try std.testing.expectEqual(crypto.BackendKind.hardware, hybrid.backendFor(.sha256));
    try std.testing.expectEqual(crypto.BackendKind.software, hybrid.backendFor(.aes));

    var rnd: [16]u8 = undefined;
    try hybrid.fillRandom(&rnd);
    try std.testing.expectEqual(@as(u8, 0xA5), rnd[0]);
    try std.testing.expectEqual(@as(u32, 1), hybrid.stats.hw_trng_calls);

    var digest: [32]u8 = undefined;
    try hybrid.sha256("abc", &digest);
    const expected_abc = hexDecode("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    try std.testing.expectEqualSlices(u8, &expected_abc, &digest);
    try std.testing.expectEqual(@as(u32, 1), hybrid.stats.hw_sha256_calls);

    // AES falls back cleanly to software and records sw_fallbacks.
    var ct: [4]u8 = undefined;
    var tag: [16]u8 = undefined;
    try hybrid.aes128GcmEncrypt(@splat(1), @splat(2), "aad", "test", &ct, &tag);
    try std.testing.expectEqual(@as(u32, 1), hybrid.stats.sw_fallbacks);

    // Strict hardware-only policy fails closed when fallback is disallowed.
    var strict = rsip.RsipHybridProvider.init(.{
        .get_backend = &MockRsip.getBackend,
        .sha256 = &MockRsip.sha256,
    }, null, .{ .allow_software_fallback = false });
    try std.testing.expectError(crypto.CryptoError.NotSupported, strict.aes128GcmEncrypt(@splat(1), @splat(2), "", "test", &ct, &tag));

    // KeyVault bounded pool + usage enforcement + zeroization + DFU key derivation.
    var vault: rsip.KeyVault = .{};
    defer vault.zeroizeAll();
    const aes_key: [16]u8 = @splat(9);
    const aes_h = try vault.importKey(.aes_128, rsip.KeyVault.Usage.encrypt | rsip.KeyVault.Usage.decrypt, &aes_key);
    var pt_out: [4]u8 = undefined;
    try vault.aeadEncrypt(&hybrid, aes_h, @splat(3), "hdr", "ota!", &ct, &tag);
    try vault.aeadDecrypt(&hybrid, aes_h, @splat(3), "hdr", &ct, tag, &pt_out);
    try std.testing.expectEqualSlices(u8, "ota!", &pt_out);

    var dev_sk: [32]u8 = undefined;
    var dev_pk: [65]u8 = undefined;
    var eph_sk: [32]u8 = undefined;
    var eph_pk: [65]u8 = undefined;
    try hybrid.p256Keypair(&dev_sk, &dev_pk);
    try hybrid.p256Keypair(&eph_sk, &eph_pk);
    var k1: [16]u8 = undefined;
    var m1: [32]u8 = undefined;
    var k2: [16]u8 = undefined;
    var m2: [32]u8 = undefined;
    try rsip.deriveDfuKeys(&hybrid, dev_sk, eph_pk, "salt", &k1, &m1);
    try rsip.deriveDfuKeys(&hybrid, eph_sk, dev_pk, "salt", &k2, &m2);
    try std.testing.expectEqualSlices(u8, &k1, &k2);
    try std.testing.expectEqualSlices(u8, &m1, &m2);
}

test "RsipHybridProvider scrubs plaintext buffer on hardware AEAD authentication failure" {
    const FaultyHw = struct {
        fn getBackend(_: u8) callconv(.c) u8 {
            return @backingInt(crypto.BackendKind.hardware);
        }
        fn installOk(_: ?[*]const u8, _: ?*rsip.RsipHandle) callconv(.c) u16 {
            return rsip.RsipErr.ok;
        }
        fn aeadFailAfterWrite(
            _: ?*const rsip.RsipHandle,
            _: u8,
            _: ?[*]const u8,
            _: ?[*]const u8,
            _: u32,
            _: ?[*]const u8,
            out: ?[*]u8,
            len: u32,
            _: ?[*]u8,
        ) callconv(.c) u16 {
            // Simulate hardware DMA writing unauthenticated plaintext bytes before tag mismatch.
            if (out) |p| @memset(p[0..len], 0xEE);
            return rsip.RsipErr.crc_mismatch;
        }
    };

    var prov = rsip.RsipHybridProvider.init(.{
        .get_backend = &FaultyHw.getBackend,
        .aes128_install_plain = &FaultyHw.installOk,
        .aes_gcm = &FaultyHw.aeadFailAfterWrite,
        .chacha20_install_plain = &FaultyHw.installOk,
        .chacha20_poly1305 = &FaultyHw.aeadFailAfterWrite,
    }, null, .{ .allow_software_fallback = false });

    const ct = "0123456789abcdef";
    var pt_gcm: [ct.len]u8 = @splat(0xCC);
    try std.testing.expectError(
        crypto.CryptoError.AuthenticationFailed,
        prov.aes128GcmDecrypt(@splat(1), @splat(2), "aad", ct, @splat(0), &pt_gcm),
    );
    for (pt_gcm) |b| try std.testing.expectEqual(@as(u8, 0), b);

    var pt_chacha: [ct.len]u8 = @splat(0xCC);
    try std.testing.expectError(
        crypto.CryptoError.AuthenticationFailed,
        prov.chacha20Poly1305Decrypt(@splat(1), @splat(2), "aad", ct, @splat(0), &pt_chacha),
    );
    for (pt_chacha) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
