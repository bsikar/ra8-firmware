//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-only symmetric key store: eight 256-bit slots plus the separate
//! key-authentication key (KAK) that `key_import.zig` uses to key its CMAC.
//!
//! Load-bearing security invariants:
//!
//! * The raw key never leaves the secure world. The only operation the NS side
//!   can reach (through the `ra8_nsc_key_vault_challenge` veneer) is
//!   `sha256XorChallenge`, which returns SHA-256(key XOR challenge).
//! * Persistent Secure-MRAM storage (`StorageBackend`): callers bind flash/MRAM
//!   read/write/erase hooks plus authenticated key-wrap/unwrap hooks (e.g. RSIP
//!   hardware key wrapping) via `registerBackend()`. Every mutation (`store`,
//!   `setMacKey`, `init`) persists atomically before updating in-RAM state and
//!   verifies a SHA-256 integrity digest in constant time on `loadFromStorage()`.
//! * Fail-closed production guard: in production freestanding builds
//!   (`off_target=false, insecure_stub_crypto=false`), the vault returns
//!   `not_supported` until a persistent backend with hardware `wrap`/`unwrap`
//!   hooks is registered. Plaintext persistence is rejected in production.

const std = @import("std");
const build_config = @import("build_config");

pub const vocab = @import("vocab.zig");

const Err = vocab.Err;

/// Whether this image allows the volatile RAM-only fallback without a
/// hardware-wrapped persistent storage backend.
pub const enabled = build_config.off_target or build_config.insecure_stub_crypto;

/// Sizing constants for the vault.
pub const Limits = struct {
    /// Number of stored keys.
    pub const slots: u16 = 8;
    /// 256-bit symmetric key.
    pub const key_bytes: u16 = 32;
    /// Challenge length.
    pub const chal_bytes: u16 = 32;
    /// SHA-256 output size.
    pub const digest_bytes: u16 = 32;
    /// Capacity of the KAK store.
    pub const mac_key_bytes: u16 = 32;
    /// AES-128 KAK length.
    pub const mac_key_128: u16 = 16;
    /// AES-256 KAK length.
    pub const mac_key_256: u16 = 32;
    /// Wrapped key blob size in persistent storage (32-byte key + 16-byte tag/metadata).
    pub const wrapped_key_bytes: u16 = 48;
};

/// Persistent Secure-MRAM serialized vault record geometry (SDD §3.3).
pub const StorageLayout = struct {
    pub const magic: [4]u8 = .{ 'R', 'A', '8', 'V' };
    pub const format_version: u16 = 1;
    pub const flag_wrapped: u16 = 0x0001;
    /// Domain ID passed to `wrap`/`unwrap` for the KAK (disjoint from slot indices `0..7`).
    pub const kak_domain_id: u16 = 0xFFFF;
    pub const header_bytes: usize = 12;
    pub const slots_bytes: usize = @as(usize, Limits.slots) * Limits.wrapped_key_bytes;
    pub const kak_bytes: usize = Limits.wrapped_key_bytes;
    pub const integrity_bytes: usize = Limits.digest_bytes;
    pub const payload_bytes: usize = header_bytes + slots_bytes + kak_bytes;
    /// Fixed byte size of one persisted vault record (fits inside a 512B Secure MRAM block).
    pub const image_bytes: usize = payload_bytes + integrity_bytes;
    pub const secure_mram_block_bytes: usize = 512;
};

comptime {
    std.debug.assert(StorageLayout.image_bytes <= StorageLayout.secure_mram_block_bytes);
    std.debug.assert(StorageLayout.kak_domain_id >= Limits.slots);
}

