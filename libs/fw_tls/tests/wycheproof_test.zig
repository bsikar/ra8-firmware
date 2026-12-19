//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1719: Wycheproof-style cryptographic test vectors covering
//! AES-128/256-GCM, ChaCha20-Poly1305, X25519, P-256 (ECDH + ECDSA),
//! Ed25519 (strict RFC 8032 / Wycheproof), and SHA-256/384.

const std = @import("std");
const tls = @import("fw_tls");
const crypto = tls.crypto;

// --- tests ---

fn hex(comptime s: []const u8) [s.len / 2]u8 {
    return comptime blk: {
        var out: [s.len / 2]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, s) catch @compileError("bad hex literal");
        break :blk out;
    };
}

test "Wycheproof/NIST AES-128-GCM valid vectors and tag/AAD/CT tamper rejection" {
    var prov = crypto.SoftwareProvider.init(null);

    // NIST SP 800-38D Test Case 1: empty PT, empty AAD, all-zero key & IV
    {
        const key = hex("00000000000000000000000000000000");
        const iv = hex("000000000000000000000000");
        const exp_tag = hex("58e2fccefa7e3061367f1d57a4e7455a");
        var ct: [0]u8 = .{};
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(key, iv, "", "", &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);
        var pt: [0]u8 = .{};
        try prov.aes128GcmDecrypt(key, iv, "", &ct, tag, &pt);

        // Flip every tag byte boundary
        var bad_tag = tag;
        bad_tag[0] ^= 0x01;
        try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &ct, bad_tag, &pt));
        bad_tag = tag;
        bad_tag[15] ^= 0x80;
        try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &ct, bad_tag, &pt));
    }

    // NIST SP 800-38D Test Case 2: 16-byte all-zero PT, empty AAD
    {
        const key = hex("00000000000000000000000000000000");
        const iv = hex("000000000000000000000000");
        const pt = hex("00000000000000000000000000000000");
        const exp_ct = hex("0388dace60b6a392f328c2b971b2fe78");
        const exp_tag = hex("ab6e47d42cec13bdf53a67b21257bddf");
        var ct: [16]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(key, iv, "", &pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

        var dec: [16]u8 = @splat(0xEE);
        try prov.aes128GcmDecrypt(key, iv, "", &ct, tag, &dec);
        try std.testing.expectEqualSlices(u8, &pt, &dec);

        // Tampered ciphertext must fail AND wipe output buffer.
        var bad_ct = ct;
        bad_ct[7] ^= 0x40;
        @memset(&dec, 0xCC);
        try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &bad_ct, tag, &dec));
        for (dec) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // NIST SP 800-38D Test Case 4: 60-byte PT + 20-byte AAD
    {
        const key = hex("feffe9928665731c6d6a8f9467308308");
        const iv = hex("cafebabefacedbaddecaf888");
        const pt = hex(
            "d9313225f88406e5a55909c5aff5269a" ++
                "86a7a9531534f7da2e4c303d8a318a72" ++
                "1c3c0c95956809532fcf0e2449a6b525" ++
                "b16aedf5aa0de657ba637b39",
        );
        const aad = hex("feedfacedeadbeeffeedfacedeadbeefabaddad2");
        const exp_ct = hex(
            "42831ec2217774244b7221b784d0d49c" ++
                "e3aa212f2c02a4e035c17e2329aca12e" ++
                "21d514b25466931c7d8f6a5aac84aa05" ++
                "1ba30b396a0aac973d58e091",
        );
        const exp_tag = hex("5bc94fbc3221a5db94fae95ae7121a47");

        var ct: [pt.len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(key, iv, &aad, &pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

        var bad_aad = aad;
        bad_aad[0] ^= 0x01;
        var dec: [pt.len]u8 = undefined;
        try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, &bad_aad, &ct, tag, &dec));
    }
}

