//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The static session pool. `fw_tls_session_t` is a pointer to one slot, so
//! slot identity and the "is this pointer really one of mine" test both live
//! here and nowhere else. Generic over the slot payload so the backend can
//! decide what a live session carries without this file knowing.

const std = @import("std");

fn blankSlot(comptime Slot: type) Slot {
    return if (@hasDecl(Slot, "initBlank")) Slot.initBlank() else @as(Slot, .{});
}

fn resetSlot(comptime Slot: type, slot: *Slot) void {
    if (@hasDecl(Slot, "resetInPlace")) {
        slot.resetInPlace();
    } else {
        slot.* = blankSlot(Slot);
    }
}

pub fn Pool(comptime Slot: type, comptime capacity: usize) type {
    comptime {
        if (@sizeOf(Slot) == 0) @compileError("Pool Slot must have non-zero size");
        if (capacity == 0) @compileError("Pool capacity must be > 0");
    }
    return struct {
        const Self = @This();

        pub const slot_count = capacity;

        slots: [capacity]Slot = @splat(blankSlot(Slot)),
        used: [capacity]bool = @splat(false),

        /// Index of `slot` in this pool, or null when the pointer is forged,
        /// stale, or simply not ours. Rejects an interior pointer too.
        pub fn indexOf(self: *const Self, slot: ?*const Slot) ?usize {
            const live = slot orelse return null;
            const base = @intFromPtr(&self.slots[0]);
            const at = @intFromPtr(live);
            if (at < base) return null;
            const offset = at - base;
            if (offset % @sizeOf(Slot) != 0) return null;
            const index = offset / @sizeOf(Slot);
            if (index >= capacity) return null;
            return index;
        }

        /// True when `slot` is a live, currently-allocated slot of this pool.
        pub fn owns(self: *const Self, slot: ?*const Slot) bool {
            const index = self.indexOf(slot) orelse return false;
            return self.used[index];
        }

        /// First free slot, marked allocated, or null when the pool is full.
        pub fn acquire(self: *Self) ?*Slot {
            for (&self.used, 0..) |*flag, index| {
                if (flag.*) continue;
                flag.* = true;
                return &self.slots[index];
            }
            return null;
        }

        /// Release one live slot and wipe it. No-op for a pointer we do not own.
        pub fn release(self: *Self, slot: ?*Slot) void {
            const index = self.indexOf(slot) orelse return;
            if (!self.used[index]) return;
            self.used[index] = false;
            resetSlot(Slot, &self.slots[index]);
        }

        /// Return every slot to "never issued", running `on_release` over the
        /// live ones first so a backend can tear its own state down.
        pub fn reset(
            self: *Self,
            context: anytype,
            comptime on_release: fn (@TypeOf(context), *Slot) void,
        ) void {
            for (&self.used, 0..) |*flag, index| {
                if (flag.*) on_release(context, &self.slots[index]);
                flag.* = false;
                resetSlot(Slot, &self.slots[index]);
            }
        }
    };
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

/// Two words wide, so an offset can be correctly aligned and still not
/// land on a slot boundary.
const Payload = struct { value: u32 = 0, spare: u32 = 0 };
const Four = Pool(Payload, 4);

test "acquire hands out every slot once, then reports exhaustion" {
    var slots: Four = .{};
    var seen: [4]*Payload = undefined;
    for (&seen) |*entry| entry.* = slots.acquire().?;
    try std.testing.expect(slots.acquire() == null);
    for (seen, 0..) |entry, index| {
        for (seen[index + 1 ..]) |other| try std.testing.expect(entry != other);
    }
}

test "owns accepts a live slot and rejects null, foreign and released ones" {
    var slots: Four = .{};
    var other: Four = .{};
    var stack: Payload = .{ .value = 0, .spare = 0 };

    const live = slots.acquire().?;
    try std.testing.expect(slots.owns(live));
    try std.testing.expect(!slots.owns(null));
    try std.testing.expect(!slots.owns(&stack));
    try std.testing.expect(!other.owns(live));

    slots.release(live);
    try std.testing.expect(!slots.owns(live));
}

test "an interior pointer is not a slot" {
    var slots: Four = .{};
    _ = slots.acquire().?;
    const half = @sizeOf(Payload) / 2;
    const interior: *const Payload = @ptrFromInt(@intFromPtr(&slots.slots[0]) + half);
    try std.testing.expect(slots.indexOf(interior) == null);
}

test "release wipes the slot it frees" {
    var slots: Four = .{};
    const live = slots.acquire().?;
    live.value = 0x1234;
    slots.release(live);
    try std.testing.expectEqual(@as(u32, 0), slots.slots[0].value);
}

test "reset runs the callback over live slots only, then clears all" {
    var slots: Four = .{};
    const first = slots.acquire().?;
    first.value = 7;
    _ = slots.acquire().?;

    const Counter = struct {
        var seen: usize = 0;
        fn note(_: void, slot: *Payload) void {
            _ = slot;
            seen += 1;
        }
    };
    Counter.seen = 0;
    slots.reset({}, Counter.note);

    try std.testing.expectEqual(@as(usize, 2), Counter.seen);
    try std.testing.expect(!slots.owns(first));
    try std.testing.expectEqual(@as(u32, 0), slots.slots[0].value);
    try std.testing.expect(slots.acquire() != null);
}
