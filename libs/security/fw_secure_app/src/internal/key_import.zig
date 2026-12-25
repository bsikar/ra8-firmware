//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-side sealed-key import: the wrapped-blob format and the slot
//! allocator behind it.
//!
//! A sealed blob is 32 key bytes followed by a 16-byte AES-CMAC over exactly
//! those key bytes, keyed by the vault's key-authentication key (KAK). Import
//! authenticates the blob, takes the lowest free slot, stores the key, and
//! hands back an opaque handle. The slot index never crosses the veneer.
//!
//! The KAK lives in its own vault store, separate from the NS-importable slot
//! array, so nothing the Non-Secure world can reach ever keys the MAC. Every
//! path that touches it wipes its copy before returning, so no key material is
//! left on the secure stack.
//!
//! Fail-closed behaviour is inherited rather than re-stated: every path here
//! reaches the KAK through `vault.loadMacKey`, which answers `not_supported`
//! when the vault body is not in this image, so an image without a hardened
//! backend cannot import a key at all.

const std = @import("std");

const cmac = @import("cmac.zig");
const key_handle = @import("key_handle.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;

/// The handle space. Re-exported so a consumer of the import path reaches the
/// handle vocabulary through the module it is already importing.
/// The key store this path imports into. Public for the same reason: whoever
/// provisions the KAK is already holding this module.
pub const vault = @import("vault.zig");

/// The blob layout, mirroring `src/key_import_internal.h`.
pub const Blob = struct {
    /// 32 key bytes plus a 16-byte tag.
    pub const bytes: u16 = 48;
    /// Trailing AES-CMAC tag length.
    pub const mac_bytes: u16 = 16;
    /// Key portion length.
    pub const key_bytes: u16 = 32;
};

/// One sealed blob.
const Sealed = [Blob.bytes]u8;

comptime {
    std.debug.assert(Blob.key_bytes + Blob.mac_bytes == Blob.bytes);
    // The key portion is what the vault stores, so the two must agree.
    std.debug.assert(Blob.key_bytes == vault.Limits.key_bytes);
    // One bit per slot, in the bitmap below.
    std.debug.assert(vault.Limits.slots <= @bitSizeOf(u16));
}

/// Bit `i` is set when slot `i` holds an imported key.
var live: u16 = 0;

/// A borrowed copy of the vault KAK, wiped by `deinit`.
///
/// This exists so the wipe is a `defer` at each call site rather than a step
/// three functions have to remember on every return path, error paths included.
const MacKey = struct {
    buf: [vault.Limits.mac_key_bytes]u8 = undefined,
    len: u16 = 0,

    fn load(self: *MacKey) Err {
        return vault.loadMacKey(&self.buf, &self.len);
    }

    fn bytes(self: *const MacKey) []const u8 {
        return self.buf[0..self.len];
    }

    fn deinit(self: *MacKey) void {
        std.crypto.secureZero(u8, &self.buf);
        self.len = 0;
    }
};

/// The key portion of a sealed blob.
fn keyOf(blob: *const Sealed) *const [Blob.key_bytes]u8 {
    return blob[0..Blob.key_bytes];
}

/// The tag portion of a sealed blob.
fn tagOf(blob: *const Sealed) *const [Blob.mac_bytes]u8 {
    return blob[Blob.key_bytes..][0..Blob.mac_bytes];
}

fn bitFor(slot: u16) u16 {
    return @as(u16, 1) << @intCast(slot);
}

/// The lowest free slot, or null when every slot is in use.
fn lowestFree() ?u16 {
    var slot: u16 = 0;
    while (slot < vault.Limits.slots) : (slot += 1) {
        if (live & bitFor(slot) == 0) return slot;
    }
    return null;
}

/// Free every slot and reroll the handle salt.
///
/// Handles issued before this call stop resolving, both because their slots are
/// no longer live and because the salt moved.
pub fn reset() Err {
    live = 0;
    key_handle.reroll();
    return .ok;
}

/// Authenticate `blob` under the vault KAK.
///
/// A tampered blob and one sealed under a different KAK are both `invalid_arg`:
/// the verdict leaks nothing beyond go/no-go.
pub fn authenticate(blob: *const Sealed) Err {
    var kak: MacKey = .{};
    defer kak.deinit();
    const loaded = kak.load();
    if (loaded != .ok) return loaded;
    return cmac.verify(kak.bytes(), keyOf(blob), tagOf(blob));
}

/// Authenticate `blob`, store its key in the lowest free slot, and issue a
/// handle for it.
///
/// Nothing is mutated on a failing path: the tag is checked before a slot is
/// taken, and the slot is marked live only once the vault holds the key.
pub fn seal(blob: *const Sealed, out_handle: *u32) Err {
    const authentic = authenticate(blob);
    if (authentic != .ok) return authentic;

    const slot = lowestFree() orelse return .no_mem;

    const stored = vault.store(slot, keyOf(blob));
    if (stored != .ok) return stored;

    live |= bitFor(slot);
    out_handle.* = key_handle.forSlot(slot);
    return .ok;
}

/// Resolve a handle back to its slot.
///
/// Only a live slot can match, so a handle whose slot has since been reset does
/// not resolve even though the arithmetic that produced it is reproducible.
pub fn resolve(value: u32, out_slot: *u16) Err {
    const target_bytes = std.mem.toBytes(value);
    var found: u1 = 0;
    var matched_slot: u16 = 0;
    var slot: u16 = 0;
    while (slot < vault.Limits.slots) : (slot += 1) {
        const is_live: u1 = @intFromBool((live & bitFor(slot)) != 0);
        const candidate_bytes = std.mem.toBytes(key_handle.forSlot(slot));
        const handle_eq: u1 = @intFromBool(std.crypto.timing_safe.eql([4]u8, candidate_bytes, target_bytes));
        const hit: u1 = is_live & handle_eq;
        const mask: u16 = 0 -% @as(u16, hit);
        matched_slot = (matched_slot & ~mask) | (slot & mask);
        found |= hit;
    }
    if (found == 1) {
        out_slot.* = matched_slot;
        return .ok;
    }
    return .not_found;
}

/// Seal `material` into `out_blob` under the vault KAK.
///
/// The provisioning and test side of the format: it produces exactly what
/// `seal` accepts, and it is the only way to build a blob without holding the
/// KAK yourself.
pub fn buildBlob(material: *const [Blob.key_bytes]u8, out_blob: *Sealed) Err {
    var kak: MacKey = .{};
    defer kak.deinit();
    const loaded = kak.load();
    if (loaded != .ok) return loaded;

    out_blob[0..Blob.key_bytes].* = material.*;
    return cmac.compute(
        kak.bytes(),
        material,
        out_blob[Blob.key_bytes..][0..Blob.mac_bytes],
    );
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const key_import = @import("key_import.zig");

    const kak: [16]u8 = @splat(0x40);

    fn pattern(seed: u8) [Blob.key_bytes]u8 {
        var key: [Blob.key_bytes]u8 = undefined;
        for (&key, 0..) |*dst, i| dst.* = seed ^ @as(u8, @intCast(i));
        return key;
    }

    fn provision() !void {
        try std.testing.expectEqual(vocab.Err.ok, vault.init());
        try std.testing.expectEqual(vocab.Err.ok, vault.setMacKey(&kak));
        try std.testing.expectEqual(Err.ok, key_import.reset());
    }

    test "layout: 32 key bytes then a 16-byte tag" {
        try std.testing.expectEqual(@as(u16, 48), Blob.bytes);
        try std.testing.expectEqual(@as(u16, 32), Blob.key_bytes);
        try std.testing.expectEqual(@as(u16, 16), Blob.mac_bytes);
        try std.testing.expectEqual(Blob.bytes, @sizeOf(Sealed));
    }

    test "a built blob carries the key verbatim" {
        try provision();
        const key = pattern(0x11);
        var blob: Sealed = undefined;
        try std.testing.expectEqual(Err.ok, key_import.buildBlob(&key, &blob));
        try std.testing.expectEqualSlices(u8, &key, blob[0..Blob.key_bytes]);
    }

    test "a built blob authenticates under the same KAK" {
        try provision();
        const key = pattern(0x22);
        var blob: Sealed = undefined;
        try std.testing.expectEqual(Err.ok, key_import.buildBlob(&key, &blob));
        try std.testing.expectEqual(Err.ok, key_import.authenticate(&blob));
    }

    test "seal issues a resolvable handle" {
        try provision();
        const key = pattern(0x33);
        var blob: Sealed = undefined;
        try std.testing.expectEqual(Err.ok, key_import.buildBlob(&key, &blob));

        var handle: u32 = 0;
        try std.testing.expectEqual(Err.ok, key_import.seal(&blob, &handle));
        try std.testing.expect(handle != key_handle.zero);

        var slot: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.ok, key_import.resolve(handle, &slot));
        try std.testing.expect(slot < vault.Limits.slots);
    }

    test "the first seal of a fresh allocator takes slot zero" {
        try provision();
        const key = pattern(0x44);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);
        var handle: u32 = 0;
        _ = key_import.seal(&blob, &handle);

        var slot: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.ok, key_import.resolve(handle, &slot));
        try std.testing.expectEqual(@as(u16, 0), slot);
    }

    test "successive seals take successive slots" {
        try provision();
        const key = pattern(0x55);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        var slots: [3]u16 = undefined;
        for (&slots) |*dst| {
            var handle: u32 = 0;
            try std.testing.expectEqual(Err.ok, key_import.seal(&blob, &handle));
            try std.testing.expectEqual(Err.ok, key_import.resolve(handle, dst));
        }
        try std.testing.expectEqualSlices(u16, &.{ 0, 1, 2 }, &slots);
    }

    test "a tampered key byte is refused" {
        try provision();
        const key = pattern(0x66);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        blob[0] ^= 0x01;
        var handle: u32 = 0;
        try std.testing.expectEqual(Err.invalid_arg, key_import.seal(&blob, &handle));
    }

    test "a tampered tag byte is refused" {
        try provision();
        const key = pattern(0x77);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        blob[Blob.key_bytes] ^= 0x01;
        var handle: u32 = 0;
        try std.testing.expectEqual(Err.invalid_arg, key_import.seal(&blob, &handle));
    }

    test "a blob sealed under another KAK is refused" {
        try provision();
        const key = pattern(0x88);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        const other: [16]u8 = @splat(0x41);
        try std.testing.expectEqual(vocab.Err.ok, vault.setMacKey(&other));
        try std.testing.expectEqual(Err.invalid_arg, key_import.authenticate(&blob));
    }

    test "a refused blob takes no slot" {
        try provision();
        const key = pattern(0x99);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        var tampered = blob;
        tampered[1] ^= 0xFF;
        var handle: u32 = 0;
        try std.testing.expectEqual(Err.invalid_arg, key_import.seal(&tampered, &handle));

        // Slot 0 is still free, so the good blob lands there.
        try std.testing.expectEqual(Err.ok, key_import.seal(&blob, &handle));
        var slot: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.ok, key_import.resolve(handle, &slot));
        try std.testing.expectEqual(@as(u16, 0), slot);
    }

    test "with no KAK provisioned every path fails closed" {
        try std.testing.expectEqual(vocab.Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, key_import.reset());

        const key = pattern(0xAA);
        var blob: Sealed = @splat(0);
        try std.testing.expectEqual(Err.not_found, key_import.buildBlob(&key, &blob));
        try std.testing.expectEqual(Err.not_found, key_import.authenticate(&blob));
        var handle: u32 = 0;
        try std.testing.expectEqual(Err.not_found, key_import.seal(&blob, &handle));
    }

    test "a full slot array reports no_mem" {
        try provision();
        const key = pattern(0xBB);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        var filled: u16 = 0;
        while (filled < vault.Limits.slots) : (filled += 1) {
            var handle: u32 = 0;
            try std.testing.expectEqual(Err.ok, key_import.seal(&blob, &handle));
        }
        var overflow: u32 = 0;
        try std.testing.expectEqual(Err.no_mem, key_import.seal(&blob, &overflow));
    }

    test "an unknown handle does not resolve" {
        try provision();
        var slot: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.not_found, key_import.resolve(0xDEADBEEF, &slot));
        try std.testing.expectEqual(@as(u16, 0xFFFF), slot);
    }

    test "no handle resolves on a fresh allocator" {
        try provision();
        const key = pattern(0xCC);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);
        var handle: u32 = 0;
        _ = key_import.seal(&blob, &handle);

        try std.testing.expectEqual(Err.ok, key_import.reset());
        var slot: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.not_found, key_import.resolve(handle, &slot));
    }

    test "reset frees the slots for reuse" {
        try provision();
        const key = pattern(0xDD);
        var blob: Sealed = undefined;
        _ = key_import.buildBlob(&key, &blob);

        var filled: u16 = 0;
        while (filled < vault.Limits.slots) : (filled += 1) {
            var handle: u32 = 0;
            _ = key_import.seal(&blob, &handle);
        }
        try std.testing.expectEqual(Err.ok, key_import.reset());

        var handle: u32 = 0;
        try std.testing.expectEqual(Err.ok, key_import.seal(&blob, &handle));
    }

    test "an empty-looking blob of the right length is still refused" {
        try provision();
        const blob: Sealed = @splat(0);
        var handle: u32 = 0;
        try std.testing.expectEqual(Err.invalid_arg, key_import.seal(&blob, &handle));
    }

    test "two keys in different slots both resolve to their own slot" {
        try provision();
        const first = pattern(0x01);
        const second = pattern(0x02);
        var blob_a: Sealed = undefined;
        var blob_b: Sealed = undefined;
        _ = key_import.buildBlob(&first, &blob_a);
        _ = key_import.buildBlob(&second, &blob_b);

        var handle_a: u32 = 0;
        var handle_b: u32 = 0;
        _ = key_import.seal(&blob_a, &handle_a);
        _ = key_import.seal(&blob_b, &handle_b);
        try std.testing.expect(handle_a != handle_b);

        var slot_a: u16 = 0xFFFF;
        var slot_b: u16 = 0xFFFF;
        try std.testing.expectEqual(Err.ok, key_import.resolve(handle_a, &slot_a));
        try std.testing.expectEqual(Err.ok, key_import.resolve(handle_b, &slot_b));
        try std.testing.expect(slot_a != slot_b);
    }

    test "constant-time resolve maps every live slot and leaves out_slot unchanged on miss" {
        try provision();
        var handles: [vault.Limits.slots]u32 = undefined;
        for (&handles, 0..) |*dst, idx| {
            const key = pattern(@intCast(0x10 + idx));
            var blob: Sealed = undefined;
            try std.testing.expectEqual(Err.ok, key_import.buildBlob(&key, &blob));
            try std.testing.expectEqual(Err.ok, key_import.seal(&blob, dst));
        }
        for (handles, 0..) |h, idx| {
            var resolved: u16 = 0xFFFF;
            try std.testing.expectEqual(Err.ok, key_import.resolve(h, &resolved));
            try std.testing.expectEqual(@as(u16, @intCast(idx)), resolved);
        }
        var sentinel: u16 = 0xBEEF;
        try std.testing.expectEqual(Err.not_found, key_import.resolve(handles[0] ^ 0x0001_0000, &sentinel));
        try std.testing.expectEqual(@as(u16, 0xBEEF), sentinel);
    }
};
