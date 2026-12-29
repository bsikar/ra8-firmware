//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap TrustZone-aware key-slot policy manager and monotonic anti-rollback
//! epoch counter store (`RA8FW-1977`).
//!
//! Security invariants:
//! - Callers hold only opaque generational `KeyHandle`s (`slot` + `generation`);
//!   revoked or reallocated handles are permanently rejected.
//! - TrustZone isolation: `secure_only` slots reject non-secure callers;
//!   `nsc_callable` slots allow non-secure cryptographic operations through
//!   opaque handles while strictly blocking raw secret export.
//! - Every revoke, overwrite, or `zeroizeAll()` scrubs key material with
//!   `std.crypto.secureZero`.
//! - Monotonic `EpochStore` slots refuse any downgrade (`error.RollbackAttempt`).

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const XChaCha20Poly1305 = std.crypto.aead.chacha_poly.XChaCha20Poly1305;

/// Maximum key slots managed simultaneously in `KeyStore`.
pub const max_key_slots: usize = 16;

/// Maximum key material length per slot (64 bytes accommodates Ed25519 SecretKey).
pub const max_key_bytes: usize = 64;

/// Maximum independent monotonic anti-rollback epoch counters in `EpochStore`.
pub const max_epoch_slots: usize = 16;

pub const KeyStoreError = error{
    StoreFull,
    InvalidHandle,
    InvalidKeyLength,
    AccessDenied,
    PurposeNotAllowed,
    NonExportable,
    BufferTooSmall,
    CryptoFailed,
};

pub const EpochError = error{
    InvalidSlot,
    RollbackAttempt,
    BufferTooSmall,
    CorruptData,
};

/// Permitted cryptographic operations on a key slot.
pub const KeyPurpose = struct {
    pub const none: u8 = 0;
    pub const sign: u8 = 1 << 0;
    pub const verify: u8 = 1 << 1;
    pub const wrap: u8 = 1 << 2;
    pub const aead: u8 = 1 << 3;
};

/// Armv8.1-M TrustZone security domain governing who may use a key slot.
pub const SecurityDomain = enum(u8) {
    /// Accessible from both Non-Secure and Secure states.
    non_secure = 0,
    /// Strictly restricted to Secure state (`TZ-S`).
    secure_only = 1,
    /// Callable from Non-Secure state via NSC gateway without exposing raw bytes.
    nsc_callable = 2,
};

/// TrustZone execution privilege of the caller invoking `KeyStore`.
pub const CallerContext = enum(u8) {
    non_secure = 0,
    secure = 1,
};

/// Opaque generational key reference (never exposes raw key material).
pub const KeyHandle = struct {
    slot: u8,
    generation: u16,

    pub fn eql(a: KeyHandle, b: KeyHandle) bool {
        return a.slot == b.slot and a.generation == b.generation;
    }
};

/// Non-secret metadata queried via `KeyStore.describe`.
pub const KeyInfo = struct {
    handle: KeyHandle,
    domain: SecurityDomain,
    purposes: u8,
    exportable: bool,
    key_len: u8,
    active: bool,
};

const KeySlot = struct {
    occupied: bool = false,
    generation: u16 = 1,
    domain: SecurityDomain = .secure_only,
    purposes: u8 = KeyPurpose.none,
    exportable: bool = false,
    key_len: u8 = 0,
    material: [max_key_bytes]u8 = @splat(0),

    fn zeroizeMaterial(self: *KeySlot) void {
        std.crypto.secureZero(u8, &self.material);
        self.key_len = 0;
        self.purposes = KeyPurpose.none;
        self.exportable = false;
        self.occupied = false;
    }
};