/// Persistent Secure-MRAM / flash storage and key-wrap hooks for the vault.
pub const StorageBackend = struct {
    /// Read `StorageLayout.image_bytes` from Secure MRAM. Return `.no_data` if blank/erased.
    read: *const fn (ctx: ?*anyopaque, dst: []u8) Err,
    /// Atomically erase/program `StorageLayout.image_bytes` into Secure MRAM.
    write: *const fn (ctx: ?*anyopaque, src: []const u8) Err,
    /// Erase/zeroize persisted Secure MRAM storage.
    erase: *const fn (ctx: ?*anyopaque) Err,
    /// Wrap a 32-byte key for `domain_id` (`0..7` for slots, `kak_domain_id` for KAK).
    /// Mandatory in production builds (`!enabled`).
    wrap: ?*const fn (ctx: ?*anyopaque, domain_id: u16, plain: *const [Limits.key_bytes]u8, wrapped: *[Limits.wrapped_key_bytes]u8) Err = null,
    /// Unwrap a persisted blob back into a 32-byte key. Mandatory in production builds (`!enabled`).
    unwrap: ?*const fn (ctx: ?*anyopaque, domain_id: u16, wrapped: *const [Limits.wrapped_key_bytes]u8, plain: *[Limits.key_bytes]u8) Err = null,
    ctx: ?*anyopaque = null,
};

const Key = [Limits.key_bytes]u8;
const WrappedKey = [Limits.wrapped_key_bytes]u8;
const slot_mask_all: u16 = (@as(u16, 1) << Limits.slots) - 1;

pub const State = extern struct {
    slots: [Limits.slots]Key = @splat(@splat(0)),
    /// The KAK lives in its own store, deliberately not in `slots`: nothing an NS
    /// caller can reach through the import path may overwrite or read it.
    mac_key: [Limits.mac_key_bytes]u8 = @splat(0),
    mac_key_len: u16 = 0,
};

pub var local_state: State = .{};
var local_slot_mask: u16 = 0;
var storage_backend: ?StorageBackend = null;

fn state() *State {
    return &local_state;
}

fn wipeState(st: *State) void {
    for (&st.slots) |*s| std.crypto.secureZero(u8, s);
    std.crypto.secureZero(u8, &st.mac_key);
    st.mac_key_len = 0;
}

fn wipeLocalState() void {
    wipeState(state());
    local_slot_mask = 0;
}

fn computeImageDigest(payload: []const u8, out: *[StorageLayout.integrity_bytes]u8) void {
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    defer std.crypto.secureZero(u8, std.mem.asBytes(&hasher));
    hasher.update(payload);
    hasher.final(out);
}

fn slotBit(slot: u16) u16 {
    return @as(u16, 1) << @intCast(slot);
}

fn persistCandidate(candidate: *const State, slot_mask: u16) Err {
    const backend = storage_backend orelse return .ok;
    const use_wrap = backend.wrap != null;
    if (!enabled and !use_wrap) return .not_supported;

    var buf: [StorageLayout.image_bytes]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &buf);

    @memcpy(buf[0..4], &StorageLayout.magic);
    std.mem.writeInt(u16, buf[4..6], StorageLayout.format_version, .little);
    std.mem.writeInt(u16, buf[6..8], slot_mask, .little);
    std.mem.writeInt(u16, buf[8..10], candidate.mac_key_len, .little);
    const flags: u16 = if (use_wrap) StorageLayout.flag_wrapped else 0;
    std.mem.writeInt(u16, buf[10..12], flags, .little);

    var slot: u16 = 0;
    while (slot < Limits.slots) : (slot += 1) {
        if ((slot_mask & slotBit(slot)) == 0) continue;
        const off = StorageLayout.header_bytes + @as(usize, slot) * Limits.wrapped_key_bytes;
        const dst: *WrappedKey = buf[off..][0..Limits.wrapped_key_bytes];
        if (backend.wrap) |wrap_fn| {
            const rc = wrap_fn(backend.ctx, slot, &candidate.slots[slot], dst);
            if (rc != .ok) return rc;
        } else {
            @memcpy(dst[0..Limits.key_bytes], &candidate.slots[slot]);
        }
    }

    if (candidate.mac_key_len > 0) {
        const kak_off = StorageLayout.header_bytes + StorageLayout.slots_bytes;
        const dst: *WrappedKey = buf[kak_off..][0..Limits.wrapped_key_bytes];
        var kak_block: Key = @splat(0);
        defer std.crypto.secureZero(u8, &kak_block);
        @memcpy(kak_block[0..candidate.mac_key_len], candidate.mac_key[0..candidate.mac_key_len]);
        if (backend.wrap) |wrap_fn| {
            const rc = wrap_fn(backend.ctx, StorageLayout.kak_domain_id, &kak_block, dst);
            if (rc != .ok) return rc;
        } else {
            @memcpy(dst[0..Limits.key_bytes], &kak_block);
        }
    }

    computeImageDigest(
        buf[0..StorageLayout.payload_bytes],
        buf[StorageLayout.payload_bytes..][0..StorageLayout.integrity_bytes],
    );
    return backend.write(backend.ctx, &buf);
}

