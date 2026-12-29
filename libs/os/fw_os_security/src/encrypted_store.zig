//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap XChaCha20-Poly1305 AEAD encrypted credential and secret store
//! protecting Wi-Fi PSKs, KOSync credentials, and OPDS tokens at rest (`RA8FW-1977`).
//!
//! Security invariants:
//! - 24-byte nonces combine a strictly monotonic `u64` counter `[0..8]` with a
//!   16-byte fresh CSPRNG salt `[8..24]`, preventing nonce reuse across updates.
//! - Associated data (AAD) binds `(magic, version, slot_idx, key_handle, epoch,
//!   entry_name)` so ciphertext cannot be transplanted across entries or epochs.
//! - Encryption and decryption run through opaque `keystore.KeyHandle`s without
//!   ever exporting raw key bytes.
//! - Every delete, overwrite, failure, or `zeroizeAll()` scrubs buffers with
//!   `std.crypto.secureZero`.

const std = @import("std");
const XChaCha20Poly1305 = std.crypto.aead.chacha_poly.XChaCha20Poly1305;
const keystore = @import("keystore.zig");

pub const max_secret_entries: usize = 16;
pub const max_name_len: usize = 32;
pub const max_secret_len: usize = 128;

pub const SecretStoreError = error{
    StoreFull,
    NotFound,
    InvalidName,
    SecretTooLarge,
    BufferTooSmall,
    EntropyFailed,
    AccessDenied,
    AuthenticationFailed,
    CorruptData,
    RollbackAttempt,
};

/// Pure-Zig CSPRNG entropy trait (backed by hardware TRNG/RSIP on RA8P1).
pub const EntropySource = struct {
    ptr: *anyopaque,
    fill: *const fn (ctx: *anyopaque, dst: []u8) bool,
};

/// Single encrypted credential slot inside `EncryptedSecretStore`.
pub const EncryptedEntry = struct {
    occupied: bool = false,
    slot_index: u8 = 0,
    name_len: u8 = 0,
    secret_len: u16 = 0,
    key_slot: u8 = 0,
    key_generation: u16 = 0,
    key_epoch: u32 = 0,
    name: [max_name_len]u8 = @splat(0),
    nonce: [XChaCha20Poly1305.nonce_length]u8 = @splat(0),
    tag: [XChaCha20Poly1305.tag_length]u8 = @splat(0),
    ciphertext: [max_secret_len]u8 = @splat(0),

    pub fn nameSlice(self: *const EncryptedEntry) []const u8 {
        return self.name[0..@min(@as(usize, self.name_len), max_name_len)];
    }

    pub fn zeroize(self: *EncryptedEntry) void {
        std.crypto.secureZero(u8, &self.name);
        std.crypto.secureZero(u8, &self.nonce);
        std.crypto.secureZero(u8, &self.tag);
        std.crypto.secureZero(u8, &self.ciphertext);
        self.occupied = false;
        self.name_len = 0;
        self.secret_len = 0;
        self.key_slot = 0;
        self.key_generation = 0;
        self.key_epoch = 0;
    }
};