/// Zero-heap TrustZone-aware key-slot policy manager.
pub const KeyStore = struct {
    slots: [max_key_slots]KeySlot = @splat(.{}),
    revocations: u32 = 0,
    denied_ops: u32 = 0,

    pub fn init() KeyStore {
        return .{};
    }

    pub fn activeCount(self: *const KeyStore) usize {
        var n: usize = 0;
        for (self.slots) |s| {
            if (s.occupied) n += 1;
        }
        return n;
    }

    /// Imports key material into a free slot and returns its opaque handle.
    /// Non-secure callers cannot create `secure_only` or `nsc_callable` slots.
    pub fn importKey(
        self: *KeyStore,
        caller: CallerContext,
        domain: SecurityDomain,
        purposes: u8,
        exportable: bool,
        material: []const u8,
    ) KeyStoreError!KeyHandle {
        if (caller == .non_secure and domain != .non_secure) {
            self.denied_ops +|= 1;
            return error.AccessDenied;
        }
        if (material.len == 0 or material.len > max_key_bytes) {
            return error.InvalidKeyLength;
        }
        if (purposes == KeyPurpose.none) {
            return error.PurposeNotAllowed;
        }

        for (&self.slots, 0..) |*slot, idx| {
            if (!slot.occupied) {
                std.crypto.secureZero(u8, &slot.material);
                @memcpy(slot.material[0..material.len], material);
                slot.key_len = @intCast(material.len);
                slot.domain = domain;
                slot.purposes = purposes;
                slot.exportable = exportable;
                slot.occupied = true;
                if (slot.generation == 0) slot.generation = 1;
                return .{
                    .slot = @intCast(idx),
                    .generation = slot.generation,
                };
            }
        }
        return error.StoreFull;
    }

    /// Imports an Ed25519 key pair (32-byte seed) into a non-exportable signing slot.
    pub fn importEd25519Seed(
        self: *KeyStore,
        caller: CallerContext,
        domain: SecurityDomain,
        seed: [Ed25519.KeyPair.seed_length]u8,
    ) KeyStoreError!KeyHandle {
        const kp = Ed25519.KeyPair.generateDeterministic(seed) catch return error.CryptoFailed;
        var sk_bytes = kp.secret_key.toBytes();
        defer std.crypto.secureZero(u8, &sk_bytes);
        return self.importKey(caller, domain, KeyPurpose.sign | KeyPurpose.verify, false, &sk_bytes);
    }

    /// Returns non-secret policy metadata for `handle`.
    pub fn describe(self: *const KeyStore, caller: CallerContext, handle: KeyHandle) KeyStoreError!KeyInfo {
        const slot = try self.resolveSlotConst(caller, handle, false);
        return .{
            .handle = handle,
            .domain = slot.domain,
            .purposes = slot.purposes,
            .exportable = slot.exportable,
            .key_len = slot.key_len,
            .active = slot.occupied,
        };
    }

    /// Exports key material only if the slot is explicitly marked `exportable`
    /// and the caller owns the slot's TrustZone domain (`nsc_callable` never exports to NS).
    pub fn exportKey(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        out: []u8,
    ) KeyStoreError![]const u8 {
        const slot = try self.resolveSlotMut(caller, handle, true);
        if (!slot.exportable) {
            self.denied_ops +|= 1;
            return error.NonExportable;
        }
        const n: usize = slot.key_len;
        if (out.len < n) return error.BufferTooSmall;
        @memcpy(out[0..n], slot.material[0..n]);
        return out[0..n];
    }

    /// Signs `msg` using an Ed25519 secret-key slot without exposing raw key bytes.
    pub fn signEd25519(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        msg: []const u8,
    ) KeyStoreError![Ed25519.Signature.encoded_length]u8 {
        const slot = try self.resolveSlotMut(caller, handle, false);
        if ((slot.purposes & KeyPurpose.sign) == 0) {
            self.denied_ops +|= 1;
            return error.PurposeNotAllowed;
        }
        if (slot.key_len != Ed25519.SecretKey.encoded_length) {
            return error.InvalidKeyLength;
        }
        var sk_bytes: [Ed25519.SecretKey.encoded_length]u8 = undefined;
        defer std.crypto.secureZero(u8, &sk_bytes);
        @memcpy(&sk_bytes, slot.material[0..Ed25519.SecretKey.encoded_length]);

        const sk = Ed25519.SecretKey.fromBytes(sk_bytes) catch return error.CryptoFailed;
        const kp = Ed25519.KeyPair.fromSecretKey(sk) catch return error.CryptoFailed;
        const sig = kp.sign(msg, null) catch return error.CryptoFailed;
        return sig.toBytes();
    }

    /// Returns ONLY the 32-byte Ed25519 public key for a signing/verifying slot.
    /// Never exports the private seed or secret half.
    pub fn publicKeyEd25519(
        self: *const KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
    ) KeyStoreError![Ed25519.PublicKey.encoded_length]u8 {
        const slot = try self.resolveSlotConst(caller, handle, false);
        if ((slot.purposes & (KeyPurpose.sign | KeyPurpose.verify)) == 0) {
            return error.PurposeNotAllowed;
        }
        var pk_bytes: [Ed25519.PublicKey.encoded_length]u8 = undefined;
        if (slot.key_len == Ed25519.PublicKey.encoded_length) {
            @memcpy(&pk_bytes, slot.material[0..32]);
        } else if (slot.key_len == Ed25519.SecretKey.encoded_length) {
            @memcpy(&pk_bytes, slot.material[32..64]);
        } else {
            return error.InvalidKeyLength;
        }
        return pk_bytes;
    }

    /// Verifies an Ed25519 signature using either a 32-byte public-key slot or
    /// the public half of a 64-byte Ed25519 secret-key slot.
    pub fn verifyEd25519(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        msg: []const u8,
        sig_bytes: [Ed25519.Signature.encoded_length]u8,
    ) KeyStoreError!bool {
        const slot = try self.resolveSlotMut(caller, handle, false);
        if ((slot.purposes & KeyPurpose.verify) == 0) {
            self.denied_ops +|= 1;
            return error.PurposeNotAllowed;
        }
        var pk_bytes: [Ed25519.PublicKey.encoded_length]u8 = undefined;
        if (slot.key_len == Ed25519.PublicKey.encoded_length) {
            @memcpy(&pk_bytes, slot.material[0..32]);
        } else if (slot.key_len == Ed25519.SecretKey.encoded_length) {
            @memcpy(&pk_bytes, slot.material[32..64]);
        } else {
            return error.InvalidKeyLength;
        }

        const pk = Ed25519.PublicKey.fromBytes(pk_bytes) catch return false;
        const sig = Ed25519.Signature.fromBytes(sig_bytes);
        sig.verify(msg, pk) catch return false;
        return true;
    }

    /// Checks whether `handle` has all bits in `required_purpose` for `caller`.
    pub fn authorize(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        required_purpose: u8,
    ) KeyStoreError!void {
        const slot = try self.resolveSlotMut(caller, handle, false);
        if ((slot.purposes & required_purpose) != required_purpose) {
            self.denied_ops +|= 1;
            return error.PurposeNotAllowed;
        }
    }

    /// Encrypts `plaintext` using a 32-byte `KeyPurpose.aead` slot via
    /// XChaCha20-Poly1305 without ever exporting raw key bytes.
    pub fn aeadEncryptXChaCha20(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        nonce: [XChaCha20Poly1305.nonce_length]u8,
        aad: []const u8,
        plaintext: []const u8,
        ciphertext_out: []u8,
        tag_out: *[XChaCha20Poly1305.tag_length]u8,
    ) KeyStoreError!void {
        if (ciphertext_out.len < plaintext.len) return error.BufferTooSmall;
        const slot = try self.resolveSlotMut(caller, handle, false);
        if ((slot.purposes & KeyPurpose.aead) == 0) {
            self.denied_ops +|= 1;
            return error.PurposeNotAllowed;
        }
        if (slot.key_len != XChaCha20Poly1305.key_length) return error.InvalidKeyLength;

        var key: [XChaCha20Poly1305.key_length]u8 = undefined;
        defer std.crypto.secureZero(u8, &key);
        @memcpy(&key, slot.material[0..XChaCha20Poly1305.key_length]);

        XChaCha20Poly1305.encrypt(ciphertext_out[0..plaintext.len], tag_out, plaintext, aad, nonce, key);
    }

    /// Authenticates and decrypts `ciphertext` using a 32-byte `KeyPurpose.aead`
    /// slot via XChaCha20-Poly1305. Scrubs `plaintext_out` on authentication failure.
    pub fn aeadDecryptXChaCha20(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        nonce: [XChaCha20Poly1305.nonce_length]u8,
        aad: []const u8,
        ciphertext: []const u8,
        tag: [XChaCha20Poly1305.tag_length]u8,
        plaintext_out: []u8,
    ) KeyStoreError!void {
        if (plaintext_out.len < ciphertext.len) return error.BufferTooSmall;
        const slot = try self.resolveSlotMut(caller, handle, false);
        if ((slot.purposes & KeyPurpose.aead) == 0) {
            self.denied_ops +|= 1;
            return error.PurposeNotAllowed;
        }
        if (slot.key_len != XChaCha20Poly1305.key_length) return error.InvalidKeyLength;

        var key: [XChaCha20Poly1305.key_length]u8 = undefined;
        defer std.crypto.secureZero(u8, &key);
        @memcpy(&key, slot.material[0..XChaCha20Poly1305.key_length]);

        XChaCha20Poly1305.decrypt(plaintext_out[0..ciphertext.len], ciphertext, tag, aad, nonce, key) catch {
            std.crypto.secureZero(u8, plaintext_out[0..ciphertext.len]);
            return error.CryptoFailed;
        };
    }

    /// Revokes `handle`, scrubs its key material with `std.crypto.secureZero`,
    /// and increments the slot generation so stale handles can never alias.
    pub fn revoke(self: *KeyStore, caller: CallerContext, handle: KeyHandle) KeyStoreError!void {
        const slot = try self.resolveSlotMut(caller, handle, true);
        slot.zeroizeMaterial();
        slot.generation = if (slot.generation == std.math.maxInt(u16)) 1 else slot.generation + 1;
        self.revocations +|= 1;
    }

    /// Zeroizes every key slot unconditionally (e.g., on tamper or factory reset).
    pub fn zeroizeAll(self: *KeyStore) void {
        for (&self.slots) |*slot| {
            slot.zeroizeMaterial();
            slot.generation = if (slot.generation == std.math.maxInt(u16)) 1 else slot.generation + 1;
        }
    }

    fn checkDomain(caller: CallerContext, domain: SecurityDomain, require_owner: bool) bool {
        if (caller == .secure) return true;
        return switch (domain) {
            .non_secure => true,
            .nsc_callable => !require_owner,
            .secure_only => false,
        };
    }

    fn resolveSlotMut(
        self: *KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        require_owner: bool,
    ) KeyStoreError!*KeySlot {
        if (handle.slot >= max_key_slots) return error.InvalidHandle;
        const slot = &self.slots[handle.slot];
        if (!slot.occupied or slot.generation != handle.generation) return error.InvalidHandle;
        if (!checkDomain(caller, slot.domain, require_owner)) {
            self.denied_ops +|= 1;
            return error.AccessDenied;
        }
        return slot;
    }

    fn resolveSlotConst(
        self: *const KeyStore,
        caller: CallerContext,
        handle: KeyHandle,
        require_owner: bool,
    ) KeyStoreError!*const KeySlot {
        if (handle.slot >= max_key_slots) return error.InvalidHandle;
        const slot = &self.slots[handle.slot];
        if (!slot.occupied or slot.generation != handle.generation) return error.InvalidHandle;
        if (!checkDomain(caller, slot.domain, require_owner)) return error.AccessDenied;
        return slot;
    }
};