/// Whether vault operations are currently available (off-target/dev-eval OR
/// a validated persistent backend has been registered).
pub fn isAvailable() bool {
    return enabled or (storage_backend != null);
}

/// Whether a persistent Secure-MRAM/flash storage backend is attached.
pub fn hasPersistentBackend() bool {
    return storage_backend != null;
}

/// Register a persistent Secure-MRAM/flash storage backend.
///
/// Production builds (`!enabled`) strictly require both `wrap` and `unwrap`
/// hooks so plaintext keys are never persisted.
pub fn registerBackend(backend: StorageBackend) Err {
    const has_wrap = backend.wrap != null;
    const has_unwrap = backend.unwrap != null;
    if (has_wrap != has_unwrap) return .invalid_arg;
    if (!enabled and !has_wrap) return .invalid_arg;
    storage_backend = backend;
    return .ok;
}

/// Detach any persistent storage backend and securely wipe in-RAM vault state.
pub fn unregisterBackend() void {
    storage_backend = null;
    wipeLocalState();
}

/// Hydrate in-RAM vault state from the registered persistent storage backend.
///
/// Returns `.ok` with empty state if storage reports `.no_data` (blank/erased).
/// Rejects corrupted magic, version, integrity digest, or unwrapped records in
/// production without mutating existing RAM state.
pub fn loadFromStorage() Err {
    const backend = storage_backend orelse return .not_supported;

    var buf: [StorageLayout.image_bytes]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &buf);

    const read_rc = backend.read(backend.ctx, &buf);
    if (read_rc == .no_data) {
        wipeLocalState();
        return .ok;
    }
    if (read_rc != .ok) return read_rc;

    if (!std.mem.eql(u8, buf[0..4], &StorageLayout.magic)) return .invalid_state;
    const version = std.mem.readInt(u16, buf[4..6], .little);
    if (version != StorageLayout.format_version) return .invalid_state;

    var expected_digest: [StorageLayout.integrity_bytes]u8 = undefined;
    defer std.crypto.secureZero(u8, &expected_digest);
    computeImageDigest(buf[0..StorageLayout.payload_bytes], &expected_digest);
    const stored_digest: *const [StorageLayout.integrity_bytes]u8 =
        buf[StorageLayout.payload_bytes..][0..StorageLayout.integrity_bytes];
    if (!std.crypto.timing_safe.eql([StorageLayout.integrity_bytes]u8, expected_digest, stored_digest.*)) {
        return .invalid_state;
    }

    const slot_mask = std.mem.readInt(u16, buf[6..8], .little);
    const mac_key_len = std.mem.readInt(u16, buf[8..10], .little);
    const flags = std.mem.readInt(u16, buf[10..12], .little);
    if ((slot_mask & ~slot_mask_all) != 0) return .invalid_state;
    if (mac_key_len != 0 and mac_key_len != Limits.mac_key_128 and mac_key_len != Limits.mac_key_256) {
        return .invalid_state;
    }
    const is_wrapped = (flags & StorageLayout.flag_wrapped) != 0;
    if (!enabled and !is_wrapped) return .invalid_state;
    if (is_wrapped and backend.unwrap == null) return .invalid_state;

    var candidate: State = .{};
    var committed = false;
    defer if (!committed) wipeState(&candidate);

    var slot: u16 = 0;
    while (slot < Limits.slots) : (slot += 1) {
        if ((slot_mask & slotBit(slot)) == 0) continue;
        const off = StorageLayout.header_bytes + @as(usize, slot) * Limits.wrapped_key_bytes;
        const src: *const WrappedKey = buf[off..][0..Limits.wrapped_key_bytes];
        if (is_wrapped) {
            const rc = backend.unwrap.?(backend.ctx, slot, src, &candidate.slots[slot]);
            if (rc != .ok) return rc;
        } else {
            @memcpy(&candidate.slots[slot], src[0..Limits.key_bytes]);
        }
    }

    if (mac_key_len > 0) {
        const kak_off = StorageLayout.header_bytes + StorageLayout.slots_bytes;
        const src: *const WrappedKey = buf[kak_off..][0..Limits.wrapped_key_bytes];
        var kak_block: Key = @splat(0);
        defer std.crypto.secureZero(u8, &kak_block);
        if (is_wrapped) {
            const rc = backend.unwrap.?(backend.ctx, StorageLayout.kak_domain_id, src, &kak_block);
            if (rc != .ok) return rc;
        } else {
            @memcpy(&kak_block, src[0..Limits.key_bytes]);
        }
        @memcpy(candidate.mac_key[0..mac_key_len], kak_block[0..mac_key_len]);
        candidate.mac_key_len = mac_key_len;
    }

    local_state = candidate;
    local_slot_mask = slot_mask;
    committed = true;
    return .ok;
}

