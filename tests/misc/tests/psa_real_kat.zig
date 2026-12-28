// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `psa_real_kat`.

const std = @import("std");
const fw_tls = @import("fw_tls");

const c = struct {
    // ---- PSA Crypto (implemented by fw_tls_crypto) -----------------------------
    pub const PsaStatus = i32;
    pub const PsaKeyId = u32;
    pub const PsaKeyType = u16;
    pub const PsaAlgorithm = u32;
    pub const PsaKeyUsage = u32;

    pub const PsaKeyPolicy = extern struct {
        usage: u32 = 0,
        alg: u32 = 0,
        alg2: u32 = 0,
    };

    pub const PsaKeyAttributes = extern struct {
        type: u16 = 0,
        bits: u16 = 0,
        lifetime: u32 = 0,
        policy: PsaKeyPolicy = .{},
        id: u32 = 0,
    };

    pub const PSA_SUCCESS: PsaStatus = 0;
    pub const PSA_ERROR_INVALID_SIGNATURE: PsaStatus = -149;

    pub const PSA_KEY_TYPE_AES: PsaKeyType = 0x2400;
    pub const PSA_ECC_FAMILY_SECP_R1: u16 = 0x0012;
    pub fn PSA_KEY_TYPE_ECC_PUBLIC_KEY(curve: u16) PsaKeyType {
        return 0x4100 | curve;
    }

    pub const PSA_ALG_SHA_256: PsaAlgorithm = 0x02000009;
    pub const PSA_ALG_GCM: PsaAlgorithm = 0x05500200;
    pub fn PSA_ALG_ECDSA(hash: PsaAlgorithm) PsaAlgorithm {
        return 0x06000600 | (hash & 0xff);
    }

    pub const PSA_KEY_USAGE_ENCRYPT: PsaKeyUsage = 0x00000100;
    pub const PSA_KEY_USAGE_DECRYPT: PsaKeyUsage = 0x00000200;
    pub const PSA_KEY_USAGE_VERIFY_HASH: PsaKeyUsage = 0x00002000;

    pub const fw_tls_crypto_init = fw_tls.crypto_api.fw_tls_crypto_init;
    pub fn fw_tls_key_attributes_init() PsaKeyAttributes {
        const a = fw_tls.crypto_api.fw_tls_key_attributes_init();
        return @import("std").mem.bytesToValue(PsaKeyAttributes, @import("std").mem.asBytes(&a));
    }
    pub fn fw_tls_set_key_type(attributes: *PsaKeyAttributes, key_type: PsaKeyType) void {
        fw_tls.crypto_api.fw_tls_set_key_type(@ptrCast(@alignCast(attributes)), key_type);
    }
    pub fn fw_tls_set_key_algorithm(attributes: *PsaKeyAttributes, alg: PsaAlgorithm) void {
        fw_tls.crypto_api.fw_tls_set_key_algorithm(@ptrCast(@alignCast(attributes)), alg);
    }
    pub fn fw_tls_set_key_usage_flags(attributes: *PsaKeyAttributes, usage_flags: PsaKeyUsage) void {
        fw_tls.crypto_api.fw_tls_set_key_usage_flags(@ptrCast(@alignCast(attributes)), usage_flags);
    }
    pub fn fw_tls_key_import(attributes: *const PsaKeyAttributes, data: [*]const u8, data_length: usize, key: *PsaKeyId) PsaStatus {
        return fw_tls.crypto_api.fw_tls_key_import(@ptrCast(@alignCast(attributes)), data, data_length, key);
    }
    pub const fw_tls_key_destroy = fw_tls.crypto_api.fw_tls_key_destroy;
    pub const fw_tls_hash_compute = fw_tls.crypto_api.fw_tls_hash_compute;
    pub const fw_tls_verify_hash = fw_tls.crypto_api.fw_tls_verify_hash;
    pub const fw_tls_aead_encrypt = fw_tls.crypto_api.fw_tls_aead_encrypt;
    pub const fw_tls_aead_decrypt = fw_tls.crypto_api.fw_tls_aead_decrypt;
};

const t_kat_nonce_len: usize = 12;
const t_kat_pt_len: usize = 64;
const t_kat_ct_len: usize = 80;
const t_kat_pub_len: usize = 65;
const t_kat_pub_off_y: usize = 33;

fn unhex(hex: []const u8, out: []u8) !void {
    try std.testing.expectEqual(out.len * 2, hex.len);
    _ = try std.fmt.hexToBytes(out, hex);
}

test "psa real kat: sha256 fips 180-4" {
    try std.testing.expectEqual(c.PSA_SUCCESS, c.fw_tls_crypto_init());

    var want: [32]u8 = undefined;
    try unhex("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", &want);
    var got: [32]u8 = undefined;
    var got_len: usize = 0;
    const msg = "abc";
    const st = c.fw_tls_hash_compute(c.PSA_ALG_SHA_256, msg.ptr, msg.len, &got, got.len, &got_len);
    try std.testing.expectEqual(c.PSA_SUCCESS, st);
    try std.testing.expectEqual(@as(usize, 32), got_len);
    try std.testing.expectEqualSlices(u8, &want, &got);
}

