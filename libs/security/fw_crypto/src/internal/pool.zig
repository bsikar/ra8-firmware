//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The static key-handle pool. `fw_psa_key_t` is a pointer to one `Slot`,
//! so slot identity and the "is this pointer really one of mine" test both
//! live here and nowhere else.

const std = @import("std");
const vocab = @import("vocab.zig");

const Limits = vocab.Limits;

/// One pool slot, backing exactly one `fw_psa_key_t`.
pub const Slot = extern struct {
    in_use: bool = false,
    attr: vocab.KeyAttr = .{},
    key_len: usize = 0,
    key: [Limits.max_key_bytes]u8 = @splat(0),
    /// Underlying PSA key identifier. Unused by the off-target backend, which
    /// keeps its key material in `key` instead.
    psa_id: u32 = 0,

    pub fn material(self: *const Slot) []const u8 {
        return self.key[0..@min(self.key_len, self.key.len)];
    }

    pub fn clear(self: *Slot) void {
        std.crypto.secureZero(u8, &self.key);
        self.key_len = 0;
        self.psa_id = 0;
        self.in_use = false;
    }
};

/// Fixed-size pool of `Limits.max_keys` slots plus the one-shot init flag.
pub const Pool = struct {
    slots: [Limits.max_keys]Slot = @splat(.{}),
    initialized: bool = false,

    /// First free slot, or null when the pool is full.
    pub fn alloc(self: *Pool) ?*Slot {
        for (&self.slots) |*slot| {
            if (!slot.in_use) return slot;
        }
        return null;
    }

    /// True when `handle` points at a live slot of *this* pool. Guards against
    /// a caller handing back a stack address or a stale pointer.
    pub fn owns(self: *const Pool, handle: ?*const Slot) bool {
        const slot = handle orelse return false;
        const base = @intFromPtr(&self.slots[0]);
        const end = base + (Limits.max_keys * @sizeOf(Slot));
        const at = @intFromPtr(slot);
        if (at < base or at >= end) return false;
        const offset = at - base;
        if (offset % @sizeOf(Slot) != 0) return false;
        if (offset / @sizeOf(Slot) >= Limits.max_keys) return false;
        return slot.in_use;
    }

    /// Release every live slot, running `on_release` for each before wiping it.
    pub fn releaseAll(self: *Pool, context: anytype, comptime on_release: fn (@TypeOf(context), *Slot) void) void {
        for (&self.slots) |*slot| {
            if (!slot.in_use) continue;
            on_release(context, slot);
            slot.clear();
        }
    }

    /// Reset every slot to "never issued" without notifying a backend.
    pub fn reset(self: *Pool) void {
        for (&self.slots) |*slot| {
            slot.in_use = false;
            slot.key_len = 0;
        }
    }
};

const max_keys = 16;

test "a fresh pool hands out every slot exactly once" {
    var p: Pool = .{};
    var seen: [max_keys]*Slot = undefined;
    for (&seen) |*entry| {
        const slot = p.alloc() orelse return error.PoolExhaustedEarly;
        slot.in_use = true;
        entry.* = slot;
    }
    for (seen, 0..) |slot, i| {
        for (seen[i + 1 ..]) |other| try std.testing.expect(slot != other);
    }
}

test "the pool refuses a seventeenth key" {
    var p: Pool = .{};
    for (0..max_keys) |_| {
        const slot = p.alloc() orelse return error.PoolExhaustedEarly;
        slot.in_use = true;
    }
    try std.testing.expect(p.alloc() == null);
}

test "a cleared slot is handed out again" {
    var p: Pool = .{};
    const first = p.alloc().?;
    first.in_use = true;
    first.key_len = 4;
    first.clear();
    try std.testing.expectEqual(first, p.alloc().?);
}

test "clear wipes the key material" {
    var p: Pool = .{};
    const slot = p.alloc().?;
    slot.in_use = true;
    @memset(slot.key[0..8], 0xAA);
    slot.key_len = 8;
    slot.clear();
    try std.testing.expectEqual(@as(usize, 0), slot.key_len);
    try std.testing.expect(!slot.in_use);
    for (slot.key) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "owns accepts a live slot and rejects a freed one" {
    var p: Pool = .{};
    const slot = p.alloc().?;
    slot.in_use = true;
    try std.testing.expect(p.owns(slot));
    slot.clear();
    try std.testing.expect(!p.owns(slot));
}

test "owns rejects null and addresses either side of the pool" {
    var p: Pool = .{};
    const slot = p.alloc().?;
    slot.in_use = true;
    try std.testing.expect(!p.owns(null));

    // Both arms of the C's `(handle < base) || (handle >= end)` decision.
    const base = @intFromPtr(&p.slots[0]);
    const end = base + max_keys * @sizeOf(Slot);
    try std.testing.expect(!p.owns(@ptrFromInt(base - @sizeOf(Slot))));
    try std.testing.expect(!p.owns(@ptrFromInt(end)));
}

test "owns rejects a slot belonging to a different pool" {
    var mine: Pool = .{};
    var theirs: Pool = .{};
    const slot = theirs.alloc().?;
    slot.in_use = true;
    try std.testing.expect(!mine.owns(slot));
}

test "material is exactly the imported bytes" {
    var p: Pool = .{};
    const slot = p.alloc().?;
    @memcpy(slot.key[0..3], "abc");
    slot.key_len = 3;
    try std.testing.expectEqualSlices(u8, "abc", slot.material());
    slot.key_len = Limits.max_key_bytes + 32;
    try std.testing.expectEqual(@as(usize, Limits.max_key_bytes), slot.material().len);
}

test "reset frees every slot without touching key bytes" {
    var p: Pool = .{};
    const slot = p.alloc().?;
    slot.in_use = true;
    slot.key[0] = 0x5A;
    slot.key_len = 1;
    p.reset();
    try std.testing.expect(!slot.in_use);
    try std.testing.expectEqual(@as(usize, 0), slot.key_len);
    try std.testing.expectEqual(@as(u8, 0x5A), slot.key[0]);
}

test "releaseAll runs the callback once per live slot then clears it" {
    var p: Pool = .{};
    const a = p.alloc().?;
    a.in_use = true;
    const b = p.alloc().?;
    b.in_use = true;
    const c = p.alloc().?;
    c.in_use = true;
    c.clear();

    var count: usize = 0;
    p.releaseAll(&count, struct {
        fn hit(counter: *usize, _: *Slot) void {
            counter.* += 1;
        }
    }.hit);

    try std.testing.expectEqual(@as(usize, 2), count);
    try std.testing.expect(!a.in_use);
    try std.testing.expect(!b.in_use);
}

test "clearing a slot securely zeroizes key bytes and psa_id" {
    var slot: Slot = @as(Slot, .{});
    slot.in_use = true;
    slot.psa_id = 42;
    slot.key_len = 32;
    @memset(slot.key[0..32], 0xA5);
    slot.clear();
    try std.testing.expect(!slot.in_use);
    try std.testing.expectEqual(@as(usize, 0), slot.key_len);
    try std.testing.expectEqual(@as(u32, 0), slot.psa_id);
    for (slot.key) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
