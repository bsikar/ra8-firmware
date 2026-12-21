//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig PSA Crypto 1.x ABI declarations implemented by `fw_tls_crypto`.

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

pub const c = struct {
    pub const psa_status_t = i32;
    pub const psa_key_id_t = u32;
    pub const psa_key_attributes_t = PsaKeyAttributes;

    pub const PSA_SUCCESS: psa_status_t = 0;
    pub const PSA_ERROR_INVALID_SIGNATURE: psa_status_t = -149;

    pub const PSA_KEY_TYPE_RAW_DATA: u16 = 0x1001;
    pub const PSA_KEY_TYPE_HMAC: u16 = 0x1100;
    pub const PSA_KEY_TYPE_AES: u16 = 0x2400;
    pub const PSA_ECC_FAMILY_SECP_R1: u16 = 0x0012;
    pub fn PSA_KEY_TYPE_ECC_KEY_PAIR(curve: u16) u16 {
        return 0x7100 | curve;
    }
    pub fn PSA_KEY_TYPE_ECC_PUBLIC_KEY(curve: u16) u16 {
        return 0x4100 | curve;
    }

    pub const PSA_ALG_SHA_256: u32 = 0x02000009;
    pub const PSA_ALG_GCM: u32 = 0x05500200;
    pub fn PSA_ALG_ECDSA(hash: u32) u32 {
        return 0x06000600 | (hash & 0xff);
    }

    pub const PSA_KEY_USAGE_ENCRYPT: u32 = 0x00000100;
    pub const PSA_KEY_USAGE_DECRYPT: u32 = 0x00000200;
    pub const PSA_KEY_USAGE_SIGN_HASH: u32 = 0x00001000;
    pub const PSA_KEY_USAGE_VERIFY_HASH: u32 = 0x00002000;
    pub const PSA_KEY_USAGE_DERIVE: u32 = 0x00004000;

    pub extern fn fw_tls_crypto_init() callconv(.c) psa_status_t;
    pub extern fn fw_tls_crypto_deinit() callconv(.c) void;
    pub extern fn fw_tls_key_attributes_init() callconv(.c) psa_key_attributes_t;
    pub extern fn fw_tls_set_key_type(*psa_key_attributes_t, u16) callconv(.c) void;
    pub extern fn fw_tls_set_key_algorithm(*psa_key_attributes_t, u32) callconv(.c) void;
    pub extern fn fw_tls_set_key_usage_flags(*psa_key_attributes_t, u32) callconv(.c) void;
    pub extern fn fw_tls_key_import(*const psa_key_attributes_t, [*]const u8, usize, *psa_key_id_t) callconv(.c) psa_status_t;
    pub extern fn fw_tls_key_destroy(psa_key_id_t) callconv(.c) psa_status_t;
    pub extern fn fw_tls_hash_compute(u32, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) psa_status_t;
    pub extern fn fw_tls_sign_hash(psa_key_id_t, u32, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) psa_status_t;
    pub extern fn fw_tls_verify_hash(psa_key_id_t, u32, [*]const u8, usize, [*]const u8, usize) callconv(.c) psa_status_t;
    pub extern fn fw_tls_aead_encrypt(psa_key_id_t, u32, [*]const u8, usize, ?[*]const u8, usize, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) psa_status_t;
    pub extern fn fw_tls_aead_decrypt(psa_key_id_t, u32, [*]const u8, usize, ?[*]const u8, usize, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) psa_status_t;
    pub extern fn fw_tls_random([*]u8, usize) callconv(.c) psa_status_t;
};

pub const status_t = c.psa_status_t;
pub const key_id_t = c.psa_key_id_t;
pub const success = c.PSA_SUCCESS;
pub const error_invalid_signature = c.PSA_ERROR_INVALID_SIGNATURE;
pub const key_type_raw_data = c.PSA_KEY_TYPE_RAW_DATA;
pub const key_type_aes = c.PSA_KEY_TYPE_AES;
pub const key_type_hmac = c.PSA_KEY_TYPE_HMAC;
pub const key_type_ecc_p256_key_pair = c.PSA_KEY_TYPE_ECC_KEY_PAIR(c.PSA_ECC_FAMILY_SECP_R1);
pub const key_type_ecc_p256_public_key = c.PSA_KEY_TYPE_ECC_PUBLIC_KEY(c.PSA_ECC_FAMILY_SECP_R1);
pub const alg_sha_256 = c.PSA_ALG_SHA_256;
pub const alg_gcm = c.PSA_ALG_GCM;
pub const alg_ecdsa_sha_256 = c.PSA_ALG_ECDSA(c.PSA_ALG_SHA_256);
pub const usage_sign_hash = c.PSA_KEY_USAGE_SIGN_HASH;
pub const usage_verify_hash = c.PSA_KEY_USAGE_VERIFY_HASH;
pub const usage_encrypt = c.PSA_KEY_USAGE_ENCRYPT;
pub const usage_decrypt = c.PSA_KEY_USAGE_DECRYPT;
pub const usage_derive = c.PSA_KEY_USAGE_DERIVE;