/// Zero every slot, drop the provisioned KAK, and erase persistent storage if bound.
pub fn init() Err {
    if (!isAvailable()) return .not_supported;
    wipeLocalState();
    if (storage_backend) |backend| {
        return backend.erase(backend.ctx);
    }
    return .ok;
}

/// Programme a 256-bit symmetric key into `slot` (persisting atomically if backed).
pub fn store(slot: u16, key: *const Key) Err {
    if (!isAvailable()) return .not_supported;
    if (slot >= Limits.slots) return .invalid_arg;

    if (storage_backend != null) {
        var next = state().*;
        defer wipeState(&next);
        next.slots[slot] = key.*;
        const next_mask = local_slot_mask | slotBit(slot);
        const persist_rc = persistCandidate(&next, next_mask);
        if (persist_rc != .ok) return persist_rc;
        state().slots[slot] = key.*;
        local_slot_mask = next_mask;
        return .ok;
    }

    state().slots[slot] = key.*;
    local_slot_mask |= slotBit(slot);
    return .ok;
}

/// Compute SHA-256(key XOR challenge) for `slot`.
///
/// This is the only vault operation reachable from the Non-Secure world. The
/// digest depends on both the key and the challenge and reveals neither.
pub fn sha256XorChallenge(
    slot: u16,
    challenge: *const [Limits.chal_bytes]u8,
    out: *[Limits.digest_bytes]u8,
) Err {
    if (!isAvailable()) return .not_supported;
    if (slot >= Limits.slots) return .invalid_arg;

    var scratch: Key = undefined;
    defer std.crypto.secureZero(u8, &scratch);
    for (&scratch, state().slots[slot], challenge) |*dst, key_byte, chal_byte| {
        dst.* = key_byte ^ chal_byte;
    }
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    defer std.crypto.secureZero(u8, std.mem.asBytes(&hasher));
    hasher.update(&scratch);
    hasher.final(out);
    return .ok;
}

/// Provision the key-authentication key used to MAC key imports.
pub fn setMacKey(key: []const u8) Err {
    if (!isAvailable()) return .not_supported;
    if (key.len != Limits.mac_key_128 and key.len != Limits.mac_key_256) return .invalid_arg;
    const len: u16 = @intCast(key.len);

    if (storage_backend != null) {
        var next = state().*;
        defer wipeState(&next);
        std.crypto.secureZero(u8, &next.mac_key);
        @memcpy(next.mac_key[0..key.len], key);
        next.mac_key_len = len;
        const persist_rc = persistCandidate(&next, local_slot_mask);
        if (persist_rc != .ok) return persist_rc;
    }

    std.crypto.secureZero(u8, &state().mac_key);
    @memcpy(state().mac_key[0..key.len], key);
    state().mac_key_len = len;
    return .ok;
}

