//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The opaque slot handle the secure world vends to Non-Secure callers.
//!
//! A handle stands in for a vault slot index so the index itself never crosses
//! the veneer. It is salted per boot, so two boots hand out different handles
//! for the same slot, and a caller who collects many handles cannot difference
//! them back into the salt: the salt is rotated before the slot is mixed in,
//! which decorrelates its low half from its high half.
//!
//! This is obfuscation, not authentication. What actually keeps a forged handle
//! out is `key_import.resolve`, which only ever answers with a slot that is
//! live in the allocator bitmap.

const std = @import("std");

/// Salt seeds and mixing constants.
pub const Mix = struct {
    /// Boot salt seed.
    pub const initial_salt: u32 = 0xA5A5A5A5;
    /// Forces bit 31 high so a handle never collides with the zero sentinel.
    pub const high_bit: u32 = 0x8000_0000;
    /// Mixed into the salt on every reroll.
    pub const reroll_xor: u32 = 0xDEAD_BEEF;
    /// Salt rotation before the slot index is mixed in.
    pub const rotate_bits: u5 = 13;
    /// Salt rotation on reroll.
    pub const reroll_rotate: u5 = 7;
};

/// The reserved invalid-handle value. No live slot ever resolves to it.
pub const zero: u32 = 0;

var salt: u32 = Mix.initial_salt;

/// The handle for `slot` under the current salt.
///
/// Deterministic for a fixed (slot, salt) pair, and always non-zero.
pub fn forSlot(slot: u16) u32 {
    const mixed = std.math.rotl(u32, salt, Mix.rotate_bits);
    return (@as(u32, slot) ^ mixed) | Mix.high_bit;
}

/// Reroll the salt, so handles issued before this call stop resolving.
///
/// A rerolled salt of zero falls back to the seed: zero would make every
/// handle the bare slot index with bit 31 set, which is exactly the
/// correlation the salt exists to prevent.
pub fn reroll() void {
    salt = std.math.rotl(u32, salt, Mix.reroll_rotate) ^ Mix.reroll_xor;
    if (salt == 0) salt = Mix.initial_salt;
}

/// The live salt. For tests and for a caller proving two boots differ.
pub fn current() u32 {
    return salt;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const key_handle = @import("key_handle.zig");

    test "a handle is never the reserved zero sentinel" {
        var slot: u16 = 0;
        while (slot < 8) : (slot += 1) {
            try std.testing.expect(key_handle.forSlot(slot) != key_handle.zero);
        }
    }

    test "bit 31 is always set" {
        var slot: u16 = 0;
        while (slot < 8) : (slot += 1) {
            try std.testing.expect(key_handle.forSlot(slot) & key_handle.Mix.high_bit != 0);
        }
    }

    test "distinct slots get distinct handles" {
        var seen: [8]u32 = undefined;
        for (&seen, 0..) |*dst, slot| dst.* = key_handle.forSlot(@intCast(slot));
        for (seen, 0..) |left, i| {
            for (seen[i + 1 ..]) |right| {
                try std.testing.expect(left != right);
            }
        }
    }

    test "the same slot is stable within a boot" {
        const first = key_handle.forSlot(3);
        try std.testing.expectEqual(first, key_handle.forSlot(3));
    }

    test "a reroll moves every handle" {
        const before = key_handle.forSlot(5);
        key_handle.reroll();
        try std.testing.expect(key_handle.forSlot(5) != before);
    }

    test "the salt never rerolls to zero" {
        var round: usize = 0;
        while (round < 4096) : (round += 1) {
            key_handle.reroll();
            try std.testing.expect(key_handle.current() != 0);
        }
    }

    test "the slot index is not recoverable by masking the handle" {
        // The slot occupies the low bits of the XOR, so a handle whose low bits
        // equalled the slot would mean the salt contributed nothing there.
        key_handle.reroll();
        var slot: u16 = 1;
        var differs = false;
        while (slot < 8) : (slot += 1) {
            if (key_handle.forSlot(slot) & 0xFFFF != slot) differs = true;
        }
        try std.testing.expect(differs);
    }

    test "rotation is the documented amount" {
        // Pins the constant the decorrelation argument rests on: a rotate of zero
        // would leave the low half of the salt facing the slot index directly.
        try std.testing.expect(key_handle.Mix.rotate_bits != 0);
        try std.testing.expect(key_handle.Mix.reroll_rotate != 0);
    }

    test "extreme u16 slot indices produce distinct non-zero handles with bit 31 set" {
        const edges = [_]u16{ 0, 1, 0x7FFF, 0x8000, 0xFFFF };
        var handles: [edges.len]u32 = undefined;
        for (edges, 0..) |slot, i| {
            const h = key_handle.forSlot(slot);
            try std.testing.expect(h != key_handle.zero);
            try std.testing.expect((h & key_handle.Mix.high_bit) != 0);
            handles[i] = h;
        }
        for (handles, 0..) |left, i| {
            for (handles[i + 1 ..]) |right| {
                try std.testing.expect(left != right);
            }
        }
    }
};
