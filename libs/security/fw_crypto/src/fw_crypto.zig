//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_crypto` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn fw_crypto_init() callconv(.c) u16;
    pub extern fn fw_psa_key_import(out_handle: *?*anyopaque, attr: ?*const anyopaque, data: [*]const u8, data_len: usize) callconv(.c) u16;
    pub extern fn fw_psa_key_destroy(handle: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_psa_hash_compute(alg: u8, input: [*]const u8, input_len: usize, out: [*]u8, out_cap: usize, out_len: *usize) callconv(.c) u16;
    pub extern fn fw_crypto_deinit() callconv(.c) u16;
    pub extern fn fw_psa_sign_hash(handle: ?*anyopaque, alg: u8, hash: ?[*]const u8, hash_len: usize, sig: ?[*]u8, sig_cap: usize, sig_len: ?*usize) callconv(.c) u16;
    pub extern fn fw_psa_verify_hash(handle: ?*anyopaque, alg: u8, hash: [*]const u8, hash_len: usize, sig: [*]const u8, sig_len: usize) callconv(.c) u16;
    pub extern fn fw_psa_aead_encrypt(handle: ?*anyopaque, alg: u8, nonce: ?[*]const u8, nonce_len: usize, aad: ?[*]const u8, aad_len: usize, plain: ?[*]const u8, plain_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) callconv(.c) u16;
    pub extern fn fw_psa_aead_decrypt(handle: ?*anyopaque, alg: u8, nonce: ?[*]const u8, nonce_len: usize, aad: ?[*]const u8, aad_len: usize, cipher: ?[*]const u8, cipher_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) callconv(.c) u16;
    pub extern fn fw_crypto_random(out: ?[*]u8, out_len: usize) callconv(.c) u16;
};