/// Copy the provisioned KAK into a secure caller's buffer.
///
/// Returns the number of bytes copied through `out_len`. The caller wipes its
/// copy after use; no veneer exposes this to NS.
pub fn loadMacKey(out: []u8, out_len: *u16) Err {
    if (!isAvailable()) return .not_supported;
    if (state().mac_key_len == 0) return .not_found;
    if (out.len < state().mac_key_len) return .invalid_size;
    @memcpy(out[0..state().mac_key_len], state().mac_key[0..state().mac_key_len]);
    out_len.* = state().mac_key_len;
    return .ok;
}

test {
    if (enabled) _ = unit_tests;
    _ = persistence_tests;
}

const unit_tests = struct {
    const vault = @import("vault.zig");

    const zero_challenge: [32]u8 = @splat(0);

    fn hex(comptime s: *const [64:0]u8) [32]u8 {
        var out: [32]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, s) catch unreachable;
        return out;
    }

    fn digestOf(key: [32]u8) ![32]u8 {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &key));
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &zero_challenge, &out));
        return out;
    }

    test "known-answer vectors for vault challenge" {
        var ascending: [32]u8 = undefined;
        for (&ascending, 0..) |*b, i| b.* = @intCast(i);
        var strided: [32]u8 = undefined;
        for (&strided, 0..) |*b, i| b.* = @truncate((i * 7) + 3);

        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            try digestOf(@splat(0)),
        );
        try std.testing.expectEqual(
            hex("af9613760f72635fbdb44a5a0a63c39f12af30f950a6ee5c971be188e89c4051"),
            try digestOf(@splat(0xFF)),
        );
        try std.testing.expectEqual(
            hex("630dcd2966c4336691125448bbb25b4ff412a49c732db2c8abc1b8581bd710dd"),
            try digestOf(ascending),
        );
        try std.testing.expectEqual(
            hex("ab5f8b5cb9435354c7b58603592d5faf081e17ceb05f7a7c67f4b666f12ca457"),
            try digestOf(strided),
        );
    }

    test "the challenge is mixed in, not ignored" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &@as([32]u8, @splat(0xA5))));

        var with_zero: [32]u8 = undefined;
        var with_ones: [32]u8 = undefined;
        try std.testing.expectEqual(
            Err.ok,
            vault.sha256XorChallenge(0, &zero_challenge, &with_zero),
        );
        try std.testing.expectEqual(
            Err.ok,
            vault.sha256XorChallenge(0, &@as([32]u8, @splat(0xFF)), &with_ones),
        );
        try std.testing.expect(!std.mem.eql(u8, &with_zero, &with_ones));
    }

    test "a zeroed slot XORed with a challenge hashes the challenge itself" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(3, &@as([32]u8, @splat(0)), &out));
        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            out,
        );
    }

    test "slot index is bounds-checked on both entry points" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.invalid_arg, vault.store(vault.Limits.slots, &@as([32]u8, @splat(1))));
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(
            Err.invalid_arg,
            vault.sha256XorChallenge(vault.Limits.slots, &zero_challenge, &out),
        );
        try std.testing.expectEqual(Err.ok, vault.store(vault.Limits.slots - 1, &@as([32]u8, @splat(1))));
    }

    test "slots do not alias each other" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &@as([32]u8, @splat(0x11))));
        try std.testing.expectEqual(Err.ok, vault.store(7, &@as([32]u8, @splat(0x22))));

        var first: [32]u8 = undefined;
        var last: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &zero_challenge, &first));
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(7, &zero_challenge, &last));
        try std.testing.expect(!std.mem.eql(u8, &first, &last));
    }

    test "KAK round-trips at both accepted lengths" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());

        const key128: [16]u8 = @splat(0xC3);
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&key128));
        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 16), out_len);
        try std.testing.expectEqualSlices(u8, &key128, out[0..out_len]);

        const key256: [32]u8 = @splat(0x5A);
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&key256));
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 32), out_len);
        try std.testing.expectEqualSlices(u8, &key256, out[0..out_len]);
    }

    test "KAK rejects a length that is neither AES-128 nor AES-256" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&@as([24]u8, @splat(0))));
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&@as([15]u8, @splat(0))));
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&.{}));
    }

    test "loading the KAK before provisioning reports not_found" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.not_found, vault.loadMacKey(&out, &out_len));
    }

    test "a too-small destination reports invalid_size and copies nothing" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([32]u8, @splat(0x7E))));

        var small: [16]u8 = @splat(0);
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.invalid_size, vault.loadMacKey(&small, &out_len));
        try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0)), &small);
        try std.testing.expectEqual(@as(u16, 0), out_len);
    }

    test "a shorter KAK leaves no tail of the longer one behind" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([32]u8, @splat(0xFF))));
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([16]u8, @splat(0x01))));

        var out: [32]u8 = @splat(0);
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 16), out_len);
        try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0x01)), out[0..16]);
    }

    test "init drops both the slots and the KAK" {
        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(2, &@as([32]u8, @splat(0x9B))));
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([16]u8, @splat(0x9B))));

        try std.testing.expectEqual(Err.ok, vault.init());

        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.not_found, vault.loadMacKey(&out, &out_len));

        var digest: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(2, &zero_challenge, &digest));
        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            digest,
        );
    }
};