test "psa real kat: aes-128-gcm test case 3" {
    try std.testing.expectEqual(c.PSA_SUCCESS, c.fw_tls_crypto_init());

    var key: [16]u8 = undefined;
    try unhex("feffe9928665731c6d6a8f9467308308", &key);
    var nonce: [t_kat_nonce_len]u8 = undefined;
    try unhex("cafebabefacedbaddecaf888", &nonce);
    var pt: [t_kat_pt_len]u8 = undefined;
    try unhex(
        "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e24" ++
            "49a6b525b16aedf5aa0de657ba637b391aafd255",
        &pt,
    );
    var want_ct: [t_kat_ct_len]u8 = undefined;
    try unhex(
        "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5a" ++
            "ac84aa051ba30b396a0aac973d58e091473f59854d5c2af327cd64a62cf35abd2ba6fab4",
        &want_ct,
    );

    var attr = c.fw_tls_key_attributes_init();
    c.fw_tls_set_key_usage_flags(&attr, c.PSA_KEY_USAGE_ENCRYPT | c.PSA_KEY_USAGE_DECRYPT);
    c.fw_tls_set_key_algorithm(&attr, c.PSA_ALG_GCM);
    c.fw_tls_set_key_type(&attr, c.PSA_KEY_TYPE_AES);
    var kid: c.PsaKeyId = 0;
    try std.testing.expectEqual(c.PSA_SUCCESS, c.fw_tls_key_import(&attr, &key, key.len, &kid));
    defer _ = c.fw_tls_key_destroy(kid);

    var ct: [t_kat_ct_len]u8 = undefined;
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        c.PSA_SUCCESS,
        c.fw_tls_aead_encrypt(kid, c.PSA_ALG_GCM, &nonce, nonce.len, null, 0, &pt, pt.len, &ct, ct.len, &ct_len),
    );
    try std.testing.expectEqual(t_kat_ct_len, ct_len);
    try std.testing.expectEqualSlices(u8, &want_ct, &ct);

    var dec: [t_kat_pt_len]u8 = undefined;
    var dec_len: usize = 0;
    try std.testing.expectEqual(
        c.PSA_SUCCESS,
        c.fw_tls_aead_decrypt(
            kid,
            c.PSA_ALG_GCM,
            &nonce,
            nonce.len,
            null,
            0,
            &want_ct,
            want_ct.len,
            &dec,
            dec.len,
            &dec_len,
        ),
    );
    try std.testing.expectEqual(t_kat_pt_len, dec_len);
    try std.testing.expectEqualSlices(u8, &pt, &dec);
}

test "psa real kat: ecdsa-p256 sha-256 rfc 6979 a.2.5" {
    try std.testing.expectEqual(c.PSA_SUCCESS, c.fw_tls_crypto_init());

    var pub_key: [t_kat_pub_len]u8 = undefined;
    pub_key[0] = 0x04;
    try unhex("60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6", pub_key[1..33]);
    try unhex(
        "7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299",
        pub_key[t_kat_pub_off_y..65],
    );

    var sig: [t_kat_pt_len]u8 = undefined;
    try unhex("EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716", sig[0..32]);
    try unhex("F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8", sig[32..64]);

    var hash: [32]u8 = undefined;
    var hl: usize = 0;
    const sample = "sample";
    try std.testing.expectEqual(
        c.PSA_SUCCESS,
        c.fw_tls_hash_compute(c.PSA_ALG_SHA_256, sample.ptr, sample.len, &hash, hash.len, &hl),
    );

    var attr = c.fw_tls_key_attributes_init();
    c.fw_tls_set_key_usage_flags(&attr, c.PSA_KEY_USAGE_VERIFY_HASH);
    c.fw_tls_set_key_algorithm(&attr, c.PSA_ALG_ECDSA(c.PSA_ALG_SHA_256));
    c.fw_tls_set_key_type(&attr, c.PSA_KEY_TYPE_ECC_PUBLIC_KEY(c.PSA_ECC_FAMILY_SECP_R1));
    var kid: c.PsaKeyId = 0;
    try std.testing.expectEqual(c.PSA_SUCCESS, c.fw_tls_key_import(&attr, &pub_key, pub_key.len, &kid));
    defer _ = c.fw_tls_key_destroy(kid);

    try std.testing.expectEqual(
        c.PSA_SUCCESS,
        c.fw_tls_verify_hash(kid, c.PSA_ALG_ECDSA(c.PSA_ALG_SHA_256), &hash, hash.len, &sig, sig.len),
    );

    sig[0] ^= 0x01;
    try std.testing.expectEqual(
        c.PSA_ERROR_INVALID_SIGNATURE,
        c.fw_tls_verify_hash(kid, c.PSA_ALG_ECDSA(c.PSA_ALG_SHA_256), &hash, hash.len, &sig, sig.len),
    );
}
