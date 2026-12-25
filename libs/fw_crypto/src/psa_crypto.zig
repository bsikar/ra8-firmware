//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `fw_crypto` over the Zig implementation
//! behind it. This is the only file that speaks in raw pointers: it turns
//! each `(ptr, len)` pair into a slice, preserves the "null out the output
//! first" ordering, and hands the rest to `internal/facade.zig`.

const facade = @import("internal/facade.zig");
const fake = @import("internal/fake.zig");
const pool = @import("internal/pool.zig");
const vocab = @import("internal/vocab.zig");

const Err = vocab.Err;
const Limits = vocab.Limits;
const Slot = pool.Slot;

comptime {
    // `fw_psa_key_attr_t` is `{ uint8_t, uint8_t, uint32_t }` in the header.
    if (@sizeOf(vocab.KeyAttr) != 8) @compileError("fw_psa_key_attr_t must be 8 bytes");
    if (@alignOf(vocab.KeyAttr) != 4) @compileError("fw_psa_key_attr_t must be 4-aligned");
    if (@offsetOf(vocab.KeyAttr, "usage") != 4) @compileError("usage must sit at offset 4");
}

/// An empty slice that is still non-null, for the `(NULL, 0)` arguments the
/// C contract accepts. Only for a pointer the membrane has already refused
/// when null, or one whose length the guards check on its own.
fn span(ptr: ?[*]const u8, len: usize) []const u8 {
    const base = ptr orelse return &[_]u8{};
    return base[0..len];
}

/// The caller's `(ptr, len)` for a buffer the contract lets be absent. `(NULL,
/// 0)` is the empty slice; `(NULL, n)` with n != 0 is null, so the caller can
/// refuse it here. Building an empty slice for it would hand the guards a zero
/// length, and their `NULL && len != 0` check would never fire.
fn optionalSpan(ptr: ?[*]const u8, len: usize) ?[]const u8 {
    if (ptr) |base| return base[0..len];
    return if (len == 0) &[_]u8{} else null;
}

fn spanMut(ptr: ?[*]u8, len: usize) []u8 {
    const base = ptr orelse return &[_]u8{};
    return base[0..len];
}

export fn fw_crypto_init() u16 {
    return facade.init();
}

export fn fw_crypto_deinit() u16 {
    return facade.deinit();
}

export fn fw_psa_key_import(
    out_handle: ?*?*Slot,
    attr: ?*const vocab.KeyAttr,
    data: ?[*]const u8,
    data_len: usize,
) u16 {
    const slot_out = out_handle orelse return Err.invalid_arg;
    slot_out.* = null;
    const key_attr = attr orelse return Err.invalid_arg;
    const key_data = data orelse return Err.invalid_arg;

    var slot: *Slot = undefined;
    const status = facade.keyImport(key_attr, key_data[0..data_len], &slot);
    if (status != Err.ok) return status;
    slot_out.* = slot;
    return Err.ok;
}

export fn fw_psa_key_destroy(handle: ?*Slot) u16 {
    return facade.keyDestroy(handle);
}

export fn fw_psa_hash_compute(
    alg: vocab.Alg,
    input: ?[*]const u8,
    input_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) u16 {
    const written = out_len orelse return Err.invalid_arg;
    written.* = 0;
    const out_ptr = out orelse return Err.invalid_arg;
    const message = optionalSpan(input, input_len) orelse return Err.invalid_arg;
    return facade.hashCompute(
        alg,
        message,
        input != null,
        out_ptr[0..out_cap],
        written,
    );
}

export fn fw_psa_sign_hash(
    handle: ?*Slot,
    alg: vocab.Alg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]u8,
    sig_cap: usize,
    sig_len: ?*usize,
) u16 {
    const written = sig_len orelse return Err.invalid_arg;
    written.* = 0;
    const hash_ptr = hash orelse return Err.invalid_arg;
    const sig_ptr = sig orelse return Err.invalid_arg;
    return facade.signHash(handle, alg, hash_ptr[0..hash_len], sig_ptr[0..sig_cap], written);
}

export fn fw_psa_verify_hash(
    handle: ?*Slot,
    alg: vocab.Alg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]const u8,
    sig_len: usize,
) u16 {
    const hash_ptr = hash orelse return Err.invalid_arg;
    const sig_ptr = sig orelse return Err.invalid_arg;
    return facade.verifyHash(handle, alg, hash_ptr[0..hash_len], sig_ptr[0..sig_len]);
}

export fn fw_psa_aead_encrypt(
    handle: ?*Slot,
    alg: vocab.Alg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    plain: ?[*]const u8,
    plain_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) u16 {
    const written = out_len orelse return Err.invalid_arg;
    written.* = 0;
    const nonce_ptr = nonce orelse return Err.invalid_arg;
    const out_ptr = out orelse return Err.invalid_arg;
    const plain_text = optionalSpan(plain, plain_len) orelse return Err.invalid_arg;
    const assoc = optionalSpan(aad, aad_len) orelse return Err.invalid_arg;
    return facade.aeadEncrypt(
        handle,
        alg,
        nonce_ptr[0..nonce_len],
        assoc,
        aad != null,
        plain_text,
        plain != null,
        out_ptr[0..out_cap],
        written,
    );
}

export fn fw_psa_aead_decrypt(
    handle: ?*Slot,
    alg: vocab.Alg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    cipher: ?[*]const u8,
    cipher_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) u16 {
    const written = out_len orelse return Err.invalid_arg;
    written.* = 0;
    const nonce_ptr = nonce orelse return Err.invalid_arg;
    const cipher_ptr = cipher orelse return Err.invalid_arg;
    const assoc = optionalSpan(aad, aad_len) orelse return Err.invalid_arg;
    return facade.aeadDecrypt(
        handle,
        alg,
        nonce_ptr[0..nonce_len],
        assoc,
        aad != null,
        cipher_ptr[0..cipher_len],
        spanMut(out, out_cap),
        out != null,
        written,
    );
}

export fn fw_crypto_random(out: ?[*]u8, out_len: usize) u16 {
    const out_ptr = out orelse return Err.invalid_arg;
    return facade.random(out_ptr[0..out_len]);
}

/// Still published because `fw_crypto_internal.h` declares it for the
/// off-target build and the security suite compiles against that header.
pub fn fw_psa_fake_sha256_oneshot(
    input: ?[*]const u8,
    input_len: usize,
    out: *[Limits.sha256_len]u8,
) void {
    fake.sha256(span(input, input_len), out);
}