const persistence_tests = struct {
    const vault = @import("vault.zig");

    const MockMram = struct {
        data: [StorageLayout.image_bytes]u8 = @splat(0xFF),
        has_data: bool = false,
        write_calls: u32 = 0,
        erase_calls: u32 = 0,
        fail_writes: bool = false,
        wrap_key: [32]u8 = @splat(0xC7),

        fn read(ctx: ?*anyopaque, dst: []u8) Err {
            const self: *MockMram = @ptrCast(@alignCast(ctx.?));
            if (!self.has_data) return .no_data;
            if (dst.len != self.data.len) return .invalid_size;
            @memcpy(dst, &self.data);
            return .ok;
        }

        fn write(ctx: ?*anyopaque, src: []const u8) Err {
            const self: *MockMram = @ptrCast(@alignCast(ctx.?));
            if (self.fail_writes) return .invalid_state;
            if (src.len != self.data.len) return .invalid_size;
            @memcpy(&self.data, src);
            self.has_data = true;
            self.write_calls += 1;
            return .ok;
        }

        fn erase(ctx: ?*anyopaque) Err {
            const self: *MockMram = @ptrCast(@alignCast(ctx.?));
            @memset(&self.data, 0xFF);
            self.has_data = false;
            self.erase_calls += 1;
            return .ok;
        }

        fn wrap(ctx: ?*anyopaque, domain_id: u16, plain: *const [32]u8, wrapped: *[48]u8) Err {
            const self: *MockMram = @ptrCast(@alignCast(ctx.?));
            const mask_lo: u8 = @truncate(domain_id);
            const mask_hi: u8 = @truncate(domain_id >> 8);
            for (0..32) |i| {
                wrapped[i] = plain[i] ^ self.wrap_key[i] ^ mask_lo ^ mask_hi ^ @as(u8, @intCast(i));
            }
            var h = std.crypto.hash.sha2.Sha256.init(.{});
            h.update(&self.wrap_key);
            h.update(std.mem.asBytes(&domain_id));
            h.update(wrapped[0..32]);
            var tag: [32]u8 = undefined;
            h.final(&tag);
            @memcpy(wrapped[32..48], tag[0..16]);
            return .ok;
        }

        fn unwrap(ctx: ?*anyopaque, domain_id: u16, wrapped: *const [48]u8, plain: *[32]u8) Err {
            const self: *MockMram = @ptrCast(@alignCast(ctx.?));
            var h = std.crypto.hash.sha2.Sha256.init(.{});
            h.update(&self.wrap_key);
            h.update(std.mem.asBytes(&domain_id));
            h.update(wrapped[0..32]);
            var tag: [32]u8 = undefined;
            h.final(&tag);
            if (!std.crypto.timing_safe.eql([16]u8, tag[0..16].*, wrapped[32..48].*)) {
                return .invalid_arg;
            }
            const mask_lo: u8 = @truncate(domain_id);
            const mask_hi: u8 = @truncate(domain_id >> 8);
            for (0..32) |i| {
                plain[i] = wrapped[i] ^ self.wrap_key[i] ^ mask_lo ^ mask_hi ^ @as(u8, @intCast(i));
            }
            return .ok;
        }

        fn wrappedBackend(self: *MockMram) StorageBackend {
            return .{
                .read = read,
                .write = write,
                .erase = erase,
                .wrap = wrap,
                .unwrap = unwrap,
                .ctx = self,
            };
        }

        fn plainBackend(self: *MockMram) StorageBackend {
            return .{
                .read = read,
                .write = write,
                .erase = erase,
                .ctx = self,
            };
        }
    };

    test "production mode fails closed without a backend and refuses plaintext persistence" {
        vault.unregisterBackend();
        defer vault.unregisterBackend();

        var mram: MockMram = .{};
        if (!enabled) {
            try std.testing.expect(!vault.isAvailable());
            try std.testing.expectEqual(Err.not_supported, vault.init());
            try std.testing.expectEqual(Err.invalid_arg, vault.registerBackend(mram.plainBackend()));
            try std.testing.expect(!vault.isAvailable());
        } else {
            var bad = mram.plainBackend();
            bad.wrap = MockMram.wrap;
            try std.testing.expectEqual(Err.invalid_arg, vault.registerBackend(bad));
        }
    }

    test "wrapped persistent backend survives simulated reboot and stores ciphertext only" {
        vault.unregisterBackend();
        defer vault.unregisterBackend();

        var mram: MockMram = .{};
        try std.testing.expectEqual(Err.ok, vault.registerBackend(mram.wrappedBackend()));
        try std.testing.expect(vault.isAvailable());
        try std.testing.expect(vault.hasPersistentBackend());
        try std.testing.expectEqual(Err.ok, vault.loadFromStorage());

        const slot_key: [32]u8 = @splat(0x42);
        const kak: [16]u8 = @splat(0x99);
        const chal: [32]u8 = @splat(0x13);
        try std.testing.expectEqual(Err.ok, vault.store(3, &slot_key));
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&kak));
        try std.testing.expect(mram.has_data);
        try std.testing.expectEqual(@as(u32, 2), mram.write_calls);

        try std.testing.expect(std.mem.indexOf(u8, &mram.data, &slot_key) == null);
        try std.testing.expect(std.mem.indexOf(u8, &mram.data, &kak) == null);

        var digest_before: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(3, &chal, &digest_before));

        vault.unregisterBackend();
        try std.testing.expectEqual(Err.ok, vault.registerBackend(mram.wrappedBackend()));
        try std.testing.expectEqual(Err.ok, vault.loadFromStorage());

        var digest_after: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(3, &chal, &digest_after));
        try std.testing.expectEqualSlices(u8, &digest_before, &digest_after);

        var restored_kak: [32]u8 = @splat(0);
        var restored_len: u16 = 0;
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&restored_kak, &restored_len));
        try std.testing.expectEqual(@as(u16, 16), restored_len);
        try std.testing.expectEqualSlices(u8, &kak, restored_kak[0..16]);

        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expect(!mram.has_data);
        try std.testing.expectEqual(@as(u32, 1), mram.erase_calls);
    }

    test "tampered persistent storage is rejected and failed writes do not mutate RAM" {
        vault.unregisterBackend();
        defer vault.unregisterBackend();

        var mram: MockMram = .{};
        try std.testing.expectEqual(Err.ok, vault.registerBackend(mram.wrappedBackend()));
        const key_a: [32]u8 = @splat(0x11);
        const key_b: [32]u8 = @splat(0x22);
        const chal: [32]u8 = @splat(0x00);
        try std.testing.expectEqual(Err.ok, vault.store(0, &key_a));

        var digest_a: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &chal, &digest_a));

        mram.fail_writes = true;
        try std.testing.expectEqual(Err.invalid_state, vault.store(0, &key_b));
        var digest_still_a: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &chal, &digest_still_a));
        try std.testing.expectEqualSlices(u8, &digest_a, &digest_still_a);

        mram.fail_writes = false;
        mram.data[StorageLayout.header_bytes] ^= 0x01;
        try std.testing.expectEqual(Err.invalid_state, vault.loadFromStorage());
    }
};
