//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `fw_crypto` (zero `export fn` / `extern fn`).

pub const facade = @import("internal/facade.zig");
pub const fake = @import("internal/fake.zig");
pub const guard = @import("internal/guard.zig");
pub const pool = @import("internal/pool.zig");
pub const vocab = @import("internal/vocab.zig");
pub const psa = @import("psa_crypto.zig");

pub const Slot = pool.Slot;
pub const KeyAttr = vocab.KeyAttr;
pub const Alg = vocab.Alg;

/// Compatibility wrapper namespace (pure Zig, zero C-ABI indirection).
pub const abi = struct {
    pub fn fw_crypto_init() u16 {
        return psa.fw_crypto_init();
    }
    pub fn fw_crypto_deinit() u16 {
        return psa.fw_crypto_deinit();
    }
    pub fn fw_psa_key_import(out_handle: ?*?*anyopaque, attr: ?*const anyopaque, data: ?[*]const u8, data_len: usize) u16 {
        return psa.fw_psa_key_import(@ptrCast(@alignCast(out_handle)), @ptrCast(@alignCast(attr)), data, data_len);
    }
    fn castHandle(h: ?*anyopaque) ?*Slot {
        const ptr = h orelse return null;
        if (@intFromPtr(ptr) % @alignOf(Slot) != 0) return null;
        return @ptrCast(@alignCast(ptr));
    }
    pub fn fw_psa_key_destroy(handle: ?*anyopaque) u16 {
        return psa.fw_psa_key_destroy(castHandle(handle));
    }
    pub fn fw_psa_hash_compute(alg: u8, input: ?[*]const u8, input_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) u16 {
        return psa.fw_psa_hash_compute(@fromBackingInt(alg), input, input_len, out, out_cap, out_len);
    }
    pub fn fw_psa_sign_hash(handle: ?*anyopaque, alg: u8, hash: ?[*]const u8, hash_len: usize, sig: ?[*]u8, sig_cap: usize, sig_len: ?*usize) u16 {
        return psa.fw_psa_sign_hash(castHandle(handle), @fromBackingInt(alg), hash, hash_len, sig, sig_cap, sig_len);
    }
    pub fn fw_psa_verify_hash(handle: ?*anyopaque, alg: u8, hash: ?[*]const u8, hash_len: usize, sig: ?[*]const u8, sig_len: usize) u16 {
        return psa.fw_psa_verify_hash(castHandle(handle), @fromBackingInt(alg), hash, hash_len, sig, sig_len);
    }
    pub fn fw_psa_aead_encrypt(handle: ?*anyopaque, alg: u8, nonce: ?[*]const u8, nonce_len: usize, aad: ?[*]const u8, aad_len: usize, plain: ?[*]const u8, plain_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) u16 {
        return psa.fw_psa_aead_encrypt(castHandle(handle), @fromBackingInt(alg), nonce, nonce_len, aad, aad_len, plain, plain_len, out, out_cap, out_len);
    }
    pub fn fw_psa_aead_decrypt(handle: ?*anyopaque, alg: u8, nonce: ?[*]const u8, nonce_len: usize, aad: ?[*]const u8, aad_len: usize, cipher: ?[*]const u8, cipher_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) u16 {
        return psa.fw_psa_aead_decrypt(castHandle(handle), @fromBackingInt(alg), nonce, nonce_len, aad, aad_len, cipher, cipher_len, out, out_cap, out_len);
    }
    pub fn fw_crypto_random(out: ?[*]u8, out_len: usize) u16 {
        return psa.fw_crypto_random(out, out_len);
    }
};
