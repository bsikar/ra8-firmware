//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The facade proper: module state, the order in which checks run, and the
//! hand-off to whichever backend the build selected. Everything here works
//! in slices; the membrane above converts raw pointers, and the backend
//! below owns the actual crypto.

const build_config = @import("build_config");
const guard = @import("guard.zig");
const pool = @import("pool.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Limits = vocab.Limits;

/// The C chose its crypto with `#ifdef RA8_OFF_TARGET`; this is the same
/// switch. Only the taken arm is analysed, so a host build never reaches the
/// pure-Zig PSA Crypto backend (`backend_psa.zig`).
const backend = if (build_config.off_target)
    @import("backend_fake.zig")
else
    @import("backend_psa.zig");

const Slot = pool.Slot;

var state: pool.Pool = .{};

fn view(slot: ?*const Slot) ?guard.SlotView {
    const live = slot orelse return null;
    if (!state.owns(live)) return null;
    return .{ .usage = live.attr.usage };
}

fn releaseOne(_: void, slot: *Slot) void {
    backend.destroyKey(slot);
}

pub fn init() u16 {
    if (state.initialized) return Err.exists;
    const status = backend.init();
    if (status != Err.ok) return status;
    state.reset();
    state.initialized = true;
    return Err.ok;
}

pub fn deinit() u16 {
    if (!state.initialized) return Err.not_initialized;
    state.releaseAll({}, releaseOne);
    backend.deinit();
    state.initialized = false;
    return Err.ok;
}

pub fn keyImport(attr: *const vocab.KeyAttr, data: []const u8, out: **Slot) u16 {
    const check = guard.keyImport(state.initialized, attr, data.len, true);
    if (check != Err.ok) return check;

    const slot = state.alloc() orelse return Err.no_mem;
    const imported = backend.importKey(slot, attr, data);
    if (imported != Err.ok) {
        slot.clear();
        return imported;
    }

    slot.in_use = true;
    slot.attr = attr.*;
    if (build_config.off_target) {
        @memcpy(slot.key[0..data.len], data);
    }
    slot.key_len = data.len;
    out.* = slot;
    return Err.ok;
}

pub fn keyDestroy(handle: ?*Slot) u16 {
    if (!state.initialized) return Err.not_initialized;
    const slot = handle orelse return Err.invalid_arg;
    if (!state.owns(slot)) return Err.invalid_arg;
    backend.destroyKey(slot);
    slot.clear();
    return Err.ok;
}

pub fn hashCompute(alg: vocab.Alg, input: []const u8, input_present: bool, out: []u8, out_len: *usize) u16 {
    const check = guard.hashCompute(state.initialized, alg, input_present, input.len, out.len);
    if (check != Err.ok) return check;
    const status = backend.hash(input, out);
    if (status != Err.ok) return status;
    out_len.* = Limits.sha256_len;
    return Err.ok;
}

pub fn signHash(
    handle: ?*const Slot,
    alg: vocab.Alg,
    digest: []const u8,
    signature: []u8,
    out_len: *usize,
) u16 {
    const check = guard.hashOperation(state.initialized, view(handle), alg, digest.len, vocab.Usage.sign);
    if (check != Err.ok) return check;
    if (signature.len < Limits.sha256_len) return Err.invalid_size;
    const slot = handle orelse return Err.invalid_arg;
    return backend.signHash(slot, digest, signature, out_len);
}

pub fn verifyHash(
    handle: ?*const Slot,
    alg: vocab.Alg,
    digest: []const u8,
    signature: []const u8,
) u16 {
    const check = guard.hashOperation(state.initialized, view(handle), alg, digest.len, vocab.Usage.verify);
    if (check != Err.ok) return check;
    const slot = handle orelse return Err.invalid_arg;
    return backend.verifyHash(slot, digest, signature);
}

pub fn aeadEncrypt(
    handle: ?*const Slot,
    alg: vocab.Alg,
    nonce: []const u8,
    aad: []const u8,
    aad_present: bool,
    plain: []const u8,
    plain_present: bool,
    out: []u8,
    out_len: *usize,
) u16 {
    const check = guard.aeadEncrypt(
        state.initialized,
        view(handle),
        alg,
        nonce.len,
        aad_present,
        aad.len,
        plain_present,
        plain.len,
        out.len,
    );
    if (check != Err.ok) return check;
    const slot = handle orelse return Err.invalid_arg;
    return backend.aeadEncrypt(slot, nonce, aad, plain, out, out_len);
}

pub fn aeadDecrypt(
    handle: ?*const Slot,
    alg: vocab.Alg,
    nonce: []const u8,
    aad: []const u8,
    aad_present: bool,
    cipher: []const u8,
    out: []u8,
    out_present: bool,
    out_len: *usize,
) u16 {
    const plan = guard.aeadDecrypt(
        state.initialized,
        view(handle),
        alg,
        nonce.len,
        aad_present,
        aad.len,
        cipher.len,
        out_present,
        out.len,
    );
    const plain_len = switch (plan) {
        .reject => |status| return status,
        .accept => |len| len,
    };
    const slot = handle orelse return Err.invalid_arg;
    return backend.aeadDecrypt(slot, nonce, aad, cipher, out, plain_len, out_len);
}

pub fn random(out: []u8) u16 {
    const check = guard.random(state.initialized, out.len);
    if (check != Err.ok) return check;
    return backend.random(out);
}

/// Test-only: drop all state so each host case starts from a cold module.
fn resetForTest() void {
    state = .{};
}

const std = @import("std");

test {
    _ = @import("fake.zig");
    _ = @import("pool.zig");
    _ = @import("guard.zig");
    _ = @import("psa_map.zig");
}

const ok: u16 = 0;
const no_mem: u16 = 0x102;
const invalid_arg: u16 = 0x103;
const invalid_size: u16 = 0x105;
const exists: u16 = 0x10C;
const not_initialized: u16 = 0x10F;
const crc_mismatch: u16 = 0x405;

fn attrFor(usage: u32) @FieldType(Slot, "attr") {
    return .{ .type = .aes, .alg = .aes_gcm, .usage = usage };
}

fn freshInit() !void {
    resetForTest();
    try std.testing.expectEqual(ok, init());
}

fn importKey(usage: u32, material: []const u8) !*Slot {
    const a = attrFor(usage);
    var slot: *Slot = undefined;
    try std.testing.expectEqual(ok, keyImport(&a, material, &slot));
    return slot;
}

test "init succeeds once and reports exists on a second call" {
    try freshInit();
    try std.testing.expectEqual(exists, init());
}

test "deinit before init is not initialized" {
    resetForTest();
    try std.testing.expectEqual(not_initialized, deinit());
}

test "init after deinit succeeds again" {
    try freshInit();
    try std.testing.expectEqual(ok, deinit());
    try std.testing.expectEqual(ok, init());
}

test "every entry point refuses an uninitialised module" {
    resetForTest();
    var written: usize = 0;
    var out: [64]u8 = undefined;
    const a = attrFor(0x04);
    var slot: *Slot = undefined;
    try std.testing.expectEqual(not_initialized, keyImport(&a, "key", &slot));
    try std.testing.expectEqual(not_initialized, keyDestroy(null));
    try std.testing.expectEqual(not_initialized, hashCompute(.sha_256, "x", true, &out, &written));
    try std.testing.expectEqual(not_initialized, random(out[0..8]));
}

test "an imported key comes back as a live handle" {
    try freshInit();
    const slot = try importKey(0x04, "0123456789abcdef");
    try std.testing.expect(slot.in_use);
    try std.testing.expectEqualSlices(u8, "0123456789abcdef", slot.material());
}

test "the pool runs out after sixteen keys" {
    try freshInit();
    for (0..16) |_| _ = try importKey(0x04, "k");
    const a = attrFor(0x04);
    var slot: *Slot = undefined;
    try std.testing.expectEqual(no_mem, keyImport(&a, "k", &slot));
}

test "destroying a key returns its slot to the pool" {
    try freshInit();
    var held: *Slot = undefined;
    for (0..16) |i| {
        const slot = try importKey(0x04, "k");
        if (i == 0) held = slot;
    }
    const a = attrFor(0x04);
    var overflow: *Slot = undefined;
    try std.testing.expectEqual(no_mem, keyImport(&a, "k", &overflow));

    try std.testing.expectEqual(ok, keyDestroy(held));
    try std.testing.expectEqual(ok, keyImport(&a, "k", &overflow));
    try std.testing.expectEqual(held, overflow);
}

test "destroy rejects null and a slot-shaped address outside the pool" {
    try freshInit();
    try std.testing.expectEqual(invalid_arg, keyDestroy(null));
    // A well-formed slot that simply is not one of ours, which is what the
    // security suite hands in when it casts a stack address to the handle.
    var stray: Slot = std.mem.zeroes(Slot);
    stray.in_use = true;
    try std.testing.expectEqual(invalid_arg, keyDestroy(&stray));
}

test "destroy twice is rejected the second time" {
    try freshInit();
    const slot = try importKey(0x04, "key");
    try std.testing.expectEqual(ok, keyDestroy(slot));
    try std.testing.expectEqual(invalid_arg, keyDestroy(slot));
}

test "deinit releases every live key" {
    try freshInit();
    const slot = try importKey(0x04, "key");
    try std.testing.expectEqual(ok, deinit());
    try std.testing.expect(!slot.in_use);
}

test "hash writes a 32 byte digest" {
    try freshInit();
    var out: [32]u8 = undefined;
    var written: usize = 0;
    try std.testing.expectEqual(ok, hashCompute(.sha_256, "abc", true, &out, &written));
    try std.testing.expectEqual(@as(usize, 32), written);

    var reference: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("abc", &reference, .{});
    try std.testing.expectEqualSlices(u8, &reference, &out);
}

test "sign then verify round-trips" {
    try freshInit();
    const signer = try importKey(0x01 | 0x02, "signing-key");
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("message", &digest, .{});

    var signature: [96]u8 = undefined;
    var written: usize = 0;
    try std.testing.expectEqual(
        ok,
        signHash(signer, .ecdsa_sha_256, &digest, &signature, &written),
    );
    try std.testing.expectEqual(@as(usize, 32), written);
    try std.testing.expectEqual(
        ok,
        verifyHash(signer, .ecdsa_sha_256, &digest, signature[0..written]),
    );
}

test "verify rejects a flipped signature bit and a wrong digest" {
    try freshInit();
    const signer = try importKey(0x01 | 0x02, "signing-key");
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("message", &digest, .{});
    var signature: [96]u8 = undefined;
    var written: usize = 0;
    _ = signHash(signer, .ecdsa_sha_256, &digest, &signature, &written);

    signature[0] ^= 0x01;
    try std.testing.expectEqual(
        crc_mismatch,
        verifyHash(signer, .ecdsa_sha_256, &digest, signature[0..written]),
    );
    signature[0] ^= 0x01;

    var other: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash("другое", &other, .{});
    try std.testing.expectEqual(
        crc_mismatch,
        verifyHash(signer, .ecdsa_sha_256, &other, signature[0..written]),
    );
}

test "aead round-trips through the facade" {
    try freshInit();
    const key = try importKey(0x04 | 0x08, "aead-key");
    const nonce = "0123456789ab";
    const plain = "attack at dawn";

    var sealed: [plain.len + 16]u8 = undefined;
    var written: usize = 0;
    try std.testing.expectEqual(
        ok,
        aeadEncrypt(key, .aes_gcm, nonce, "aad", true, plain, true, &sealed, &written),
    );
    try std.testing.expectEqual(@as(usize, plain.len + 16), written);

    var opened: [plain.len]u8 = undefined;
    var recovered: usize = 0;
    try std.testing.expectEqual(
        ok,
        aeadDecrypt(key, .aes_gcm, nonce, "aad", true, &sealed, &opened, true, &recovered),
    );
    try std.testing.expectEqual(@as(usize, plain.len), recovered);
    try std.testing.expectEqualSlices(u8, plain, &opened);
}

test "aead decrypt rejects a tampered ciphertext" {
    try freshInit();
    const key = try importKey(0x04 | 0x08, "aead-key");
    const nonce = "0123456789ab";
    const plain = "attack at dawn";
    var sealed: [plain.len + 16]u8 = undefined;
    var written: usize = 0;
    _ = aeadEncrypt(key, .aes_gcm, nonce, "aad", true, plain, true, &sealed, &written);
    sealed[2] ^= 0xFF;

    var opened: [plain.len]u8 = undefined;
    var recovered: usize = 0;
    try std.testing.expectEqual(
        crc_mismatch,
        aeadDecrypt(key, .aes_gcm, nonce, "aad", true, &sealed, &opened, true, &recovered),
    );
}

test "aead enforces the usage bits" {
    try freshInit();
    const sealer = try importKey(0x04, "k");
    const nonce = "0123456789ab";
    var sealed: [16]u8 = undefined;
    var written: usize = 0;
    try std.testing.expectEqual(
        ok,
        aeadEncrypt(sealer, .aes_gcm, nonce, "", true, "", true, &sealed, &written),
    );
    var opened: [0]u8 = undefined;
    var recovered: usize = 0;
    try std.testing.expectEqual(
        invalid_arg,
        aeadDecrypt(sealer, .aes_gcm, nonce, "", true, &sealed, &opened, true, &recovered),
    );
}

test "random fills the buffer and advances" {
    try freshInit();
    var a: [32]u8 = undefined;
    var b: [32]u8 = undefined;
    try std.testing.expectEqual(ok, random(&a));
    try std.testing.expectEqual(ok, random(&b));
    try std.testing.expect(!std.mem.eql(u8, &a, &b));
}

test "random refuses a zero-length request" {
    try freshInit();
    var out: [1]u8 = undefined;
    try std.testing.expectEqual(invalid_size, random(out[0..0]));
}