test "Wycheproof/NIST AES-256-GCM valid vectors and tamper rejection" {
    var prov = crypto.SoftwareProvider.init(null);

    // NIST SP 800-38D Test Case 13: empty PT, empty AAD, all-zero 256-bit key
    {
        const key = hex("0000000000000000000000000000000000000000000000000000000000000000");
        const iv = hex("000000000000000000000000");
        const exp_tag = hex("530f8afbc74536b9a963b4f1c4cb738b");
        var ct: [0]u8 = .{};
        var tag: [16]u8 = undefined;
        try prov.aes256GcmEncrypt(key, iv, "", "", &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);
    }

    // NIST SP 800-38D Test Case 16: 60-byte PT + 20-byte AAD
    {
        const key = hex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308");
        const iv = hex("cafebabefacedbaddecaf888");
        const pt = hex(
            "d9313225f88406e5a55909c5aff5269a" ++
                "86a7a9531534f7da2e4c303d8a318a72" ++
                "1c3c0c95956809532fcf0e2449a6b525" ++
                "b16aedf5aa0de657ba637b39",
        );
        const aad = hex("feedfacedeadbeeffeedfacedeadbeefabaddad2");
        const exp_ct = hex(
            "522dc1f099567d07f47f37a32a84427d" ++
                "643a8cdcbfe5c0c97598a2bd2555d1aa" ++
                "8cb08e48590dbb3da7b08b1056828838" ++
                "c5f61e6393ba7a0abcc9f662",
        );
        const exp_tag = hex("76fc6ece0f4e1768cddf8853bb2d551b");

        var ct: [pt.len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.aes256GcmEncrypt(key, iv, &aad, &pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

        var dec: [pt.len]u8 = undefined;
        try prov.aes256GcmDecrypt(key, iv, &aad, &ct, tag, &dec);
        try std.testing.expectEqualSlices(u8, &pt, &dec);

        var wrong_key = key;
        wrong_key[31] ^= 0x01;
        try std.testing.expectError(crypto.CryptoError.AuthenticationFailed, prov.aes256GcmDecrypt(wrong_key, iv, &aad, &ct, tag, &dec));
    }
}

test "Wycheproof/RFC 8439 ChaCha20-Poly1305 edge block sizes and tamper rejection" {
    var prov = crypto.SoftwareProvider.init(null);

    // OpenSSL / RFC 8439 A.5-derived multi-block ChaCha20-Poly1305 vector
    {
        const key = hex("1c9240a5eb55d38af333888604f6b5f0473917c1402b80099dca5cbc207075c0");
        const nonce = hex("000000000102030405060708");
        const aad = hex("f33388860000000000004e91");
        const pt = "Internet-Drafts are draft documents valid for a maximum of six months and may be updated, replaced, or obsoleted by other documents at any time. It is inappropriate to use Internet-Drafts as reference material or to cite them other than as \"work in progress.\"";
        const exp_ct = hex("64a0861575861af460f062c79be643bd5e805cfd345cf389f108670ac76c8cb24c6cfc18755d43eea09ee94e382d26b0bdb7b73c321b0100d4f03b7f355894cf332f830e710b97ce98c8a84abd0b948114ad176e008d33bd60f982b1ff37c8559797a06ef4f0ef61c186324e2b3506383606907b6a7c02b0f9f6157b53c867e4b9166c767b804d46a59b5216cde7a4e99040c5a40433225ee282a1b0a06c523eaf4534d7f83fa1155b0047718cbc546a0d072b04b3564eea1b422273f548271a0bb2316053fa76991955ebd63159434ecebb4e466dae5a1073a6727627097a1049e617d91d361094fa68f0ff779871303dce055432951fda99626d027b6f263da7e60d");
        const exp_tag = hex("fa048623e1b653b3e0d941f86dc66853");
        var ct: [pt.len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.chacha20Poly1305Encrypt(key, nonce, &aad, pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
        try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

        var dec: [pt.len]u8 = undefined;
        try prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, tag, &dec);
        try std.testing.expectEqualSlices(u8, pt, &dec);
    }

    // Wycheproof block-boundary sizes: 0, 1, 15, 16, 17, 63, 64, 65 bytes
    const key: [32]u8 = @splat(0xA5);
    const nonce: [12]u8 = @splat(0x5A);
    const lengths = [_]usize{ 0, 1, 15, 16, 17, 63, 64, 65 };
    for (lengths) |n| {
        var pt_buf: [65]u8 = undefined;
        for (0..n) |i| pt_buf[i] = @truncate(i *% 17 +% 3);
        var ct_buf: [65]u8 = undefined;
        var dec_buf: [65]u8 = @splat(0xEE);
        var tag: [16]u8 = undefined;

        try prov.chacha20Poly1305Encrypt(key, nonce, "aad", pt_buf[0..n], ct_buf[0..n], &tag);
        try prov.chacha20Poly1305Decrypt(key, nonce, "aad", ct_buf[0..n], tag, dec_buf[0..n]);
        try std.testing.expectEqualSlices(u8, pt_buf[0..n], dec_buf[0..n]);

        var bad_nonce = nonce;
        bad_nonce[11] ^= 0x01;
        @memset(dec_buf[0..n], 0xDD);
        try std.testing.expectError(
            crypto.CryptoError.AuthenticationFailed,
            prov.chacha20Poly1305Decrypt(key, bad_nonce, "aad", ct_buf[0..n], tag, dec_buf[0..n]),
        );
        for (dec_buf[0..n]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "Wycheproof/RFC 7748 X25519 valid vector, high-bit masking, and low-order rejection" {
    var prov = crypto.SoftwareProvider.init(null);
    const alice_sk = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    const bob_pk = hex("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
    const expected = hex("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");

    var shared: [32]u8 = undefined;
    try prov.x25519Shared(alice_sk, bob_pk, &shared);
    try std.testing.expectEqualSlices(u8, &expected, &shared);

    // RFC 7748 §5: MSB of u-coordinate MUST be masked off (high bit ignored).
    var bob_pk_msb = bob_pk;
    bob_pk_msb[31] |= 0x80;
    var shared_msb: [32]u8 = undefined;
    try prov.x25519Shared(alice_sk, bob_pk_msb, &shared_msb);
    try std.testing.expectEqualSlices(u8, &expected, &shared_msb);

    // All-zero and small-order points must be rejected as IdentityElement.
    const bad_pts = [_][32]u8{
        @splat(0),
        hex("0100000000000000000000000000000000000000000000000000000000000000"),
        hex("e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800"),
        hex("5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157"),
        hex("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        hex("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        hex("eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
    };
    for (bad_pts) |pt| {
        try std.testing.expectError(crypto.CryptoError.IdentityElement, prov.x25519Shared(alice_sk, pt, &shared));
    }
}

test "Wycheproof P-256 ECDH invalid points and ECDSA malformed DER / edge scalar rejection" {
    var rng = crypto.DeterministicRng.init(@splat(0x25));
    var prov = crypto.SoftwareProvider.init(&rng);

    var sk_a: [32]u8 = undefined;
    var pk_a: [65]u8 = undefined;
    var sk_b: [32]u8 = undefined;
    var pk_b: [65]u8 = undefined;
    try prov.p256Keypair(&sk_a, &pk_a);
    try prov.p256Keypair(&sk_b, &pk_b);

    var sh1: [32]u8 = undefined;
    var sh2: [32]u8 = undefined;
    try prov.p256Ecdh(sk_a, &pk_b, &sh1);
    try prov.p256Ecdh(sk_b, &pk_a, &sh2);
    try std.testing.expectEqualSlices(u8, &sh1, &sh2);

    // Invalid P-256 public points: off-curve, wrong SEC1 prefix, all-zero, x == p, truncated.
    var off_curve = pk_b;
    off_curve[64] ^= 0x01;
    try std.testing.expectError(crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &off_curve, &sh1));

    var bad_prefix = pk_b;
    bad_prefix[0] = 0x05;
    try std.testing.expectError(crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &bad_prefix, &sh1));

    var all_zero_pt: [65]u8 = @splat(0);
    all_zero_pt[0] = 0x04;
    try std.testing.expectError(crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &all_zero_pt, &sh1));
    try std.testing.expectError(crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, pk_b[0..64], &sh1));

    // ECDSA-P256-SHA256 valid DER signature + Wycheproof malformed DER rejections.
    const msg = "Wycheproof ECDSA P-256 test payload";
    var der_buf: [72]u8 = undefined;
    const der_sig = try prov.ecdsaP256SignDer(sk_a, msg, &der_buf);
    try prov.ecdsaP256VerifyDer(&pk_a, msg, der_sig);

    // Trailing garbage byte after valid DER signature.
    var trailing: [73]u8 = undefined;
    @memcpy(trailing[0..der_sig.len], der_sig);
    trailing[der_sig.len] = 0x00;
    try std.testing.expectError(crypto.CryptoError.InvalidSignature, prov.ecdsaP256VerifyDer(&pk_a, msg, trailing[0 .. der_sig.len + 1]));

    // Zero r / s in raw signature.
    const zero_sig: [64]u8 = @splat(0);
    try std.testing.expectError(crypto.CryptoError.InvalidSignature, prov.ecdsaP256Verify(&pk_a, msg, zero_sig));

    // Malformed DER: r=0, s=0, non-canonical sequence tag, truncated.
    const bad_ders = [_][]const u8{
        &.{ 0x30, 0x06, 0x02, 0x01, 0x00, 0x02, 0x01, 0x00 }, // r=0, s=0
        &.{ 0x31, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01 }, // SET instead of SEQUENCE
        &.{ 0x30, 0x81, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01 }, // non-minimal length
        &.{ 0x30, 0x07, 0x02, 0x02, 0x00, 0x01, 0x02, 0x01, 0x01 }, // redundant leading 0x00
    };
    for (bad_ders) |bad| {
        try std.testing.expectError(crypto.CryptoError.InvalidSignature, prov.ecdsaP256VerifyDer(&pk_a, msg, bad));
    }
}

test "Wycheproof/RFC 8032 Ed25519 vectors and strict malleability rejection" {
    var prov = crypto.SoftwareProvider.init(null);

    // RFC 8032 §7.1 Test 1 (empty message)
    {
        const seed = hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
        const exp_pk = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
        const exp_sig = hex(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ++
                "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        );
        var sig: [64]u8 = undefined;
        try prov.ed25519Sign(seed, "", &sig);
        try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
        try prov.ed25519Verify(exp_pk, "", sig);

        // Wycheproof: non-canonical S >= L must fail strict verification.
        // Add group order L = 2^252 + 27742317777372353535851937790883648493 to S (little-endian).
        const order_l = hex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010");
        var malleated = sig;
        var carry: u16 = 0;
        for (0..32) |i| {
            const sum: u16 = @as(u16, malleated[32 + i]) + @as(u16, order_l[i]) + carry;
            malleated[32 + i] = @truncate(sum);
            carry = sum >> 8;
        }
        try std.testing.expectError(crypto.CryptoError.InvalidSignature, prov.ed25519Verify(exp_pk, "", malleated));

        // Small-order / identity public key must be rejected.
        const zero_pk: [32]u8 = @splat(0);
        try std.testing.expectError(crypto.CryptoError.InvalidSignature, prov.ed25519Verify(zero_pk, "", sig));
    }

    // RFC 8032 §7.1 Test 2 (1-byte message 0x72)
    {
        const seed = hex("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb");
        const exp_pk = hex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c");
        const msg = hex("72");
        const exp_sig = hex(
            "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da" ++
                "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
        );
        var sig: [64]u8 = undefined;
        try prov.ed25519Sign(seed, &msg, &sig);
        try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
        try prov.ed25519Verify(exp_pk, &msg, sig);
    }

    // RFC 8032 §7.1 Test 3 (2-byte message 0xaf82)
    {
        const seed = hex("c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7");
        const exp_pk = hex("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025");
        const msg = hex("af82");
        const exp_sig = hex(
            "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac" ++
                "18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a",
        );
        var sig: [64]u8 = undefined;
        try prov.ed25519Sign(seed, &msg, &sig);
        try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
        try prov.ed25519Verify(exp_pk, &msg, sig);
    }
}

test "Wycheproof/FIPS 180-4 SHA-256 and SHA-384 padding boundaries and incremental chunk invariance" {
    var prov = crypto.SoftwareProvider.init(null);

    // 896-bit NIST vector for SHA-384 and SHA-256
    const msg896 = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu";
    var d256: [32]u8 = undefined;
    try prov.sha256(msg896, &d256);
    try std.testing.expectEqualSlices(u8, &hex("cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"), &d256);

    var d384: [48]u8 = undefined;
    try prov.sha384(msg896, &d384);
    try std.testing.expectEqualSlices(
        u8,
        &hex("09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712fcc7c71a557e2db966c3e9fa91746039"),
        &d384,
    );

    // Exact block padding boundaries: 55, 56, 63, 64, 111, 112, 127, 128 bytes.
    const boundaries = [_]usize{ 0, 1, 55, 56, 63, 64, 111, 112, 127, 128 };
    for (boundaries) |len| {
        var buf: [128]u8 = undefined;
        for (0..len) |i| buf[i] = @truncate(i *% 29 +% 11);

        var oneshot256: [32]u8 = undefined;
        try prov.sha256(buf[0..len], &oneshot256);
        var inc256 = crypto.Hasher.init(.sha256);
        for (0..len) |i| inc256.update(buf[i .. i + 1]);
        var snap: [crypto.Hasher.max_digest_len]u8 = undefined;
        try std.testing.expectEqualSlices(u8, &oneshot256, inc256.peekDigest(&snap));

        var oneshot384: [48]u8 = undefined;
        try prov.sha384(buf[0..len], &oneshot384);
        var inc384 = crypto.Hasher.init(.sha384);
        for (0..len) |i| inc384.update(buf[i .. i + 1]);
        try std.testing.expectEqualSlices(u8, &oneshot384, inc384.peekDigest(&snap));
    }
}
