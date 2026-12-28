// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for RSIP key injection and protected-mode ops (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    const RsaSize = if (@hasDecl(C, "ra8_rsip_rsa_size_t")) C.Ra8RsipRsaSize else u32;
    const Curve = if (@hasDecl(C, "ra8_rsip_curve_t")) C.Ra8RsipCurve else u32;
    const AesMode = if (@hasDecl(C, "ra8_rsip_aes_mode_t")) C.Ra8RsipAesMode else u32;
    return struct {
        pub const Ra8RsipWrappedKeyConst = u32;
        pub const k_ra8_rsip_wrapped_type_bytes: Ra8RsipWrappedKeyConst = 4;
        pub const k_ra8_rsip_wrapped_mgmt_info_bytes: Ra8RsipWrappedKeyConst = 16;
        pub const k_ra8_rsip_wrapped_mac_bytes: Ra8RsipWrappedKeyConst = 16;
        pub const k_ra8_rsip_wrapped_max_payload: Ra8RsipWrappedKeyConst = 600;
        pub const k_ra8_rsip_wrapped_max_total: Ra8RsipWrappedKeyConst = 636;

        pub const Ra8RsipWrappedKeyType = u32;
        pub const k_ra8_rsip_wrapped_type_aes: Ra8RsipWrappedKeyType = 0xD1D2D3D4;
        pub const k_ra8_rsip_wrapped_type_rsa_pub: Ra8RsipWrappedKeyType = 0xE1E2E3E4;
        pub const k_ra8_rsip_wrapped_type_rsa_priv: Ra8RsipWrappedKeyType = 0xE5E6E7E8;
        pub const k_ra8_rsip_wrapped_type_ecc_pub: Ra8RsipWrappedKeyType = 0xF1F2F3F4;
        pub const k_ra8_rsip_wrapped_type_ecc_priv: Ra8RsipWrappedKeyType = 0xF5F6F7F8;

        pub const Ra8RsipAesKeyBits = u16;
        pub const k_ra8_rsip_aes_key_bits_128: Ra8RsipAesKeyBits = 128;
        pub const k_ra8_rsip_aes_key_bits_192: Ra8RsipAesKeyBits = 192;
        pub const k_ra8_rsip_aes_key_bits_256: Ra8RsipAesKeyBits = 256;

        pub extern fn ra8_rsip_key_inject_aes(
            installed_key_buf: ?[*]u8,
            raw_key: ?[*]const u8,
            key_bits: Ra8RsipAesKeyBits,
        ) C.Ra8Err;
        pub extern fn ra8_rsip_key_inject_rsa(
            installed_key_buf: ?[*]u8,
            raw_modulus: ?[*]const u8,
            raw_exponent: ?[*]const u8,
            size: RsaSize,
        ) C.Ra8Err;
        pub extern fn ra8_rsip_key_inject_ecc(
            installed_key_buf: ?[*]u8,
            curve: Curve,
            raw_priv_or_pub: ?[*]const u8,
            is_private: bool,
        ) C.Ra8Err;
        pub extern fn ra8_rsip_key_validate(
            installed_key_buf: ?[*]const u8,
            expected_type: Ra8RsipWrappedKeyType,
        ) C.Ra8Err;

        pub extern fn ra8_rsip_protected_aes_init(
            wrapped_key: ?[*]const u8,
            key_bits: Ra8RsipAesKeyBits,
            mode: AesMode,
            iv: ?[*]const u8,
        ) C.Ra8Err;
        pub extern fn ra8_rsip_protected_aes_encrypt(plaintext: ?[*]const u8, ciphertext: ?[*]u8, len: u32) C.Ra8Err;
        pub extern fn ra8_rsip_protected_aes_decrypt(ciphertext: ?[*]const u8, plaintext: ?[*]u8, len: u32) C.Ra8Err;
        pub extern fn ra8_rsip_protected_aes_finish() C.Ra8Err;
        pub extern fn ra8_rsip_protected_rsa_decrypt(
            wrapped_priv: ?[*]const u8,
            size: RsaSize,
            ciphertext: ?[*]const u8,
            ciphertext_len: u32,
            plaintext_out: ?[*]u8,
            plaintext_cap: u32,
        ) C.Ra8Err;
        pub extern fn ra8_rsip_protected_ecdsa_sign(
            wrapped_priv: ?[*]const u8,
            curve: Curve,
            hash: ?[*]const u8,
            hash_len: u32,
            sig_out: ?[*]u8,
        ) C.Ra8Err;
    };
}