/// Zero-heap XChaCha20-Poly1305 AEAD encrypted credential store.
pub const EncryptedSecretStore = struct {
    const magic: [4]u8 = .{ 'R', 'A', '8', 'S' };
    const format_version: u16 = 1;
    const header_bytes: usize = 16; // magic:4, ver:2, count:2, nonce_counter:8
    const entry_wire_bytes: usize = 12 + max_name_len + XChaCha20Poly1305.nonce_length + XChaCha20Poly1305.tag_length + max_secret_len;
    const footer_bytes: usize = 4;
    pub const max_serialized_bytes: usize = header_bytes + (max_secret_entries * entry_wire_bytes) + footer_bytes;

    entries: [max_secret_entries]EncryptedEntry = @splat(.{}),
    nonce_counter: u64 = 0,
    auth_failures: u32 = 0,

    pub fn init() EncryptedSecretStore {
        return .{};
    }

    pub fn count(self: *const EncryptedSecretStore) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.occupied) n += 1;
        }
        return n;
    }

    pub fn contains(self: *const EncryptedSecretStore, name: []const u8) bool {
        return self.findConst(name) != null;
    }

    /// Encrypts and stores `plaintext` under `name` using a monotonic nonce,
    /// 16-byte CSPRNG salt, and full AAD binding `(slot, key_handle, epoch, name)`.
    pub fn put(
        self: *EncryptedSecretStore,
        ks: *keystore.KeyStore,
        caller: keystore.CallerContext,
        key_handle: keystore.KeyHandle,
        key_epoch: u32,
        entropy: EntropySource,
        name: []const u8,
        plaintext: []const u8,
    ) SecretStoreError!void {
        if (name.len == 0 or name.len > max_name_len) return error.InvalidName;
        if (plaintext.len > max_secret_len) return error.SecretTooLarge;

        const dst_idx = self.findOrAllocateSlot(name) orelse return error.StoreFull;

        // Advance monotonic nonce counter fail-closed (never wrap or panic).
        const next_nonce = std.math.add(u64, self.nonce_counter, 1) catch return error.EntropyFailed;
        self.nonce_counter = next_nonce;
        var nonce: [XChaCha20Poly1305.nonce_length]u8 = undefined;
        std.mem.writeInt(u64, nonce[0..8], self.nonce_counter, .little);
        if (!entropy.fill(entropy.ptr, nonce[8..24])) {
            return error.EntropyFailed;
        }

        var aad_buf: [16 + max_name_len]u8 = undefined;
        const aad = buildAad(&aad_buf, @intCast(dst_idx), key_handle, key_epoch, name);

        var ct_buf: [max_secret_len]u8 = @splat(0);
        defer std.crypto.secureZero(u8, &ct_buf);
        var tag: [XChaCha20Poly1305.tag_length]u8 = undefined;

        ks.aeadEncryptXChaCha20(
            caller,
            key_handle,
            nonce,
            aad,
            plaintext,
            ct_buf[0..plaintext.len],
            &tag,
        ) catch |err| switch (err) {
            error.AccessDenied, error.PurposeNotAllowed, error.InvalidHandle => return error.AccessDenied,
            else => return error.AuthenticationFailed,
        };

        // Scrub any previous secret in this slot before committing the new ciphertext.
        var slot = &self.entries[dst_idx];
        slot.zeroize();
        slot.occupied = true;
        slot.slot_index = @intCast(dst_idx);
        slot.name_len = @intCast(name.len);
        slot.secret_len = @intCast(plaintext.len);
        slot.key_slot = key_handle.slot;
        slot.key_generation = key_handle.generation;
        slot.key_epoch = key_epoch;
        @memcpy(slot.name[0..name.len], name);
        slot.nonce = nonce;
        slot.tag = tag;
        @memcpy(slot.ciphertext[0..plaintext.len], ct_buf[0..plaintext.len]);
    }

    /// Authenticates and decrypts the secret stored under `name` into `out`.
    /// Any tamper in ciphertext, tag, nonce, slot, epoch, or name fails with
    /// `error.AuthenticationFailed` and scrubs `out`.
    pub fn get(
        self: *EncryptedSecretStore,
        ks: *keystore.KeyStore,
        caller: keystore.CallerContext,
        key_handle: keystore.KeyHandle,
        name: []const u8,
        out: []u8,
    ) SecretStoreError![]const u8 {
        const slot_idx = self.findIndex(name) orelse return error.NotFound;
        const entry = &self.entries[slot_idx];
        const slen: usize = entry.secret_len;
        if (slen > max_secret_len) return error.CorruptData;
        if (out.len < slen) return error.BufferTooSmall;
        if (entry.slot_index != slot_idx) {
            std.crypto.secureZero(u8, out[0..slen]);
            self.auth_failures +|= 1;
            return error.AuthenticationFailed;
        }

        var aad_buf: [16 + max_name_len]u8 = undefined;
        const aad = buildAad(&aad_buf, @intCast(slot_idx), key_handle, entry.key_epoch, entry.nameSlice());

        ks.aeadDecryptXChaCha20(
            caller,
            key_handle,
            entry.nonce,
            aad,
            entry.ciphertext[0..slen],
            entry.tag,
            out[0..slen],
        ) catch |err| switch (err) {
            error.AccessDenied, error.PurposeNotAllowed, error.InvalidHandle => {
                std.crypto.secureZero(u8, out[0..slen]);
                return error.AccessDenied;
            },
            else => {
                std.crypto.secureZero(u8, out[0..slen]);
                self.auth_failures +|= 1;
                return error.AuthenticationFailed;
            },
        };

        return out[0..slen];
    }

    /// Deletes and zeroizes the encrypted entry named `name`.
    pub fn delete(self: *EncryptedSecretStore, name: []const u8) bool {
        if (self.findIndex(name)) |idx| {
            self.entries[idx].zeroize();
            return true;
        }
        return false;
    }

    /// Securely wipes every encrypted slot (e.g., on factory reset).
    pub fn zeroizeAll(self: *EncryptedSecretStore) void {
        for (&self.entries) |*e| e.zeroize();
    }

    /// Serializes all occupied encrypted entries + monotonic `nonce_counter`
    /// with a trailing IEEE CRC-32 for flash/NOR persistence.
    pub fn serialize(self: *const EncryptedSecretStore, out: []u8) SecretStoreError![]const u8 {
        const n = self.count();
        const total = header_bytes + n * entry_wire_bytes + footer_bytes;
        if (out.len < total) return error.BufferTooSmall;

        @memcpy(out[0..4], &magic);
        std.mem.writeInt(u16, out[4..6], format_version, .little);
        std.mem.writeInt(u16, out[6..8], @intCast(n), .little);
        std.mem.writeInt(u64, out[8..16], self.nonce_counter, .little);

        var pos: usize = header_bytes;
        for (self.entries) |e| {
            if (!e.occupied) continue;
            out[pos] = e.slot_index;
            out[pos + 1] = e.name_len;
            std.mem.writeInt(u16, out[pos + 2 ..][0..2], e.secret_len, .little);
            out[pos + 4] = e.key_slot;
            out[pos + 5] = 0;
            std.mem.writeInt(u16, out[pos + 6 ..][0..2], e.key_generation, .little);
            std.mem.writeInt(u32, out[pos + 8 ..][0..4], e.key_epoch, .little);
            var p = pos + 12;
            @memcpy(out[p..][0..max_name_len], &e.name);
            p += max_name_len;
            @memcpy(out[p..][0..XChaCha20Poly1305.nonce_length], &e.nonce);
            p += XChaCha20Poly1305.nonce_length;
            @memcpy(out[p..][0..XChaCha20Poly1305.tag_length], &e.tag);
            p += XChaCha20Poly1305.tag_length;
            @memcpy(out[p..][0..max_secret_len], &e.ciphertext);
            pos += entry_wire_bytes;
        }

        const crc = std.hash.Crc32.hash(out[0..pos]);
        std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
        return out[0 .. pos + footer_bytes];
    }

    /// Deserializes encrypted entries, verifying CRC-32 and refusing any
    /// `nonce_counter` rollback relative to the store's current counter.
    pub fn deserializeMonotonic(self: *EncryptedSecretStore, data: []const u8) SecretStoreError!void {
        if (data.len < header_bytes + footer_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &magic)) return error.CorruptData;
        if (std.mem.readInt(u16, data[4..6], .little) != format_version) return error.CorruptData;

        const n = std.mem.readInt(u16, data[6..8], .little);
        if (n > max_secret_entries) return error.CorruptData;
        const expected_len = header_bytes + @as(usize, n) * entry_wire_bytes + footer_bytes;
        if (data.len != expected_len) return error.CorruptData;

        const payload_end = expected_len - footer_bytes;
        const expected_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
        if (expected_crc != std.hash.Crc32.hash(data[0..payload_end])) return error.CorruptData;

        const stored_nonce = std.mem.readInt(u64, data[8..16], .little);
        if (stored_nonce < self.nonce_counter) return error.RollbackAttempt;

        var next_store = EncryptedSecretStore.init();
        next_store.nonce_counter = stored_nonce;
        next_store.auth_failures = self.auth_failures;

        var pos: usize = header_bytes;
        for (0..n) |_| {
            const slot_idx = data[pos];
            const name_len = data[pos + 1];
            const secret_len = std.mem.readInt(u16, data[pos + 2 ..][0..2], .little);
            if (slot_idx >= max_secret_entries or name_len == 0 or name_len > max_name_len or secret_len > max_secret_len) {
                return error.CorruptData;
            }
            var e = &next_store.entries[slot_idx];
            if (e.occupied) return error.CorruptData;
            e.occupied = true;
            e.slot_index = slot_idx;
            e.name_len = name_len;
            e.secret_len = secret_len;
            e.key_slot = data[pos + 4];
            e.key_generation = std.mem.readInt(u16, data[pos + 6 ..][0..2], .little);
            e.key_epoch = std.mem.readInt(u32, data[pos + 8 ..][0..4], .little);
            var p = pos + 12;
            @memcpy(&e.name, data[p..][0..max_name_len]);
            p += max_name_len;
            @memcpy(&e.nonce, data[p..][0..XChaCha20Poly1305.nonce_length]);
            p += XChaCha20Poly1305.nonce_length;
            @memcpy(&e.tag, data[p..][0..XChaCha20Poly1305.tag_length]);
            p += XChaCha20Poly1305.tag_length;
            @memcpy(&e.ciphertext, data[p..][0..max_secret_len]);
            const entry_ctr = std.mem.readInt(u64, e.nonce[0..8], .little);
            if (entry_ctr > stored_nonce) return error.CorruptData;
            for (next_store.entries, 0..) |other, other_idx| {
                if (other_idx != slot_idx and other.occupied and std.mem.eql(u8, other.nameSlice(), e.nameSlice())) {
                    return error.CorruptData;
                }
            }
            pos += entry_wire_bytes;
        }

        self.zeroizeAll();
        self.* = next_store;
    }

    fn findIndex(self: *const EncryptedSecretStore, name: []const u8) ?usize {
        for (self.entries, 0..) |e, idx| {
            if (e.occupied and std.mem.eql(u8, e.nameSlice(), name)) return idx;
        }
        return null;
    }

    fn findConst(self: *const EncryptedSecretStore, name: []const u8) ?*const EncryptedEntry {
        const idx = self.findIndex(name) orelse return null;
        return &self.entries[idx];
    }

    fn findOrAllocateSlot(self: *const EncryptedSecretStore, name: []const u8) ?usize {
        if (self.findIndex(name)) |idx| return idx;
        for (self.entries, 0..) |e, idx| {
            if (!e.occupied) return idx;
        }
        return null;
    }
};

