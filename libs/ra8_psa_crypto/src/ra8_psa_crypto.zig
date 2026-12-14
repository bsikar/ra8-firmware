//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_psa_crypto` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_psa_crypto_init() callconv(.c) u16;
    pub extern fn ra8_psa_key_import(out_handle: *?*anyopaque, attr: ?*const anyopaque, data: [*]const u8, data_len: usize) callconv(.c) u16;
    pub extern fn ra8_psa_key_destroy(handle: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_psa_hash_compute(alg: u8, input: [*]const u8, input_len: usize, out: [*]u8, out_cap: usize, out_len: *usize) callconv(.c) u16;
    pub extern fn ra8_psa_verify_hash(handle: ?*anyopaque, alg: u8, hash: [*]const u8, hash_len: usize, sig: [*]const u8, sig_len: usize) callconv(.c) u16;
};
