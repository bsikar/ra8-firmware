// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for RSIP key injection and protected-mode ops (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    const rsa_size_t = if (@hasDecl(C, "ra8_rsip_rsa_size_t")) C.ra8_rsip_rsa_size_t else u32;
    const curve_t = if (@hasDecl(C, "ra8_rsip_curve_t")) C.ra8_rsip_curve_t else u32;
    const aes_mode_t = if (@hasDecl(C, "ra8_rsip_aes_mode_t")) C.ra8_rsip_aes_mode_t else u32;
    return struct {
        pub const ra8_rsip_wrapped_key_const_t = u32;
        pub const k_ra8_rsip_wrapped_type_bytes: ra8_rsip_wrapped_key_const_t = 4;
        pub const k_ra8_rsip_wrapped_mgmt_info_bytes: ra8_rsip_wrapped_key_const_t = 16;
        pub const k_ra8_rsip_wrapped_mac_bytes: ra8_rsip_wrapped_key_const_t = 16;
        pub const k_ra8_rsip_wrapped_max_payload: ra8_rsip_wrapped_key_const_t = 600;
        pub const k_ra8_rsip_wrapped_max_total: ra8_rsip_wrapped_key_const_t = 636;

        pub const ra8_rsip_wrapped_key_type_t = u32;
        pub const k_ra8_rsip_wrapped_type_aes: ra8_rsip_wrapped_key_type_t = 0xD1D2D3D4;
        pub const k_ra8_rsip_wrapped_type_rsa_pub: ra8_rsip_wrapped_key_type_t = 0xE1E2E3E4;
        pub const k_ra8_rsip_wrapped_type_rsa_priv: ra8_rsip_wrapped_key_type_t = 0xE5E6E7E8;
        pub const k_ra8_rsip_wrapped_type_ecc_pub: ra8_rsip_wrapped_key_type_t = 0xF1F2F3F4;
        pub const k_ra8_rsip_wrapped_type_ecc_priv: ra8_rsip_wrapped_key_type_t = 0xF5F6F7F8;

        pub const ra8_rsip_aes_key_bits_t = u16;
        pub const k_ra8_rsip_aes_key_bits_128: ra8_rsip_aes_key_bits_t = 128;
        pub const k_ra8_rsip_aes_key_bits_192: ra8_rsip_aes_key_bits_t = 192;
        pub const k_ra8_rsip_aes_key_bits_256: ra8_rsip_aes_key_bits_t = 256;

        pub extern fn ra8_rsip_key_inject_aes(
            installed_key_buf: [*c]u8,
            raw_key: [*c]const u8,
            key_bits: ra8_rsip_aes_key_bits_t,
        ) C.ra8_err_t;
        pub extern fn ra8_rsip_key_inject_rsa(
            installed_key_buf: [*c]u8,
            raw_modulus: [*c]const u8,
            raw_exponent: [*c]const u8,
            size: rsa_size_t,
        ) C.ra8_err_t;
        pub extern fn ra8_rsip_key_inject_ecc(
            installed_key_buf: [*c]u8,
            curve: curve_t,
            raw_priv_or_pub: [*c]const u8,
            is_private: bool,
        ) C.ra8_err_t;
        pub extern fn ra8_rsip_key_validate(
            installed_key_buf: [*c]const u8,
            expected_type: ra8_rsip_wrapped_key_type_t,
        ) C.ra8_err_t;

        pub extern fn ra8_rsip_protected_aes_init(
            wrapped_key: [*c]const u8,
            key_bits: ra8_rsip_aes_key_bits_t,
            mode: aes_mode_t,
            iv: [*c]const u8,
        ) C.ra8_err_t;
        pub extern fn ra8_rsip_protected_aes_encrypt(plaintext: [*c]const u8, ciphertext: [*c]u8, len: u32) C.ra8_err_t;
        pub extern fn ra8_rsip_protected_aes_decrypt(ciphertext: [*c]const u8, plaintext: [*c]u8, len: u32) C.ra8_err_t;
        pub extern fn ra8_rsip_protected_aes_finish() C.ra8_err_t;
        pub extern fn ra8_rsip_protected_rsa_decrypt(
            wrapped_priv: [*c]const u8,
            size: rsa_size_t,
            ciphertext: [*c]const u8,
            ciphertext_len: u32,
            plaintext_out: [*c]u8,
            plaintext_cap: u32,
        ) C.ra8_err_t;
        pub extern fn ra8_rsip_protected_ecdsa_sign(
            wrapped_priv: [*c]const u8,
            curve: curve_t,
            hash: [*c]const u8,
            hash_len: u32,
            sig_out: [*c]u8,
        ) C.ra8_err_t;
    };
}