/// Well-known monotonic anti-rollback epoch slot indices.
pub const EpochSlot = struct {
    pub const fwapp_floor: u8 = 0;
    pub const ota_cpu0_floor: u8 = 1;
    pub const ota_cpu1_floor: u8 = 2;
    pub const boot_manifest_floor: u8 = 3;
};

/// Zero-heap monotonic anti-rollback epoch counter bank with CRC-32 persistence.
pub const EpochStore = struct {
    const magic: [4]u8 = .{ 'R', 'A', '8', 'E' };
    const format_version: u16 = 1;
    pub const serialized_bytes: usize = 8 + (max_epoch_slots * 4) + 4;

    counters: [max_epoch_slots]u32 = @splat(0),

    pub fn get(self: *const EpochStore, slot: u8) EpochError!u32 {
        if (slot >= max_epoch_slots) return error.InvalidSlot;
        return self.counters[slot];
    }

    /// Verifies `candidate_epoch >= current_floor` without modifying the floor.
    pub fn checkFloor(self: *const EpochStore, slot: u8, candidate_epoch: u32) EpochError!void {
        const floor = try self.get(slot);
        if (candidate_epoch < floor) return error.RollbackAttempt;
    }

    /// Monotonically advances `slot` to `new_epoch`. Strictly rejects any decrement.
    pub fn advance(self: *EpochStore, slot: u8, new_epoch: u32) EpochError!void {
        const current = try self.get(slot);
        if (new_epoch < current) return error.RollbackAttempt;
        self.counters[slot] = new_epoch;
    }

    /// Serializes all 16 monotonic epoch counters with IEEE CRC-32 protection.
    pub fn serialize(self: *const EpochStore, out: []u8) EpochError![]const u8 {
        if (out.len < serialized_bytes) return error.BufferTooSmall;
        @memcpy(out[0..4], &magic);
        std.mem.writeInt(u16, out[4..6], format_version, .little);
        std.mem.writeInt(u16, out[6..8], max_epoch_slots, .little);
        for (self.counters, 0..) |val, i| {
            std.mem.writeInt(u32, out[8 + i * 4 ..][0..4], val, .little);
        }
        const crc = std.hash.Crc32.hash(out[0 .. serialized_bytes - 4]);
        std.mem.writeInt(u32, out[serialized_bytes - 4 ..][0..4], crc, .little);
        return out[0..serialized_bytes];
    }

    /// Deserializes and validates CRC-32; refuses if any slot would roll backward
    /// relative to the caller's existing in-RAM floor.
    pub fn deserializeMonotonic(self: *EpochStore, data: []const u8) EpochError!void {
        if (data.len != serialized_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &magic)) return error.CorruptData;
        if (std.mem.readInt(u16, data[4..6], .little) != format_version) return error.CorruptData;
        if (std.mem.readInt(u16, data[6..8], .little) != max_epoch_slots) return error.CorruptData;

        const expected_crc = std.mem.readInt(u32, data[serialized_bytes - 4 ..][0..4], .little);
        const actual_crc = std.hash.Crc32.hash(data[0 .. serialized_bytes - 4]);
        if (expected_crc != actual_crc) return error.CorruptData;

        var parsed: [max_epoch_slots]u32 = undefined;
        for (&parsed, 0..) |*dst, i| {
            dst.* = std.mem.readInt(u32, data[8 + i * 4 ..][0..4], .little);
            if (dst.* < self.counters[i]) return error.RollbackAttempt;
        }
        self.counters = parsed;
    }
};