fn buildAad(
    buf: *[16 + max_name_len]u8,
    slot_index: u8,
    key_handle: keystore.KeyHandle,
    key_epoch: u32,
    name: []const u8,
) []const u8 {
    @memcpy(buf[0..4], "RA8S");
    std.mem.writeInt(u16, buf[4..6], 1, .little);
    buf[6] = slot_index;
    buf[7] = key_handle.slot;
    std.mem.writeInt(u16, buf[8..10], key_handle.generation, .little);
    std.mem.writeInt(u32, buf[10..14], key_epoch, .little);
    buf[14] = @intCast(name.len);
    buf[15] = 0;
    @memcpy(buf[16..][0..name.len], name);
    return buf[0 .. 16 + name.len];
}

test "EncryptedSecretStore rejects exhausted nonce_counter, duplicate names, and future entry nonces" {
    var ks = keystore.KeyStore.init();
    const key: [32]u8 = @splat(0x42);
    const kh = try ks.importKey(.secure, .nsc_callable, keystore.KeyPurpose.aead, false, &key);
    var seed: u8 = 1;
    const ent = EntropySource{
        .ptr = &seed,
        .fill = struct {
            fn f(ctx: *anyopaque, dst: []u8) bool {
                const s: *u8 = @ptrCast(@alignCast(ctx));
                @memset(dst, s.*);
                s.* +%= 1;
                return true;
            }
        }.f,
    };
    var st = EncryptedSecretStore.init();
    st.nonce_counter = std.math.maxInt(u64);
    try std.testing.expectError(error.EntropyFailed, st.put(&ks, .non_secure, kh, 1, ent, "psk", "val"));

    var st2 = EncryptedSecretStore.init();
    try st2.put(&ks, .non_secure, kh, 1, ent, "wifi_psk", "secret1");
    try st2.put(&ks, .non_secure, kh, 1, ent, "opds_tok", "secret2");
    var wire: [EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    const raw = try st2.serialize(&wire);
    const payload_end = raw.len - 4;

    // 1. Forge entry 0 nonce counter > header stored_nonce -> CorruptData.
    var bad_ctr: [EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    @memcpy(bad_ctr[0..raw.len], raw);
    std.mem.writeInt(u64, bad_ctr[16 + 12 + max_name_len ..][0..8], 999, .little);
    std.mem.writeInt(u32, bad_ctr[payload_end..][0..4], std.hash.Crc32.hash(bad_ctr[0..payload_end]), .little);
    var dst1 = EncryptedSecretStore.init();
    try std.testing.expectError(error.CorruptData, dst1.deserializeMonotonic(bad_ctr[0..raw.len]));

    // 2. Forge duplicate entry name across slot 0 and slot 1 -> CorruptData.
    var dup: [EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    @memcpy(dup[0..raw.len], raw);
    const e1_off = 16 + EncryptedSecretStore.entry_wire_bytes;
    dup[e1_off + 1] = 8;
    @memcpy(dup[e1_off + 12 ..][0..8], "wifi_psk");
    std.mem.writeInt(u32, dup[payload_end..][0..4], std.hash.Crc32.hash(dup[0..payload_end]), .little);
    var dst2 = EncryptedSecretStore.init();
    try std.testing.expectError(error.CorruptData, dst2.deserializeMonotonic(dup[0..raw.len]));
}

const sec = @import("root.zig");

const DeterministicRng = struct {
    state: u64 = 0xA5A5_1234_5678_9ABC,
    fail: bool = false,

    fn fill(ctx: *anyopaque, dst: []u8) bool {
        const self: *DeterministicRng = @ptrCast(@alignCast(ctx));
        if (self.fail) return false;
        for (dst) |*b| {
            // SplitMix64 step for deterministic host test salt generation.
            self.state +%= 0x9E37_79B9_7F4A_7C15;
            var z = self.state;
            z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
            z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
            b.* = @truncate(z ^ (z >> 31));
        }
        return true;
    }

    fn source(self: *DeterministicRng) sec.EntropySource {
        return .{ .ptr = self, .fill = fill };
    }
};

fn setupAeadKey(ks: *sec.KeyStore, domain: sec.SecurityDomain, seed_byte: u8) !sec.KeyHandle {
    var raw: [32]u8 = @splat(seed_byte);
    for (&raw, 0..) |*b, i| b.* ^= @truncate(i * 13);
    return ks.importKey(
        .secure,
        domain,
        sec.KeyPurpose.aead,
        false,
        &raw,
    );
}

test "encrypted_store round-trips Wi-Fi PSK, KOSync token, and OPDS credentials via NSC key handle" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x42);
    var rng = DeterministicRng{};

    var store = sec.EncryptedSecretStore.init();
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:home", "S3cur3-WiFi-Passphrase!");
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "kosync:token", "kosync_bearer_9f8e7d6c5b4a");
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "opds:calibre", "reader:opds-secret-token-77");

    try std.testing.expectEqual(@as(usize, 3), store.count());
    try std.testing.expect(store.contains("wifi:home"));
    try std.testing.expect(!store.contains("wifi:missing"));

    // Verify plaintext does not appear anywhere in the encrypted slots.
    for (store.entries) |e| {
        if (!e.occupied) continue;
        try std.testing.expect(std.mem.indexOf(u8, &e.ciphertext, "S3cur3-WiFi") == null);
        try std.testing.expect(std.mem.indexOf(u8, &e.ciphertext, "kosync_bearer") == null);
    }

    var out: [sec.encrypted_store.max_secret_len]u8 = undefined;
    try std.testing.expectEqualStrings(
        "S3cur3-WiFi-Passphrase!",
        try store.get(&ks, .non_secure, key_handle, "wifi:home", &out),
    );
    try std.testing.expectEqualStrings(
        "kosync_bearer_9f8e7d6c5b4a",
        try store.get(&ks, .non_secure, key_handle, "kosync:token", &out),
    );
    try std.testing.expectEqualStrings(
        "reader:opds-secret-token-77",
        try store.get(&ks, .non_secure, key_handle, "opds:calibre", &out),
    );

    // Secure-only AEAD key must block Non-Secure callers.
    const secure_only = try setupAeadKey(&ks, .secure_only, 0x99);
    try std.testing.expectError(
        error.AccessDenied,
        store.put(&ks, .non_secure, secure_only, 1, rng.source(), "secure:only", "nope"),
    );
}