test "TrustZone domain isolation, purpose enforcement, and non-exportable NSC signing" {
    var store = ks.KeyStore.init();

    // Non-secure caller cannot allocate secure_only or nsc_callable slots
    try std.testing.expectError(
        error.AccessDenied,
        store.importKey(.non_secure, .secure_only, ks.KeyPurpose.aead, false, "0123456789abcdef"),
    );
    try std.testing.expectError(
        error.AccessDenied,
        store.importKey(.non_secure, .nsc_callable, ks.KeyPurpose.sign, false, "0123456789abcdef"),
    );

    // Secure world imports a non-exportable Ed25519 key in NSC-callable domain
    const seed: [32]u8 = @splat(0x42);
    const nsc_handle = try store.importEd25519Seed(.secure, .nsc_callable, seed);

    // Non-secure caller CAN sign & verify via opaque handle without seeing raw bytes
    const msg = "RA8-NSC-TEST-MESSAGE";
    const sig = try store.signEd25519(.non_secure, nsc_handle, msg);
    try std.testing.expect(try store.verifyEd25519(.non_secure, nsc_handle, msg, sig));
    try std.testing.expect(!(try store.verifyEd25519(.non_secure, nsc_handle, "TAMPERED", sig)));

    // Non-secure caller CANNOT export or revoke an NSC-callable slot
    var out: [64]u8 = undefined;
    try std.testing.expectError(error.AccessDenied, store.exportKey(.non_secure, nsc_handle, &out));
    try std.testing.expectError(error.AccessDenied, store.revoke(.non_secure, nsc_handle));
    // Even secure caller cannot export a non-exportable key
    try std.testing.expectError(error.NonExportable, store.exportKey(.secure, nsc_handle, &out));

    // Secure-only slot completely blocks non-secure callers
    const sec_only = try store.importKey(.secure, .secure_only, ks.KeyPurpose.wrap, false, "SECRET_WRAP_KEY!");
    try std.testing.expectError(error.AccessDenied, store.authorize(.non_secure, sec_only, ks.KeyPurpose.wrap));
    try store.authorize(.secure, sec_only, ks.KeyPurpose.wrap);
    try std.testing.expectError(error.PurposeNotAllowed, store.authorize(.secure, sec_only, ks.KeyPurpose.aead));
}

test "revoke scrubs key material with secureZero and invalidates stale handles" {
    var store = ks.KeyStore.init();
    const secret = "TOP_SECRET_KEY_MATERIAL_32BYTES!";
    const h1 = try store.importKey(.secure, .secure_only, ks.KeyPurpose.aead, true, secret);

    var exported: [32]u8 = undefined;
    const got = try store.exportKey(.secure, h1, &exported);
    try std.testing.expectEqualStrings(secret, got);

    // Revoke wipes slot bytes to zero and bumps generation
    try store.revoke(.secure, h1);
    for (store.slots[h1.slot].material) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }
    try std.testing.expectError(error.InvalidHandle, store.describe(.secure, h1));

    // Reallocating the same slot produces a higher generation; old handle still rejected!
    const h2 = try store.importKey(.secure, .secure_only, ks.KeyPurpose.aead, false, "NEW_KEY_16BYTES!");
    try std.testing.expectEqual(h1.slot, h2.slot);
    try std.testing.expect(h2.generation != h1.generation);
    try std.testing.expectError(error.InvalidHandle, store.describe(.secure, h1));
    _ = try store.describe(.secure, h2);

    // zeroizeAll wipes every slot cleanly
    store.zeroizeAll();
    try std.testing.expectEqual(@as(usize, 0), store.activeCount());
    for (store.slots) |slot| {
        for (slot.material) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "EpochStore enforces strict monotonicity and CRC-32 anti-rollback persistence" {
    var epochs: ks.EpochStore = .{};
    try epochs.advance(ks.EpochSlot.fwapp_floor, 5);
    try epochs.advance(ks.EpochSlot.ota_cpu0_floor, 12);

    try std.testing.expectEqual(@as(u32, 5), try epochs.get(ks.EpochSlot.fwapp_floor));
    try epochs.checkFloor(ks.EpochSlot.fwapp_floor, 5);
    try epochs.checkFloor(ks.EpochSlot.fwapp_floor, 6);
    try std.testing.expectError(error.RollbackAttempt, epochs.checkFloor(ks.EpochSlot.fwapp_floor, 4));
    try std.testing.expectError(error.RollbackAttempt, epochs.advance(ks.EpochSlot.fwapp_floor, 4));

    // Serialize & restore into fresh EpochStore
    var buf: [ks.EpochStore.serialized_bytes]u8 = undefined;
    const raw = try epochs.serialize(&buf);

    var restored: ks.EpochStore = .{};
    try restored.deserializeMonotonic(raw);
    try std.testing.expectEqual(@as(u32, 5), try restored.get(ks.EpochSlot.fwapp_floor));
    try std.testing.expectEqual(@as(u32, 12), try restored.get(ks.EpochSlot.ota_cpu0_floor));

    // Single bit flip rejected as CorruptData
    var bad: [ks.EpochStore.serialized_bytes]u8 = undefined;
    @memcpy(&bad, raw);
    bad[12] ^= 0x80;
    try std.testing.expectError(error.CorruptData, restored.deserializeMonotonic(&bad));

    // Deserializing an older snapshot into a store with higher epochs fails with RollbackAttempt!
    try restored.advance(ks.EpochSlot.ota_cpu0_floor, 15);
    try std.testing.expectError(error.RollbackAttempt, restored.deserializeMonotonic(raw));
}

const sec = @import("root.zig");
const ks = sec.keystore;