test "encrypted_store rejects flipped bits in ciphertext, tag, nonce, and AAD fields with zeroed output" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x51);
    var rng = DeterministicRng{};

    var base = sec.EncryptedSecretStore.init();
    try base.put(&ks, .non_secure, key_handle, 7, rng.source(), "wifi:corp", "TopSecretCorporatePSK_2026");

    var out: [sec.encrypted_store.max_secret_len]u8 = @splat(0xEE);

    // 1. Flip 1 bit in ciphertext.
    {
        var s = base;
        s.entries[0].ciphertext[3] ^= 0x01;
        @memset(&out, 0xCC);
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
        try std.testing.expectEqual(@as(u32, 1), s.auth_failures);
        for (out[0.."TopSecretCorporatePSK_2026".len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 2. Flip 1 bit in Poly1305 tag.
    {
        var s = base;
        s.entries[0].tag[15] ^= 0x80;
        @memset(&out, 0xCC);
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
        for (out[0.."TopSecretCorporatePSK_2026".len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    // 3. Flip 1 bit in 24-byte nonce.
    {
        var s = base;
        s.entries[0].nonce[12] ^= 0x10;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 4. Tamper AAD: key_epoch modified.
    {
        var s = base;
        s.entries[0].key_epoch = 8;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 5. Tamper AAD: entry transplanted to a different slot index.
    {
        var s = base;
        s.entries[1] = s.entries[0];
        s.entries[1].slot_index = 1;
        s.entries[0].zeroize();
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }

    // 6. Tamper AAD: entry renamed in place.
    {
        var s = base;
        s.entries[0].name[0] = 'x';
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, key_handle, "xifi:corp", &out),
        );
    }

    // 7. Wrong key handle & revoked key handle.
    {
        const wrong_key = try setupAeadKey(&ks, .nsc_callable, 0x77);
        var s = base;
        try std.testing.expectError(
            error.AuthenticationFailed,
            s.get(&ks, .non_secure, wrong_key, "wifi:corp", &out),
        );
        try ks.revoke(.secure, key_handle);
        try std.testing.expectError(
            error.AccessDenied,
            s.get(&ks, .non_secure, key_handle, "wifi:corp", &out),
        );
    }
}

test "encrypted_store enforces strict nonce monotonicity, NVM CRC, rollback refusal, and secure zeroize" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x63);
    var rng = DeterministicRng{};

    var store = sec.EncryptedSecretStore.init();
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:main", "pass-v1");
    const n1 = store.entries[0].nonce;
    const c1 = std.mem.readInt(u64, n1[0..8], .little);

    // Overwrite same credential name: nonce counter strictly increments and salt changes.
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:main", "pass-v2-rotated");
    const n2 = store.entries[0].nonce;
    const c2 = std.mem.readInt(u64, n2[0..8], .little);
    try std.testing.expectEqual(@as(u64, 1), c1);
    try std.testing.expectEqual(@as(u64, 2), c2);
    try std.testing.expect(!std.mem.eql(u8, &n1, &n2));

    // Serialize snapshot at nonce_counter = 2.
    var snap_v2: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    const bytes_v2 = try store.serialize(&snap_v2);

    // Advance store to nonce_counter = 3.
    try store.put(&ks, .non_secure, key_handle, 1, rng.source(), "opds:key", "opds-v3");
    var snap_v3: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    const bytes_v3 = try store.serialize(&snap_v3);

    // Reloading v3 into a fresh store succeeds.
    var restored = sec.EncryptedSecretStore.init();
    try restored.deserializeMonotonic(bytes_v3);
    try std.testing.expectEqual(@as(u64, 3), restored.nonce_counter);
    var out: [sec.encrypted_store.max_secret_len]u8 = undefined;
    try std.testing.expectEqualStrings(
        "pass-v2-rotated",
        try restored.get(&ks, .non_secure, key_handle, "wifi:main", &out),
    );
    try std.testing.expectEqualStrings(
        "opds-v3",
        try restored.get(&ks, .non_secure, key_handle, "opds:key", &out),
    );

    // Replaying older v2 snapshot into restored store (at nonce_counter=3) is refused.
    try std.testing.expectError(error.RollbackAttempt, restored.deserializeMonotonic(bytes_v2));

    // Flipping a bit in serialized blob trips CRC-32 check.
    var corrupt_buf: [sec.EncryptedSecretStore.max_serialized_bytes]u8 = undefined;
    @memcpy(corrupt_buf[0..bytes_v3.len], bytes_v3);
    corrupt_buf[20] ^= 0x04;
    var fresh = sec.EncryptedSecretStore.init();
    try std.testing.expectError(error.CorruptData, fresh.deserializeMonotonic(corrupt_buf[0..bytes_v3.len]));

    // Entropy failure prevents weak-nonce encryption.
    rng.fail = true;
    try std.testing.expectError(
        error.EntropyFailed,
        restored.put(&ks, .non_secure, key_handle, 1, rng.source(), "wifi:bad", "secret"),
    );

    // Delete & zeroizeAll scrub all sensitive slot buffers.
    try std.testing.expect(restored.delete("wifi:main"));
    try std.testing.expect(!restored.delete("wifi:main"));
    for (restored.entries[0].ciphertext) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].nonce) |b| try std.testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].tag) |b| try std.testing.expectEqual(@as(u8, 0), b);

    restored.zeroizeAll();
    try std.testing.expectEqual(@as(usize, 0), restored.count());
    for (restored.entries) |e| {
        try std.testing.expect(!e.occupied);
        for (e.ciphertext) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "encrypted_store enforces capacity, name, secret length, and output buffer bounds" {
    var ks = sec.KeyStore.init();
    const key_handle = try setupAeadKey(&ks, .nsc_callable, 0x22);
    var rng = DeterministicRng{};
    var store = sec.EncryptedSecretStore.init();

    // Invalid name (empty or > max_name_len).
    try std.testing.expectError(
        error.InvalidName,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "", "v"),
    );
    var long_name: [sec.encrypted_store.max_name_len + 1]u8 = @splat('a');
    try std.testing.expectError(
        error.InvalidName,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), &long_name, "v"),
    );

    // Oversized secret.
    var big_secret: [sec.encrypted_store.max_secret_len + 1]u8 = @splat('z');
    try std.testing.expectError(
        error.SecretTooLarge,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "big", &big_secret),
    );

    // Fill all slots then verify StoreFull.
    var name_buf: [16]u8 = undefined;
    for (0..sec.encrypted_store.max_secret_entries) |i| {
        const name = std.fmt.bufPrint(&name_buf, "cred:{d}", .{i}) catch unreachable;
        try store.put(&ks, .non_secure, key_handle, 1, rng.source(), name, "secret-value");
    }
    try std.testing.expectError(
        error.StoreFull,
        store.put(&ks, .non_secure, key_handle, 1, rng.source(), "cred:overflow", "x"),
    );

    // Output buffer too small and missing entry lookup.
    var tiny: [4]u8 = undefined;
    try std.testing.expectError(
        error.BufferTooSmall,
        store.get(&ks, .non_secure, key_handle, "cred:0", &tiny),
    );
    try std.testing.expectError(
        error.NotFound,
        store.get(&ks, .non_secure, key_handle, "cred:absent", &tiny),
    );
}
